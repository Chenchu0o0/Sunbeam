import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:bonsoir/bonsoir.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import '../utils/logger.dart';
import 'host_profile.dart';
import 'secret_store.dart';
import 'sunbeam_host_client.dart';
import 'tls_client.dart';

/// 管理多台已配对 Sunbeam 桌面伴侣、mDNS 发现、配对绑定以及 LAN/Tailscale 智能选路重连。
class HostManager extends ChangeNotifier {
  static final HostManager instance = HostManager._();
  static const String _hostsKey = 'sunbeam.v1.hosts';
  static const String _lastHostIdKey = 'sunbeam.v1.last_host_id';
  static const String _deviceIdKey = 'sunbeam.v1.device_id';
  static const String _serviceType = '_sunbeam._tcp';

  SecretStore _store = KeychainSecretStore();
  String _deviceId = '';
  List<HostProfile> _hosts = const [];
  HostProfile? _activeProfile;
  SunbeamHostClient? _client;
  ConnectionRouteKind? _activeRoute;
  bool _isDialing = false;
  String? _statusMessage;

  final Map<String, DiscoveredHost> _discovered = {};
  BonsoirDiscovery? _discovery;
  StreamSubscription<BonsoirDiscoveryEvent>? _discoverySub;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;

  HostManager._();

  List<HostProfile> get hosts => List.unmodifiable(_hosts);
  List<DiscoveredHost> get discoveredHosts =>
      _discovered.values.toList(growable: false);
  HostProfile? get activeProfile => _activeProfile;
  SunbeamHostClient? get client => _client;
  ConnectionRouteKind? get activeRoute => _activeRoute;
  bool get isDialing => _isDialing;
  String? get statusMessage => _statusMessage;

  Future<void> initialize({
    SecretStore? secretStore,
    bool startDiscovery = true,
  }) async {
    if (secretStore != null) {
      _store = secretStore;
    }
    var did = await _store.read(_deviceIdKey);
    if (did == null || did.isEmpty) {
      did = 'ios-${DateTime.now().microsecondsSinceEpoch}';
      await _store.write(_deviceIdKey, did);
    }
    _deviceId = did;

    final rawHosts = await _store.read(_hostsKey);
    if (rawHosts != null && rawHosts.isNotEmpty) {
      try {
        _hosts = HostProfile.decodeList(rawHosts);
      } catch (e) {
        SunbeamLogger.error('Decode hosts failed', e);
      }
    }

    final lastId = await _store.read(_lastHostIdKey);
    if (lastId != null && _hosts.isNotEmpty) {
      final matched = _hosts.where((h) => h.hostId == lastId);
      if (matched.isNotEmpty) {
        _activeProfile = matched.first;
      }
    }

    if (startDiscovery) {
      unawaited(startMdnsDiscovery());
      _startConnectivityWatch();
      if (_activeProfile != null) {
        unawaited(connectHost(_activeProfile!));
      }
    }
    notifyListeners();
  }

  void _startConnectivityWatch() {
    _connectivitySub?.cancel();
    _connectivitySub = Connectivity().onConnectivityChanged.listen((_) {
      final profile = _activeProfile;
      if (profile != null && !_isDialing) {
        unawaited(connectHost(profile));
      }
    });
  }

  Future<void> startMdnsDiscovery() async {
    try {
      await _discoverySub?.cancel();
      await _discovery?.stop();
      final discovery = BonsoirDiscovery(type: _serviceType);
      _discovery = discovery;
      await discovery.ready;
      _discoverySub = discovery.eventStream?.listen((event) {
        final service = event.service;
        if (service == null) return;
        if (event.type == BonsoirDiscoveryEventType.discoveryServiceResolved &&
            service is ResolvedBonsoirService) {
          final attrs = service.attributes;
          final hostId = attrs['host_id'] ?? service.name;
          final name = attrs['name'] ?? service.name;
          final ip = service.host ?? '';
          if (ip.isEmpty) return;
          _discovered[hostId] = DiscoveredHost(
            hostId: hostId,
            name: name,
            address: ip,
            port: service.port,
            version: attrs['ver'] ?? '0.1.0',
          );
          notifyListeners();
        } else if (event.type ==
            BonsoirDiscoveryEventType.discoveryServiceLost) {
          _discovered.removeWhere((_, v) => v.name == service.name);
          notifyListeners();
        }
      });
      await discovery.start();
    } catch (e) {
      SunbeamLogger.error('mDNS discovery unavailable', e);
    }
  }

  /// 扫码配对（二维码自带证书指纹与 6 位 PIN）
  Future<HostProfile> pairFromPayload(PairingPayload payload) async {
    String? reachableIp;
    for (final ip in payload.ips) {
      final rtt = await measureEndpointRtt(ip, payload.port, payload.fingerprint);
      if (rtt != null) {
        reachableIp = ip;
        break;
      }
    }
    reachableIp ??= payload.ips.first;

    final profile = await claimPairing(
      address: reachableIp,
      port: payload.port,
      pin: payload.pin,
      expectedFingerprint: payload.fingerprint,
    );
    await connectHost(profile);
    return profile;
  }

  /// 向指定地址发起 `/pair/claim`（调用方需已核验过 `expectedFingerprint`）
  Future<HostProfile> claimPairing({
    required String address,
    required int port,
    required String pin,
    required String expectedFingerprint,
  }) async {
    final http = createPinnedHttpClient(
      expectedFingerprint: expectedFingerprint,
      timeout: const Duration(seconds: 8),
    );
    try {
      final req = await http.postUrl(Uri.parse('https://$address:$port/pair/claim'));
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({
        'pin': pin.trim(),
        'device_id': _deviceId,
        'device_name': 'Sunbeam iOS',
      }));
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      final json = jsonDecode(body) as Map<String, Object?>;
      if (res.statusCode != 200 || json['ok'] != true) {
        throw HttpException(json['message'] as String? ?? '配对失败');
      }

      final lanRaw = json['lan_ips'];
      final lanIps = <String>{
        if (lanRaw is List) ...lanRaw.whereType<String>(),
        if (!isTailscaleIp(address)) address,
      }.toList(growable: false);

      final tsFromServer = json['tailscale_ip'] as String?;
      final tailscaleIp = tsFromServer ?? (isTailscaleIp(address) ? address : null);

      final profile = HostProfile(
        hostId: json['host_id'] as String? ?? '',
        name: json['host_name'] as String? ?? address,
        fingerprint: normalizeFingerprint(
          json['fingerprint'] as String? ?? expectedFingerprint,
        ),
        token: json['token'] as String? ?? '',
        lanIps: lanIps,
        tailscaleIp: tailscaleIp,
        port: (json['port'] as num?)?.toInt() ?? port,
      );

      final updated = [
        ..._hosts.where((h) => h.hostId != profile.hostId),
        profile,
      ];
      _hosts = updated;
      _activeProfile = profile;
      await _persistHosts();
      notifyListeners();
      return profile;
    } finally {
      http.close(force: true);
    }
  }

  /// Smart Dial：并发探测所有端点（LAN / Tailscale / Custom），自动选中延迟最低的直连地址
  Future<void> connectHost(HostProfile profile) async {
    _isDialing = true;
    _statusMessage = '正在探测最佳直连通道…';
    notifyListeners();

    final candidates = profile.candidateEndpoints;
    HostEndpoint? bestEndpoint;
    int bestRtt = 1 << 30;

    if (candidates.isNotEmpty) {
      final results = await Future.wait(
        candidates.map((ep) async {
          final rtt = await measureEndpointRtt(
            ep.address,
            ep.port,
            profile.fingerprint,
          );
          return (endpoint: ep, rtt: rtt);
        }),
      );
      for (final r in results) {
        if (r.rtt != null && r.rtt! < bestRtt) {
          bestRtt = r.rtt!;
          bestEndpoint = r.endpoint;
        }
      }
      bestEndpoint ??= candidates.first;
    }

    if (bestEndpoint == null) {
      _isDialing = false;
      _statusMessage = '没有可用的主机连接地址';
      notifyListeners();
      return;
    }

    final prev = _client;
    _client = null;
    if (prev != null) {
      await prev.disconnect();
      prev.dispose();
    }

    _activeProfile = profile;
    _activeRoute = bestEndpoint.kind;
    await _store.write(_lastHostIdKey, profile.hostId);

    final nextClient = SunbeamHostClient(
      profile: profile,
      endpoint: bestEndpoint,
    );
    _client = nextClient;
    _isDialing = false;
    _statusMessage = null;
    notifyListeners();
    unawaited(nextClient.connect());
  }

  Future<void> updateHostProfile(HostProfile updated) async {
    _hosts = _hosts
        .map((h) => h.hostId == updated.hostId ? updated : h)
        .toList(growable: false);
    if (_activeProfile?.hostId == updated.hostId) {
      _activeProfile = updated;
    }
    await _persistHosts();
    notifyListeners();
  }

  Future<void> removeHost(String hostId) async {
    _hosts = _hosts.where((h) => h.hostId != hostId).toList(growable: false);
    if (_activeProfile?.hostId == hostId) {
      final prev = _client;
      _client = null;
      _activeProfile = null;
      _activeRoute = null;
      if (prev != null) {
        await prev.disconnect();
        prev.dispose();
      }
    }
    await _persistHosts();
    notifyListeners();
  }

  Future<void> _persistHosts() async {
    await _store.write(_hostsKey, HostProfile.encodeList(_hosts));
    if (_activeProfile != null) {
      await _store.write(_lastHostIdKey, _activeProfile!.hostId);
    } else {
      await _store.delete(_lastHostIdKey);
    }
  }

  @override
  void dispose() {
    unawaited(_discoverySub?.cancel());
    unawaited(_discovery?.stop());
    unawaited(_connectivitySub?.cancel());
    _client?.dispose();
    super.dispose();
  }
}

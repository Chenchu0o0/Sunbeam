import 'dart:async';
import 'dart:convert';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dsh_remote/dsh_remote.dart';
import 'package:flutter/foundation.dart';
import 'secret_store.dart';

class AccountService extends ChangeNotifier {
  static final AccountService _instance = AccountService._internal();
  static const String _serverUrlKey = 'dsh_sunlit.v1.server_url';
  static const String _lastHostIdKey = 'dsh_sunlit.v1.last_host_id';
  static const String _hostAliasesKey = 'dsh_sunlit.v1.host_aliases';
  static const String _hiddenHostIdsKey = 'dsh_sunlit.v1.hidden_host_ids';
  static const List<int> _backoffSeconds = [2, 4, 8, 15];

  SecretStore _secretStore = KeychainSecretStore();

  RemoteAccount? _account;
  RemoteUser? _currentUser;
  RemoteHost? _connectedHost;
  RemoteHost? _lastDesiredHost;
  DshClient? _activeClient;
  RemoteConnectionState? _connectionState;

  String? _preferredHostId;
  Map<String, String> _hostAliases = <String, String>{};
  Set<String> _hiddenHostIds = <String>{};

  bool _isAutoConnecting = false;
  bool _manualDisconnect = false;
  bool _appInForeground = true;
  bool _networkChangedInBackground = false;
  bool _isProbingHealth = false;
  DateTime? _backgroundedAt;
  int _connectGeneration = 0;
  int _reconnectAttempts = 0;
  Timer? _reconnectTimer;

  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  String? _lastNetworkSignature;

  factory AccountService() => _instance;

  AccountService._internal();

  static AccountService get instance => _instance;

  RemoteAccount get account {
    final acc = _account;
    if (acc == null) {
      throw StateError('AccountService 尚未初始化');
    }
    return acc;
  }

  RemoteUser? get currentUser => _currentUser;
  bool get isLoggedIn => _currentUser != null;
  RemoteHost? get connectedHost => _connectedHost;
  DshClient? get activeClient => _activeClient;
  RemoteHostSession? get activeRemoteSession {
    final carrier = _activeClient?.carrier;
    if (carrier is RemoteTunnelCarrier) {
      return carrier.session;
    }
    return null;
  }

  RemoteConnectionState? get connectionState => _connectionState;
  bool get isAutoConnecting => _isAutoConnecting;
  bool get hasPendingDesiredHost =>
      _lastDesiredHost != null && !_manualDisconnect;
  String get serverUrl => account.serverUrl.toString();
  String? get preferredHostId => _preferredHostId;

  String? aliasForHost(String hostId) => _hostAliases[hostId];

  bool isHostHidden(String hostId) => _hiddenHostIds.contains(hostId);

  String displayNameForHost(RemoteHost host) {
    final alias = _hostAliases[host.id];
    if (alias != null && alias.trim().isNotEmpty) {
      return alias.trim();
    }
    final name = host.name.trim();
    return name.isEmpty ? '未命名主机' : name;
  }

  Future<void> initialize({
    String? serverUrl,
    SecretStore? secretStore,
  }) async {
    if (secretStore != null) {
      _secretStore = secretStore;
    } else {
      _startConnectivityListener();
    }
    await _loadHostPreferences();
    final savedUrl = serverUrl ?? await _secretStore.read(_serverUrlKey);
    await _initAccount(savedUrl);
  }

  Future<void> _loadHostPreferences() async {
    _preferredHostId = await _secretStore.read(_lastHostIdKey);

    try {
      final rawAliases = await _secretStore.read(_hostAliasesKey);
      if (rawAliases != null && rawAliases.isNotEmpty) {
        final decoded = jsonDecode(rawAliases);
        if (decoded is Map) {
          _hostAliases = {
            for (final entry in decoded.entries)
              if (entry.key is String &&
                  entry.value is String &&
                  (entry.value as String).trim().isNotEmpty)
                entry.key as String: (entry.value as String).trim(),
          };
        }
      }
    } catch (e) {
      debugPrint('[AccountService] failed to load host aliases: $e');
    }

    try {
      final rawHidden = await _secretStore.read(_hiddenHostIdsKey);
      if (rawHidden != null && rawHidden.isNotEmpty) {
        final decoded = jsonDecode(rawHidden);
        if (decoded is List) {
          _hiddenHostIds = decoded.whereType<String>().toSet();
        }
      }
    } catch (e) {
      debugPrint('[AccountService] failed to load hidden hosts: $e');
    }
  }

  Future<void> _persistHostAliases() async {
    if (_hostAliases.isEmpty) {
      await _secretStore.delete(_hostAliasesKey);
    } else {
      await _secretStore.write(_hostAliasesKey, jsonEncode(_hostAliases));
    }
  }

  Future<void> _persistHiddenHostIds() async {
    if (_hiddenHostIds.isEmpty) {
      await _secretStore.delete(_hiddenHostIdsKey);
    } else {
      await _secretStore.write(
        _hiddenHostIdsKey,
        jsonEncode(_hiddenHostIds.toList(growable: false)),
      );
    }
  }

  void _startConnectivityListener() {
    if (_connectivitySub != null) return;
    try {
      _connectivitySub = Connectivity().onConnectivityChanged.listen(
        _onConnectivityChanged,
        onError: (Object error) {
          debugPrint('[AccountService] connectivity listen error: $error');
        },
      );
    } catch (e) {
      debugPrint('[AccountService] connectivity unavailable: $e');
    }
  }

  String _networkSignature(List<ConnectivityResult> results) {
    final active = results
        .where((r) => r != ConnectivityResult.none)
        .map((r) => r.name)
        .toSet()
        .toList()
      ..sort();
    return active.join(',');
  }

  void _onConnectivityChanged(List<ConnectivityResult> results) {
    final sig = _networkSignature(results);
    if (_lastNetworkSignature == null) {
      _lastNetworkSignature = sig;
      return;
    }
    if (sig == _lastNetworkSignature) return;
    _lastNetworkSignature = sig;

    if (sig.isEmpty) return; // 当前完全无网络，等有网络接口时再重连
    if (_lastDesiredHost == null || _manualDisconnect) {
      return;
    }
    if (!_appInForeground) {
      _networkChangedInBackground = true;
      return;
    }

    _reconnectAttempts = 0;
    _scheduleReconnect(
      forceReset: true,
      delay: const Duration(milliseconds: 500),
    );
  }

  void setForeground(bool foreground) {
    if (_appInForeground == foreground) return;
    _appInForeground = foreground;

    if (!foreground) {
      _backgroundedAt = DateTime.now();
      _reconnectTimer?.cancel();
      _reconnectTimer = null;
      return;
    }

    final awayDuration = _backgroundedAt != null
        ? DateTime.now().difference(_backgroundedAt!)
        : null;
    _backgroundedAt = null;
    final changedInBackground = _networkChangedInBackground;
    _networkChangedInBackground = false;

    if (_manualDisconnect || _lastDesiredHost == null) {
      return;
    }

    if (changedInBackground || !(_connectionState?.isConnected ?? false)) {
      _reconnectAttempts = 0;
      _scheduleReconnect(
        forceReset: changedInBackground,
        delay: const Duration(milliseconds: 150),
      );
      return;
    }

    // iOS 切后台超过 10 秒后，底层 Socket 可能被挂起成“假在线”，回前台主动快速探活
    if (_activeClient != null &&
        (awayDuration == null || awayDuration.inSeconds >= 10)) {
      unawaited(_probeActiveConnectionHealth());
    }
  }

  Future<void> _probeActiveConnectionHealth() async {
    final client = _activeClient;
    if (client == null ||
        _isProbingHealth ||
        _manualDisconnect ||
        !_appInForeground) {
      return;
    }
    _isProbingHealth = true;
    try {
      await client.listSessions().timeout(const Duration(seconds: 3));
    } catch (e) {
      debugPrint('[AccountService] foreground health probe failed: $e');
      if (identical(_activeClient, client) &&
          !_manualDisconnect &&
          _appInForeground &&
          _lastDesiredHost != null) {
        _reconnectAttempts = 0;
        _scheduleReconnect(
          forceReset: true,
          delay: const Duration(milliseconds: 100),
        );
      }
    } finally {
      _isProbingHealth = false;
    }
  }

  void _scheduleReconnect({
    bool forceReset = false,
    Duration? delay,
  }) {
    if (_manualDisconnect || !_appInForeground || _lastDesiredHost == null) {
      return;
    }
    _reconnectTimer?.cancel();

    final wait = delay ??
        Duration(
          seconds: _backoffSeconds[
              _reconnectAttempts.clamp(0, _backoffSeconds.length - 1)],
        );

    _reconnectTimer = Timer(wait, () {
      _reconnectTimer = null;
      unawaited(_executeReconnect(forceReset: forceReset));
    });
  }

  Future<void> _executeReconnect({bool forceReset = false}) async {
    final target = _lastDesiredHost;
    if (target == null || _manualDisconnect || !_appInForeground) return;
    if (!forceReset && (_connectionState?.isConnected ?? false)) return;

    _reconnectAttempts++;
    if (forceReset) {
      await _releaseActiveClientOnly();
    }

    try {
      await connectHost(target);
    } catch (e) {
      debugPrint('[AccountService] reconnect attempt failed: $e');
      if (!_manualDisconnect && _appInForeground) {
        _scheduleReconnect();
      }
    }
  }

  Future<void> _releaseActiveClientOnly() async {
    _connectGeneration++;
    final old = _activeClient;
    _activeClient = null;
    _connectionState = null;
    if (old != null) {
      await old.close();
    }
    notifyListeners();
  }

  Future<void> configureServer(String? serverUrl) async {
    final trimmed = serverUrl?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      await _secretStore.delete(_serverUrlKey);
    } else {
      await _secretStore.write(_serverUrlKey, trimmed);
    }
    await disconnectHost();
    await _initAccount(trimmed);
  }

  Future<void> _initAccount(String? serverUrl) async {
    final previous = _account;
    final trimmed = serverUrl?.trim();
    final nextAccount = RemoteAccount(
      secrets: _secretStore,
      serverUrl: (trimmed != null && trimmed.isNotEmpty) ? trimmed : null,
      deviceName: 'Dsh Sunlit',
      platform: 'dsh-sunlit-ios',
      clientVersion: '0.1.0',
      directTimeout: const Duration(seconds: 5),
    );
    _account = nextAccount;
    if (previous != null) {
      await previous.close();
    }
    _currentUser = await nextAccount.currentUser();
    notifyListeners();
  }

  Future<RemoteUser> loginWithPassword({
    required String email,
    required String password,
    String? serverUrl,
  }) async {
    final trimmedUrl = serverUrl?.trim();
    if (trimmedUrl != null &&
        trimmedUrl.isNotEmpty &&
        normalizeServerUrl(trimmedUrl) != account.serverUrl) {
      await configureServer(trimmedUrl);
    }
    final user = await account.loginWithPassword(email.trim(), password);
    _currentUser = user;
    notifyListeners();
    return user;
  }

  PairingScan parseScan(String rawText) {
    return parsePairingScan(rawText);
  }

  Future<PairingOffer> resolvePairing(PairingScan scan) async {
    if (scan.origin != account.serverUrl) {
      await configureServer(scan.origin.toString());
    }
    return await account.resolvePairing(scan);
  }

  Future<RemotePairing> claimPairing(PairingOffer offer) async {
    return await account.claimPairing(offer);
  }

  Future<void> refreshUser() async {
    _currentUser = await account.currentUser();
    notifyListeners();
  }

  Future<List<RemoteHost>> listHosts() async {
    return await account.listHosts();
  }

  /// 按 hostId 查找并连接主机（配对完成后立即调用，若刚上线则短暂重试一次）
  Future<bool> connectHostById(String hostId) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final hosts = await listHosts();
        for (final h in hosts) {
          if (h.id == hostId && h.online) {
            await connectHost(h);
            return true;
          }
        }
      } catch (e) {
        debugPrint('[AccountService] connectHostById attempt $attempt failed: $e');
      }
      if (attempt == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 1500));
      }
    }
    return false;
  }

  /// 启动后静默尝试重连上次使用过的已信任在线主机
  Future<bool> tryAutoReconnect() async {
    if (!isLoggedIn || _activeClient != null || _isAutoConnecting) {
      return _activeClient != null;
    }

    _isAutoConnecting = true;
    notifyListeners();

    try {
      final lastId = _preferredHostId ?? await _secretStore.read(_lastHostIdKey);
      final hosts = await listHosts();
      RemoteHost? target;

      if (lastId != null && lastId.isNotEmpty && !_hiddenHostIds.contains(lastId)) {
        for (final h in hosts) {
          if (h.id == lastId && h.online && h.trust == RemoteHostTrust.pinned) {
            target = h;
            break;
          }
        }
      }

      if (target == null) {
        final pinnedOnline = hosts
            .where((h) =>
                h.online &&
                h.trust == RemoteHostTrust.pinned &&
                !_hiddenHostIds.contains(h.id))
            .toList(growable: false);
        if (pinnedOnline.length == 1) {
          target = pinnedOnline.first;
        }
      }

      if (target == null) return false;
      await connectHost(target);
      return true;
    } catch (e) {
      debugPrint('[AccountService] tryAutoReconnect failed: $e');
      return false;
    } finally {
      _isAutoConnecting = false;
      notifyListeners();
    }
  }

  Future<DshClient> connectHost(
    RemoteHost host, {
    HostTrustPrompt? confirmNewHost,
    void Function(RemoteConnectionState state)? onState,
  }) async {
    if (_connectedHost?.id == host.id &&
        _activeClient != null &&
        (_connectionState?.isConnected ?? false)) {
      return _activeClient!;
    }

    _manualDisconnect = false;
    _lastDesiredHost = host;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;

    final gen = ++_connectGeneration;
    final previous = _activeClient;
    _activeClient = null;
    if (previous != null) {
      await previous.close();
    }

    final client = await account.connectHost(
      host,
      confirmNewHost: confirmNewHost,
      onState: (state) {
        if (gen != _connectGeneration) return;
        _connectionState = state;
        onState?.call(state);
        if (state.isConnected) {
          _reconnectAttempts = 0;
          _reconnectTimer?.cancel();
          _reconnectTimer = null;
        } else if ((state.phase == RemoteConnectionPhase.failed ||
                state.phase == RemoteConnectionPhase.closed) &&
            !_manualDisconnect &&
            _appInForeground &&
            _lastDesiredHost != null) {
          _scheduleReconnect();
        }
        notifyListeners();
      },
    );

    if (gen != _connectGeneration) {
      await client.close();
      throw StateError('连接已被新会话替换');
    }

    _connectedHost = host;
    _activeClient = client;
    _reconnectAttempts = 0;
    _preferredHostId = host.id;
    if (_hiddenHostIds.remove(host.id)) {
      unawaited(_persistHiddenHostIds());
    }
    unawaited(_secretStore.write(_lastHostIdKey, host.id));
    notifyListeners();
    return client;
  }

  Future<void> setHostAlias(String hostId, String? alias) async {
    final trimmed = alias?.trim() ?? '';
    if (trimmed.isEmpty) {
      _hostAliases.remove(hostId);
    } else {
      _hostAliases[hostId] = trimmed;
    }
    await _persistHostAliases();
    notifyListeners();
  }

  Future<void> setPreferredHost(String hostId) async {
    _preferredHostId = hostId;
    await _secretStore.write(_lastHostIdKey, hostId);
    notifyListeners();
  }

  Future<void> removeHostLocally(String hostId) async {
    if (_connectedHost?.id == hostId || _lastDesiredHost?.id == hostId) {
      await disconnectHost();
    }
    await account.forgetHost(hostId);
    if (_preferredHostId == hostId) {
      _preferredHostId = null;
      await _secretStore.delete(_lastHostIdKey);
    }
    _hiddenHostIds.add(hostId);
    await _persistHiddenHostIds();
    notifyListeners();
  }

  Future<void> restoreHiddenHost(String hostId) async {
    if (_hiddenHostIds.remove(hostId)) {
      await _persistHiddenHostIds();
      notifyListeners();
    }
  }

  Future<void> forgetHost(String hostId) async {
    await account.forgetHost(hostId);
  }

  Future<void> disconnectHost() async {
    _manualDisconnect = true;
    _lastDesiredHost = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _connectGeneration++;
    final client = _activeClient;
    _activeClient = null;
    _connectedHost = null;
    _connectionState = null;
    if (client != null) {
      await client.close();
    }
    notifyListeners();
  }

  Future<void> logout() async {
    await disconnectHost();
    _preferredHostId = null;
    await _secretStore.delete(_lastHostIdKey);
    await account.logout();
    _currentUser = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    unawaited(_connectivitySub?.cancel());
    _connectivitySub = null;
    super.dispose();
  }
}

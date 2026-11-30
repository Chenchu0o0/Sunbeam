import 'dart:async';
import 'package:dsh_remote/dsh_remote.dart';
import 'package:flutter/foundation.dart';
import 'secret_store.dart';

class AccountService extends ChangeNotifier {
  static final AccountService _instance = AccountService._internal();
  static const String _serverUrlKey = 'dsh_sunlit.v1.server_url';
  static const String _lastHostIdKey = 'dsh_sunlit.v1.last_host_id';

  SecretStore _secretStore = KeychainSecretStore();

  RemoteAccount? _account;
  RemoteUser? _currentUser;
  RemoteHost? _connectedHost;
  DshClient? _activeClient;
  RemoteConnectionState? _connectionState;
  bool _isAutoConnecting = false;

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
  String get serverUrl => account.serverUrl.toString();

  Future<void> initialize({String? serverUrl, SecretStore? secretStore}) async {
    if (secretStore != null) {
      _secretStore = secretStore;
    }
    final savedUrl = serverUrl ?? await _secretStore.read(_serverUrlKey);
    await _initAccount(savedUrl);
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
      final lastId = await _secretStore.read(_lastHostIdKey);
      final hosts = await listHosts();
      RemoteHost? target;

      if (lastId != null && lastId.isNotEmpty) {
        for (final h in hosts) {
          if (h.id == lastId && h.online && h.trust == RemoteHostTrust.pinned) {
            target = h;
            break;
          }
        }
      }

      if (target == null) {
        final pinnedOnline = hosts
            .where((h) => h.online && h.trust == RemoteHostTrust.pinned)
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

    final client = await account.connectHost(
      host,
      confirmNewHost: confirmNewHost,
      onState: (state) {
        _connectionState = state;
        onState?.call(state);
        notifyListeners();
      },
    );
    _connectedHost = host;
    _activeClient = client;
    unawaited(_secretStore.write(_lastHostIdKey, host.id));
    notifyListeners();
    return client;
  }

  Future<void> forgetHost(String hostId) async {
    await account.forgetHost(hostId);
  }

  Future<void> disconnectHost() async {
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
    await _secretStore.delete(_lastHostIdKey);
    await account.logout();
    _currentUser = null;
    notifyListeners();
  }
}

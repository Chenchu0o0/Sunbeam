import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dsh_remote/dsh_remote.dart';
import 'package:flutter/foundation.dart';
import 'secret_store.dart';

class AccountService extends ChangeNotifier {
  static final AccountService _instance = AccountService._internal();
  static const String _serverUrlKey = 'dsh_sunlit.v1.server_url';
  static const String _lastHostIdKey = 'dsh_sunlit.v1.last_host_id';
  static const List<int> _backoffSeconds = [2, 4, 8, 15];

  SecretStore _secretStore = KeychainSecretStore();

  RemoteAccount? _account;
  RemoteUser? _currentUser;
  RemoteHost? _connectedHost;
  RemoteHost? _lastDesiredHost;
  DshClient? _activeClient;
  RemoteConnectionState? _connectionState;

  bool _isAutoConnecting = false;
  bool _manualDisconnect = false;
  bool _appInForeground = true;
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
  String get serverUrl => account.serverUrl.toString();

  Future<void> initialize({
    String? serverUrl,
    SecretStore? secretStore,
  }) async {
    if (secretStore != null) {
      _secretStore = secretStore;
    } else {
      _startConnectivityListener();
    }
    final savedUrl = serverUrl ?? await _secretStore.read(_serverUrlKey);
    await _initAccount(savedUrl);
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
    if (_lastDesiredHost == null || _manualDisconnect || !_appInForeground) {
      return;
    }

    _reconnectAttempts = 0;
    _scheduleReconnect(
      forceReset: true,
      delay: const Duration(milliseconds: 700),
    );
  }

  void setForeground(bool foreground) {
    if (_appInForeground == foreground) return;
    _appInForeground = foreground;

    if (!foreground) {
      _reconnectTimer?.cancel();
      _reconnectTimer = null;
      return;
    }

    if (!_manualDisconnect &&
        _lastDesiredHost != null &&
        !(_connectionState?.isConnected ?? false)) {
      _reconnectAttempts = 0;
      _scheduleReconnect(delay: const Duration(milliseconds: 200));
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
    unawaited(_secretStore.write(_lastHostIdKey, host.id));
    notifyListeners();
    return client;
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

import 'package:dsh_remote/dsh_remote.dart';
import 'package:flutter/foundation.dart';
import 'secret_store.dart';

class AccountService extends ChangeNotifier {
  static final AccountService _instance = AccountService._internal();
  static const String _serverUrlKey = 'dsh_sunlit.v1.server_url';

  final KeychainSecretStore _secretStore = KeychainSecretStore();

  RemoteAccount? _account;
  RemoteUser? _currentUser;
  RemoteHost? _connectedHost;
  DshClient? _activeClient;
  RemoteConnectionState? _connectionState;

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
  RemoteConnectionState? get connectionState => _connectionState;
  String get serverUrl => account.serverUrl.toString();

  Future<void> initialize({String? serverUrl}) async {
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

  /// 账号密码登录（支持可选自托管 Server URL）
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

  /// 解析扫描或粘贴的配对二维码内容
  PairingScan parseScan(String rawText) {
    return parsePairingScan(rawText);
  }

  /// 解析配对会话信息（展示电脑名称和指纹给用户确认）
  Future<PairingOffer> resolvePairing(PairingScan scan) async {
    if (scan.origin != account.serverUrl) {
      await configureServer(scan.origin.toString());
    }
    return await account.resolvePairing(scan);
  }

  /// 声称配对，返回 RemotePairing（含 8 位验证码与结果 Future）
  Future<RemotePairing> claimPairing(PairingOffer offer) async {
    return await account.claimPairing(offer);
  }

  /// 配对完成后刷新本地登录态
  Future<void> refreshUser() async {
    _currentUser = await account.currentUser();
    notifyListeners();
  }

  /// 获取所有关联主机
  Future<List<RemoteHost>> listHosts() async {
    return await account.listHosts();
  }

  /// 连接到指定主机，返回 DshClient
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
    notifyListeners();
    return client;
  }

  /// 忘记主机已固定的公钥指纹（用于密钥变更后重新信任）
  Future<void> forgetHost(String hostId) async {
    await account.forgetHost(hostId);
  }

  /// 断开当前主机连接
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

  /// 退出登录并清除凭据
  Future<void> logout() async {
    await disconnectHost();
    await account.logout();
    _currentUser = null;
    notifyListeners();
  }
}

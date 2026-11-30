import 'package:dsh_remote/dsh_remote.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../data/account_service.dart';
import '../../theme/dsh_colors.dart';
import '../../utils/haptics.dart';

class RemoteHostsTab extends StatefulWidget {
  const RemoteHostsTab({super.key});

  @override
  State<RemoteHostsTab> createState() => _RemoteHostsTabState();
}

class _RemoteHostsTabState extends State<RemoteHostsTab> {
  Future<List<RemoteHost>>? _hostsFuture;
  String? _connectingHostId;

  bool _showPasswordLogin = false;
  bool _showServerInput = false;
  bool _isLoggingIn = false;
  String? _loginError;
  final _serverController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _emailController.addListener(_onFieldChanged);
    _passwordController.addListener(_onFieldChanged);
    _refreshIfLoggedIn();
  }

  void _onFieldChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _emailController.removeListener(_onFieldChanged);
    _passwordController.removeListener(_onFieldChanged);
    _serverController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _refreshIfLoggedIn() {
    final account = context.read<AccountService>();
    if (account.isLoggedIn) {
      setState(() {
        _hostsFuture = account.listHosts();
      });
    } else {
      setState(() {
        _hostsFuture = null;
      });
    }
  }

  Future<void> _submitPasswordLogin() async {
    if (_isLoggingIn) return;
    setState(() {
      _isLoggingIn = true;
      _loginError = null;
    });
    try {
      await context.read<AccountService>().loginWithPassword(
            email: _emailController.text.trim(),
            password: _passwordController.text,
            serverUrl: _showServerInput ? _serverController.text.trim() : null,
          );
      if (!mounted) return;
      _passwordController.clear();
      _refreshIfLoggedIn();
    } on RemoteConnectException catch (e) {
      if (mounted) {
        setState(() => _loginError = '登录失败 (${e.code}): ${e.failure.message}');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loginError = '登录失败: $e');
      }
    } finally {
      if (mounted) setState(() => _isLoggingIn = false);
    }
  }

  Future<bool> _confirmNewHostDialog(RemoteHost host) async {
    if (!mounted) return false;
    final fingerprint = host.fingerprint ?? '未知指纹';
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('信任这台主机？'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '首次连接主机「${host.name}」，请核对桌面端显示的指纹：',
              style: const TextStyle(
                color: DshColors.textSecondary,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: DshColors.bgElevated,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: DshColors.border),
              ),
              child: SelectableText(
                fingerprint,
                style: const TextStyle(
                  color: DshColors.textPrimary,
                  fontSize: 12,
                  fontFamily: 'monospace',
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('信任并连接'),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  Future<void> _connectHost(RemoteHost host) async {
    if (_connectingHostId != null) return;
    DshHaptics.light();
    final account = context.read<AccountService>();
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _connectingHostId = host.id);

    try {
      await account.connectHost(
        host,
        confirmNewHost: _confirmNewHostDialog,
      );
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('已连接到 ${host.name}')),
      );
      context.go('/');
    } on RemoteConnectException catch (e) {
      if (!mounted) return;
      if (e.code == 'PEER_IDENTITY_MISMATCH') {
        await _handleKeyChanged(host);
      } else {
        messenger.showSnackBar(
          SnackBar(content: Text('连接失败 (${e.code}): ${e.failure.message}')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text('连接失败: $e')));
    } finally {
      if (mounted) setState(() => _connectingHostId = null);
    }
  }

  Future<void> _handleKeyChanged(RemoteHost host) async {
    final reset = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(
          '主机密钥已变更',
          style: TextStyle(color: DshColors.toolError),
        ),
        content: Text(
          '主机「${host.name}」的身份公钥与之前记录不一致。如果确认桌面端已重置，请清除旧信任后再连接。',
          style: const TextStyle(color: DshColors.textSecondary, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('忘记旧密钥'),
          ),
        ],
      ),
    );
    if (reset == true && mounted) {
      await context.read<AccountService>().forgetHost(host.id);
      _refreshIfLoggedIn();
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = context.watch<AccountService>();

    if (!account.isLoggedIn) {
      return _buildUnauthenticatedView();
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: DshColors.bgBase,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: DshColors.border),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: DshColors.accentSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.qr_code_scanner_rounded,
                  color: DshColors.accent,
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '配对新的桌面端',
                      style: TextStyle(
                        color: DshColors.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      '扫描桌面端二维码绑定新设备',
                      style: TextStyle(
                        color: DshColors.textSecondary,
                        fontSize: 12,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              FilledButton(
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  minimumSize: const Size(0, 34),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(9),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                onPressed: () async {
                  DshHaptics.selection();
                  await context.push('/qr-pairing');
                  if (mounted) _refreshIfLoggedIn();
                },
                child: const Text('扫码配对'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            const Expanded(
              child: Text(
                '已配对主机',
                style: TextStyle(
                  color: DshColors.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            IconButton(
              onPressed: _refreshIfLoggedIn,
              icon: const Icon(
                Icons.refresh_rounded,
                size: 18,
                color: DshColors.textSecondary,
              ),
              tooltip: '刷新列表',
            ),
          ],
        ),
        const SizedBox(height: 6),
        FutureBuilder<List<RemoteHost>>(
          future: _hostsFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            if (snapshot.hasError) {
              return Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: DshColors.bgBase,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: DshColors.border),
                ),
                child: Column(
                  children: [
                    Text(
                      '加载失败: ${snapshot.error}',
                      style: const TextStyle(
                        color: DshColors.toolError,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: _refreshIfLoggedIn,
                      child: const Text('重试'),
                    ),
                  ],
                ),
              );
            }

            final hosts = snapshot.data ?? const <RemoteHost>[];
            if (hosts.isEmpty) {
              return Container(
                padding: const EdgeInsets.all(28),
                decoration: BoxDecoration(
                  color: DshColors.bgBase,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: DshColors.border),
                ),
                child: const Text(
                  '当前账号下还没有已配对主机，请点击上方「扫码配对」。',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: DshColors.textSecondary,
                    fontSize: 13,
                  ),
                ),
              );
            }

            return Column(
              children: [
                for (final host in hosts) ...[
                  _HostTile(
                    host: host,
                    isCurrent: account.connectedHost?.id == host.id,
                    isConnecting: _connectingHostId == host.id,
                    onTap: () => _connectHost(host),
                  ),
                  const SizedBox(height: 10),
                ],
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildUnauthenticatedView() {
    final canSubmit = !_isLoggingIn &&
        _emailController.text.trim().isNotEmpty &&
        _passwordController.text.isNotEmpty;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: DshColors.bgBase,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: DshColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(
                Icons.devices_rounded,
                size: 40,
                color: DshColors.accent,
              ),
              const SizedBox(height: 12),
              const Text(
                '连接你的 Windows 桌面端',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: DshColors.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                '扫描桌面端 DSH Remote 插件生成的配对二维码，或登录已有账号同步主机列表。',
                textAlign: TextAlign.center,
                style: TextStyle(color: DshColors.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: () async {
                  await context.push('/qr-pairing');
                  if (mounted) _refreshIfLoggedIn();
                },
                icon: const Icon(Icons.qr_code_scanner_rounded),
                label: const Text('扫描桌面端配对码'),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () =>
                    setState(() => _showPasswordLogin = !_showPasswordLogin),
                child: Text(
                  _showPasswordLogin ? '收起账号密码登录' : '使用账号密码登录',
                  style: const TextStyle(fontSize: 13),
                ),
              ),
              if (_showPasswordLogin) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _emailController,
                  enabled: !_isLoggingIn,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: '账号 / 邮箱',
                    hintText: '输入 DSH Remote 账号',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _passwordController,
                  enabled: !_isLoggingIn,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: '密码',
                    hintText: '输入账号密码',
                  ),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () =>
                        setState(() => _showServerInput = !_showServerInput),
                    child: Text(
                      _showServerInput ? '隐藏自定义服务器' : '自托管服务器地址（可选）',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ),
                if (_showServerInput) ...[
                  TextField(
                    controller: _serverController,
                    enabled: !_isLoggingIn,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: '服务器地址',
                      hintText: 'https://your-remote-server.example',
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                if (_loginError != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _loginError!,
                    style: const TextStyle(
                      color: DshColors.toolError,
                      fontSize: 12,
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                OutlinedButton(
                  onPressed: canSubmit ? _submitPasswordLogin : null,
                  child: _isLoggingIn
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('登录'),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _HostTile extends StatelessWidget {
  final RemoteHost host;
  final bool isCurrent;
  final bool isConnecting;
  final VoidCallback onTap;

  const _HostTile({
    required this.host,
    required this.isCurrent,
    required this.isConnecting,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final online = host.online;
    final lower = host.platform.toLowerCase();
    final IconData icon;
    if (lower.contains('win')) {
      icon = Icons.window_rounded;
    } else if (lower.contains('darwin') || lower.contains('mac')) {
      icon = Icons.laptop_mac_rounded;
    } else {
      icon = Icons.computer_rounded;
    }

    final (trustColor, trustLabel) = switch (host.trust) {
      RemoteHostTrust.pinned => (DshColors.toolSuccess, '已信任'),
      RemoteHostTrust.keyChanged => (DshColors.toolError, '密钥变更'),
      RemoteHostTrust.unpinned => (DshColors.toolWarning, '未固定'),
      RemoteHostTrust.unknown => (DshColors.textSecondary, '未知'),
    };

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: online && !isConnecting ? onTap : null,
      child: AnimatedOpacity(
        opacity: online ? 1.0 : 0.55,
        duration: const Duration(milliseconds: 150),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: DshColors.bgBase,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isCurrent ? DshColors.accent : DshColors.border,
              width: isCurrent ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: DshColors.bgElevated,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: DshColors.accent, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            host.name.isEmpty ? '未命名主机' : host.name,
                            style: const TextStyle(
                              color: DshColors.textPrimary,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: trustColor.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            trustLabel,
                            style: TextStyle(
                              color: trustColor,
                              fontSize: 10,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: online
                                ? DshColors.toolSuccess
                                : DshColors.textTertiary,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          isCurrent
                              ? '当前已连接'
                              : (online ? '在线' : '离线'),
                          style: TextStyle(
                            color: isCurrent
                                ? DshColors.accent
                                : DshColors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                        if ((host.harnessVersion ?? '').isNotEmpty) ...[
                          const SizedBox(width: 10),
                          Text(
                            'DSH ${host.harnessVersion}',
                            style: const TextStyle(
                              color: DshColors.textTertiary,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              if (isConnecting)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else if (online && !isCurrent)
                const Icon(
                  Icons.chevron_right_rounded,
                  color: DshColors.textTertiary,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

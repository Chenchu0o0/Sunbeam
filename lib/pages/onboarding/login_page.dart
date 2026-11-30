import 'package:dsh_remote/dsh_remote.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../data/account_service.dart';
import '../../theme/dsh_colors.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _serverController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _showServerInput = false;
  bool _isLoading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _emailController.addListener(_onFieldChanged);
    _passwordController.addListener(_onFieldChanged);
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

  bool get _canSubmit =>
      !_isLoading &&
      _emailController.text.trim().isNotEmpty &&
      _passwordController.text.isNotEmpty;

  Future<void> _submitPasswordLogin() async {
    if (!_canSubmit) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final accountService = context.read<AccountService>();
      await accountService.loginWithPassword(
        email: _emailController.text.trim(),
        password: _passwordController.text,
        serverUrl: _showServerInput ? _serverController.text.trim() : null,
      );
      if (mounted) {
        context.go('/hosts');
      }
    } on RemoteConnectException catch (e) {
      if (mounted) {
        setState(() {
          _error = '登录失败 (${e.code}): ${e.failure.message}';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = '登录失败: $e';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        color: DshColors.bgBase,
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(
                      Icons.devices_rounded,
                      size: 52,
                      color: DshColors.accent,
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Dsh Sunlit',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: DshColors.textPrimary,
                        fontSize: 30,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      '远程控制 Windows 桌面端 DSH',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: DshColors.textSecondary,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 40),
                    FilledButton.icon(
                      onPressed:
                          _isLoading ? null : () => context.push('/qr-pairing'),
                      icon: const Icon(Icons.qr_code_scanner_rounded),
                      label: const Text('扫描桌面端配对码'),
                    ),
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        const Expanded(child: Divider(color: DshColors.border)),
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 14),
                          child: Text(
                            '或使用账号密码登录',
                            style: TextStyle(
                              color: DshColors.textTertiary,
                              fontSize: 12,
                            ),
                          ),
                        ),
                        const Expanded(child: Divider(color: DshColors.border)),
                      ],
                    ),
                    const SizedBox(height: 20),
                    TextField(
                      controller: _emailController,
                      enabled: !_isLoading,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: '账号 / 邮箱',
                        hintText: '输入 DSH Remote 账号',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _passwordController,
                      enabled: !_isLoading,
                      obscureText: true,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _submitPasswordLogin(),
                      decoration: const InputDecoration(
                        labelText: '密码',
                        hintText: '输入账号密码',
                      ),
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: _isLoading
                            ? null
                            : () => setState(
                                () => _showServerInput = !_showServerInput),
                        icon: Icon(
                          _showServerInput
                              ? Icons.expand_less_rounded
                              : Icons.dns_outlined,
                          size: 16,
                        ),
                        label: Text(
                          _showServerInput ? '隐藏自定义服务器' : '使用自托管服务器（可选）',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ),
                    if (_showServerInput) ...[
                      TextField(
                        controller: _serverController,
                        enabled: !_isLoading,
                        keyboardType: TextInputType.url,
                        decoration: const InputDecoration(
                          labelText: '服务器地址',
                          hintText: 'https://your-remote-server.example',
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: DshColors.toolError.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: DshColors.toolError.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Text(
                          _error!,
                          style: const TextStyle(
                            color: DshColors.toolError,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    OutlinedButton(
                      onPressed: _canSubmit ? _submitPasswordLogin : null,
                      child: _isLoading
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('密码登录'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

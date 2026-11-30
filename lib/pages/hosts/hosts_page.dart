import 'package:dsh_remote/dsh_remote.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../data/account_service.dart';
import '../../theme/dsh_colors.dart';
import '../../widgets/common/loading_indicator.dart';

class HostsPage extends StatefulWidget {
  const HostsPage({super.key});

  @override
  State<HostsPage> createState() => _HostsPageState();
}

class _HostsPageState extends State<HostsPage> {
  late Future<List<RemoteHost>> _hostsFuture;
  String? _connectingHostId;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  void _refresh() {
    setState(() {
      _hostsFuture = context.read<AccountService>().listHosts();
    });
  }

  Future<bool> _confirmNewHostDialog(RemoteHost host) async {
    if (!mounted) return false;
    final fingerprint = host.fingerprint ?? '未知指纹';
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: DshColors.bgSurface,
        title: const Text(
          '信任这台主机？',
          style: TextStyle(color: DshColors.textPrimary),
        ),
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

  Future<void> _connectAndOpenHost(RemoteHost host) async {
    if (_connectingHostId != null) return;
    final accountService = context.read<AccountService>();
    final messenger = ScaffoldMessenger.of(context);

    setState(() => _connectingHostId = host.id);

    try {
      await accountService.connectHost(
        host,
        confirmNewHost: _confirmNewHostDialog,
      );
      if (!mounted) return;
      context.push(
        '/sessions/${host.id}',
        extra: {'hostName': host.name},
      );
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
      messenger.showSnackBar(
        SnackBar(content: Text('连接失败: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => _connectingHostId = null);
      }
    }
  }

  Future<void> _handleKeyChanged(RemoteHost host) async {
    final reset = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DshColors.bgSurface,
        title: const Text(
          '主机密钥已变更',
          style: TextStyle(color: DshColors.toolError),
        ),
        content: Text(
          '主机「${host.name}」的身份公钥与之前固定的不一致。如果确认是重装或重置了桌面端，请清除旧信任后重新连接。',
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
      _refresh();
    }
  }

  Future<void> _logout() async {
    await context.read<AccountService>().logout();
    if (mounted) {
      context.go('/login');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('主机列表'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded,
                color: DshColors.textSecondary),
            onPressed: _refresh,
            tooltip: '刷新',
          ),
          IconButton(
            icon: const Icon(Icons.qr_code_scanner_rounded,
                color: DshColors.textSecondary),
            onPressed: () => context.push('/qr-pairing'),
            tooltip: '配对新主机',
          ),
          IconButton(
            icon: const Icon(Icons.logout_rounded,
                color: DshColors.textSecondary),
            onPressed: _logout,
            tooltip: '退出登录',
          ),
        ],
      ),
      body: FutureBuilder<List<RemoteHost>>(
        future: _hostsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: DshLoadingIndicator());
          }

          if (snapshot.hasError) {
            return _ErrorView(
              error: snapshot.error.toString(),
              onRetry: _refresh,
            );
          }

          final hosts = snapshot.data ?? const <RemoteHost>[];

          if (hosts.isEmpty) {
            return _EmptyView(onPair: () => context.push('/qr-pairing'));
          }

          return RefreshIndicator(
            color: DshColors.accent,
            backgroundColor: DshColors.bgSurface,
            onRefresh: () async => _refresh(),
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              itemCount: hosts.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final host = hosts[i];
                return _HostCard(
                  host: host,
                  isConnecting: _connectingHostId == host.id,
                  onTap: () => _connectAndOpenHost(host),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class _HostCard extends StatelessWidget {
  final RemoteHost host;
  final bool isConnecting;
  final VoidCallback onTap;

  const _HostCard({
    required this.host,
    required this.isConnecting,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final online = host.online;
    final name = host.name.isEmpty ? '未命名主机' : host.name;
    final version = host.harnessVersion ?? '';

    return GestureDetector(
      onTap: online && !isConnecting ? onTap : null,
      child: AnimatedOpacity(
        opacity: online ? 1.0 : 0.55,
        duration: const Duration(milliseconds: 150),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: DshColors.bgSurface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: online
                  ? DshColors.border
                  : DshColors.border.withValues(alpha: 0.5),
            ),
          ),
          child: Row(
            children: [
              _PlatformIcon(platform: host.platform),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            name,
                            style: const TextStyle(
                              color: DshColors.textPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        _TrustBadge(trust: host.trust),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        _OnlineDot(online: online),
                        const SizedBox(width: 6),
                        Text(
                          online ? '在线' : '离线',
                          style: const TextStyle(
                            color: DshColors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                        if (version.isNotEmpty) ...[
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'DSH $version',
                              style: const TextStyle(
                                color: DshColors.textTertiary,
                                fontSize: 11,
                              ),
                              overflow: TextOverflow.ellipsis,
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
              else if (online)
                const Icon(
                  Icons.chevron_right_rounded,
                  color: DshColors.textTertiary,
                  size: 20,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlatformIcon extends StatelessWidget {
  final String platform;

  const _PlatformIcon({required this.platform});

  @override
  Widget build(BuildContext context) {
    final lower = platform.toLowerCase();
    final IconData icon;
    if (lower.contains('win')) {
      icon = Icons.window;
    } else if (lower.contains('darwin') || lower.contains('mac')) {
      icon = Icons.apple;
    } else if (lower.contains('linux')) {
      icon = Icons.memory;
    } else {
      icon = Icons.computer;
    }

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: DshColors.bgElevated,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Icon(icon, color: DshColors.accent, size: 20),
    );
  }
}

class _OnlineDot extends StatelessWidget {
  final bool online;

  const _OnlineDot({required this.online});

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: 8,
      height: 8,
      decoration: BoxDecoration(
        color: online ? DshColors.toolSuccess : DshColors.textTertiary,
        shape: BoxShape.circle,
      ),
    );
  }
}

class _TrustBadge extends StatelessWidget {
  final RemoteHostTrust trust;

  const _TrustBadge({required this.trust});

  @override
  Widget build(BuildContext context) {
    final (color, label) = switch (trust) {
      RemoteHostTrust.pinned => (DshColors.toolSuccess, '已信任'),
      RemoteHostTrust.keyChanged => (DshColors.toolError, '密钥变更'),
      RemoteHostTrust.unpinned => (DshColors.toolWarning, '未固定'),
      RemoteHostTrust.unknown => (DshColors.textSecondary, '未知'),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        border: Border.all(color: color.withValues(alpha: 0.3)),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

class _EmptyView extends StatelessWidget {
  final VoidCallback onPair;

  const _EmptyView({required this.onPair});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(
            Icons.storage_rounded,
            size: 64,
            color: DshColors.textTertiary,
          ),
          const SizedBox(height: 16),
          const Text(
            '还没有配对主机',
            style: TextStyle(
              color: DshColors.textSecondary,
              fontSize: 16,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            '点击下方按钮扫描桌面端 QR 配对',
            style: TextStyle(
              color: DshColors.textTertiary,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: onPair,
            icon: const Icon(Icons.qr_code_2),
            label: const Text('开始配对'),
          ),
        ],
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  final String error;
  final VoidCallback onRetry;

  const _ErrorView({required this.error, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(
            Icons.error_outline_rounded,
            size: 64,
            color: DshColors.toolError,
          ),
          const SizedBox(height: 16),
          const Text(
            '加载失败',
            style: TextStyle(
              color: DshColors.textSecondary,
              fontSize: 16,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Text(
              error,
              style: const TextStyle(
                color: DshColors.textTertiary,
                fontSize: 12,
              ),
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(height: 24),
          OutlinedButton(
            onPressed: onRetry,
            child: const Text('重试'),
          ),
        ],
      ),
    );
  }
}

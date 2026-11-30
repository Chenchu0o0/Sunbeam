import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../data/account_service.dart';
import '../../data/sessions_provider.dart';
import '../../theme/dsh_colors.dart';
import '../../widgets/settings/models_settings_tab.dart';
import '../../widgets/settings/plugins_settings_tab.dart';
import '../../widgets/settings/remote_hosts_tab.dart';

class SettingsPage extends StatefulWidget {
  final int initialTab;

  const SettingsPage({super.key, this.initialTab = 0});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late int _selectedIndex;

  static const _tabs = [
    (icon: Icons.desktop_windows_outlined, label: '远程主机'),
    (icon: Icons.storage_outlined, label: '模型'),
    (icon: Icons.extension_outlined, label: '插件'),
    (icon: Icons.inventory_2_outlined, label: '归档会话'),
    (icon: Icons.person_outline_rounded, label: '账号与状态'),
  ];

  @override
  void initState() {
    super.initState();
    _selectedIndex = widget.initialTab.clamp(0, _tabs.length - 1);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DshColors.bgSidebar,
      appBar: AppBar(
        backgroundColor: DshColors.bgSidebar,
        title: const Text('设置'),
      ),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: Row(
              children: [
                for (var i = 0; i < _tabs.length; i++) ...[
                  _SettingsTabChip(
                    icon: _tabs[i].icon,
                    label: _tabs[i].label,
                    selected: _selectedIndex == i,
                    onTap: () => setState(() => _selectedIndex = i),
                  ),
                  if (i < _tabs.length - 1) const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          const Divider(height: 1, color: DshColors.borderLight),
          Expanded(
            child: switch (_selectedIndex) {
              0 => const RemoteHostsTab(),
              1 => const ModelsSettingsTab(),
              2 => const PluginsSettingsTab(),
              3 => const _ArchivedSessionsTab(),
              _ => const _AccountOverviewTab(),
            },
          ),
        ],
      ),
    );
  }
}

class _SettingsTabChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SettingsTabChip({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? DshColors.bgBase : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? DshColors.border : Colors.transparent,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 16,
              color: selected ? DshColors.textPrimary : DshColors.textSecondary,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: selected
                    ? DshColors.textPrimary
                    : DshColors.textSecondary,
                fontSize: 13,
                fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ArchivedSessionsTab extends StatefulWidget {
  const _ArchivedSessionsTab();

  @override
  State<_ArchivedSessionsTab> createState() => _ArchivedSessionsTabState();
}

class _ArchivedSessionsTabState extends State<_ArchivedSessionsTab> {
  SessionsProvider? _provider;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final client = context.watch<AccountService>().activeClient;
    if (client != null && _provider?.client != client) {
      _provider?.dispose();
      _provider = SessionsProvider(client: client)..start();
    } else if (client == null) {
      _provider?.dispose();
      _provider = null;
    }
  }

  @override
  void dispose() {
    _provider?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = _provider;
    if (provider == null) {
      return const Center(
        child: Text(
          '请先在「远程主机」中连接桌面端主机',
          style: TextStyle(color: DshColors.textSecondary, fontSize: 13),
        ),
      );
    }

    return AnimatedBuilder(
      animation: provider,
      builder: (context, _) {
        final list = provider.archivedSessions;
        if (provider.isLoading && list.isEmpty) {
          return const Center(child: CircularProgressIndicator());
        }
        if (list.isEmpty) {
          return const Center(
            child: Text(
              '没有已归档的会话',
              style: TextStyle(color: DshColors.textSecondary, fontSize: 13),
            ),
          );
        }

        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: list.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (_, index) {
            final s = list[index];
            final title = (s.title?.trim().isNotEmpty ?? false)
                ? s.title!
                : s.sessionId;
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: DshColors.bgBase,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: DshColors.border),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            color: DshColors.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          DateFormat('yyyy-MM-dd HH:mm')
                              .format(s.updatedAt.toLocal()),
                          style: const TextStyle(
                            color: DshColors.textTertiary,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton(
                    onPressed: () => provider.unarchiveSession(s.sessionId),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      minimumSize: const Size(0, 32),
                    ),
                    child: const Text('恢复', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _AccountOverviewTab extends StatelessWidget {
  const _AccountOverviewTab();

  @override
  Widget build(BuildContext context) {
    final account = context.watch<AccountService>();
    final user = account.currentUser;
    final host = account.connectedHost;
    final connState = account.connectionState;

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
              CircleAvatar(
                radius: 22,
                backgroundColor: DshColors.accentSoft,
                child: Text(
                  (user?.account.isNotEmpty ?? false)
                      ? user!.account[0].toUpperCase()
                      : '晴',
                  style: const TextStyle(
                    color: DshColors.accent,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      user?.account ?? '未登录远程账号',
                      style: const TextStyle(
                        color: DshColors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '服务器：${account.serverUrl}',
                      style: const TextStyle(
                        color: DshColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: DshColors.bgBase,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: DshColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '当前远程连接',
                style: TextStyle(
                  color: DshColors.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                host != null
                    ? '主机：${account.displayNameForHost(host)} (${host.platform})'
                    : '未连接任何主机',
                style: const TextStyle(
                  color: DshColors.textPrimary,
                  fontSize: 14,
                ),
              ),
              if (connState != null) ...[
                const SizedBox(height: 4),
                Text(
                  '链路：${connState.phase.name}${connState.transport != null ? ' via ${connState.transport}' : ''}',
                  style: const TextStyle(
                    color: DshColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
              if (host != null) ...[
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () => account.disconnectHost(),
                  child: const Text('断开当前主机'),
                ),
              ],
            ],
          ),
        ),
        if (account.isLoggedIn) ...[
          const SizedBox(height: 16),
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: DshColors.toolError,
              side: BorderSide(color: DshColors.toolError.withValues(alpha: 0.4)),
            ),
            onPressed: () async {
              await account.logout();
            },
            child: const Text('退出当前账号登录'),
          ),
        ],
      ],
    );
  }
}

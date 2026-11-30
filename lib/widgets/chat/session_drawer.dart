import 'package:dsh_remote/dsh_remote.dart';
import 'package:flutter/material.dart';
import '../../data/sessions_provider.dart';
import '../../theme/dsh_colors.dart';
import '../../utils/haptics.dart';
import '../common/dsh_brand_logo.dart';

class SessionDrawer extends StatefulWidget {
  final SessionsProvider? sessionsProvider;
  final RemoteUser? currentUser;
  final RemoteHost? connectedHost;
  final String? connectedHostName;
  final String? currentSessionId;
  final void Function(String sessionId, String title) onSelectSession;
  final Future<void> Function({String? workspaceId}) onCreateSession;
  final VoidCallback onOpenRemoteSettings;
  final VoidCallback onOpenGeneralSettings;
  final VoidCallback onOpenModelSettings;
  final VoidCallback onOpenPluginsSettings;
  final VoidCallback onOpenArchivedSessions;
  final VoidCallback onOpenAppearanceSettings;

  const SessionDrawer({
    super.key,
    required this.sessionsProvider,
    required this.currentUser,
    required this.connectedHost,
    this.connectedHostName,
    required this.currentSessionId,
    required this.onSelectSession,
    required this.onCreateSession,
    required this.onOpenRemoteSettings,
    required this.onOpenGeneralSettings,
    required this.onOpenModelSettings,
    required this.onOpenPluginsSettings,
    required this.onOpenArchivedSessions,
    required this.onOpenAppearanceSettings,
  });

  @override
  State<SessionDrawer> createState() => _SessionDrawerState();
}

class _SessionDrawerState extends State<SessionDrawer> {
  final Set<String> _collapsedWorkspaceIds = {};
  bool _showSearch = false;
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _formatRelativeTime(DateTime time) {
    final diff = DateTime.now().difference(time);
    if (diff.inMinutes < 1) return '刚刚';
    if (diff.inHours < 1) return '${diff.inMinutes}分';
    if (diff.inDays < 1) return '${diff.inHours}小时';
    if (diff.inDays < 30) return '${diff.inDays}天';
    return '${time.month}/${time.day}';
  }

  Future<void> _renameSession(
    SessionsProvider provider,
    SessionSummary session,
  ) async {
    final controller = TextEditingController(text: session.title ?? '');
    final nextTitle = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('重命名会话'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: '输入新的会话标题'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (nextTitle == null || nextTitle.isEmpty) return;
    await provider.renameSession(session.sessionId, nextTitle);
  }

  String _displayAccountName() {
    final acc = widget.currentUser?.account;
    if (acc == null || acc.isEmpty) return '设置与登录';
    if (acc.startsWith('dsh-device:')) {
      return widget.connectedHostName ?? widget.connectedHost?.name ?? '已配对设备';
    }
    return acc;
  }

  String _avatarLetter() {
    final name = _displayAccountName();
    if (name == '设置与登录' || name == '已配对设备') return '晴';
    return name[0].toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.dsh;
    final provider = widget.sessionsProvider;

    return Drawer(
      width: 296,
      backgroundColor: p.bgSidebar,
      surfaceTintColor: Colors.transparent,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(18, 12, 16, 12),
              child: DshBrandHeader(),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Material(
                color: p.bgBase,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () async {
                    Navigator.of(context).pop();
                    await widget.onCreateSession();
                  },
                  child: Container(
                    height: 42,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: p.border),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.add_circle_outline_rounded,
                          size: 17,
                          color: p.textPrimary,
                        ),
                        const SizedBox(width: 7),
                        Text(
                          '新会话',
                          style: TextStyle(
                            color: p.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            _SidebarMenuItem(
              icon: Icons.extension_outlined,
              label: '插件',
              onTap: () {
                Navigator.of(context).pop();
                widget.onOpenPluginsSettings();
              },
            ),
            _SidebarMenuItem(
              icon: Icons.storage_outlined,
              label: '模型与 API',
              onTap: () {
                Navigator.of(context).pop();
                widget.onOpenModelSettings();
              },
            ),
            _SidebarMenuItem(
              icon: Icons.palette_outlined,
              label: '外观与光效',
              onTap: () {
                Navigator.of(context).pop();
                widget.onOpenAppearanceSettings();
              },
            ),
            _SidebarMenuItem(
              icon: Icons.inventory_2_outlined,
              label: '归档会话',
              onTap: () {
                Navigator.of(context).pop();
                widget.onOpenArchivedSessions();
              },
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 4, 10, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '工作区',
                      style: TextStyle(
                        color: p.textTertiary,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    iconSize: 17,
                    color: _showSearch ? p.accent : p.textSecondary,
                    onPressed: () {
                      setState(() {
                        _showSearch = !_showSearch;
                        if (!_showSearch) {
                          _searchQuery = '';
                          _searchController.clear();
                        }
                      });
                    },
                    icon: const Icon(Icons.search_rounded),
                    tooltip: '搜索会话',
                  ),
                  if (provider != null)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      iconSize: 17,
                      color: p.textSecondary,
                      onPressed: () => provider.refresh(),
                      icon: const Icon(Icons.refresh_rounded),
                      tooltip: '同步工作区',
                    ),
                ],
              ),
            ),
            if (_showSearch)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 2, 14, 8),
                child: TextField(
                  controller: _searchController,
                  onChanged: (v) => setState(() => _searchQuery = v.trim()),
                  style: TextStyle(fontSize: 13, color: p.textPrimary),
                  decoration: const InputDecoration(
                    hintText: '搜索会话标题…',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                  ),
                ),
              ),
            Expanded(
              child: provider == null
                  ? _buildDisconnectedState(p)
                  : AnimatedBuilder(
                      animation: provider,
                      builder: (context, _) =>
                          _buildWorkspaceList(p, provider),
                    ),
            ),
            Divider(height: 1, color: p.borderLight),
            _BottomFooterItem(
              icon: Icons.desktop_windows_outlined,
              label: 'Remote',
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: widget.connectedHost != null
                          ? DshColors.toolSuccess
                          : p.textTertiary,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 110),
                    child: Text(
                      widget.connectedHostName ??
                          widget.connectedHost?.name ??
                          '未连接',
                      style: TextStyle(
                        color: p.textSecondary,
                        fontSize: 12,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              onTap: () {
                Navigator.of(context).pop();
                widget.onOpenRemoteSettings();
              },
            ),
            _BottomFooterItem(
              leading: CircleAvatar(
                radius: 13,
                backgroundColor: p.accentSoft,
                child: Text(
                  _avatarLetter(),
                  style: TextStyle(
                    color: p.accent,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              label: _displayAccountName(),
              trailing: Icon(
                Icons.settings_outlined,
                size: 16,
                color: p.textTertiary,
              ),
              onTap: () {
                Navigator.of(context).pop();
                widget.onOpenGeneralSettings();
              },
            ),
            const SizedBox(height: 4),
          ],
        ),
      ),
    );
  }

  Widget _buildDisconnectedState(DshPalette p) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.link_off_rounded,
            size: 36,
            color: p.textTertiary,
          ),
          const SizedBox(height: 10),
          Text(
            '尚未连接桌面端主机',
            style: TextStyle(
              color: p.textSecondary,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '点击下方 Remote 配对或连接你的 Windows DSH',
            textAlign: TextAlign.center,
            style: TextStyle(color: p.textTertiary, fontSize: 12),
          ),
          const SizedBox(height: 14),
          OutlinedButton(
            onPressed: () {
              Navigator.of(context).pop();
              widget.onOpenRemoteSettings();
            },
            child: const Text('前往配对连接', style: TextStyle(fontSize: 13)),
          ),
        ],
      ),
    );
  }

  Widget _buildWorkspaceList(DshPalette p, SessionsProvider provider) {
    if (provider.isLoading && provider.activeSessions.isEmpty) {
      return const Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }

    final workspaces = provider.workspaces;
    final ungrouped = provider.ungroupedSessions;
    final query = _searchQuery.toLowerCase();

    bool matches(SessionSummary s) {
      if (query.isEmpty) return true;
      final t = (s.title ?? s.sessionId).toLowerCase();
      return t.contains(query);
    }

    if (workspaces.isEmpty && ungrouped.isEmpty) {
      return Center(
        child: Text(
          '暂无会话',
          style: TextStyle(color: p.textTertiary, fontSize: 13),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      children: [
        for (final ws in workspaces) ...[
          _buildWorkspaceSection(
            p: p,
            provider: provider,
            id: ws.workspaceId,
            title: ws.title.isNotEmpty ? ws.title : ws.path,
            sessions: provider.sessionsInWorkspace(ws).where(matches).toList(),
            workspaceIdForNew: ws.workspaceId,
          ),
        ],
        if (ungrouped.isNotEmpty || workspaces.isEmpty)
          _buildWorkspaceSection(
            p: p,
            provider: provider,
            id: '__default__',
            title: '默认工作区',
            sessions: ungrouped.where(matches).toList(),
            workspaceIdForNew: null,
          ),
      ],
    );
  }

  Widget _buildWorkspaceSection({
    required DshPalette p,
    required SessionsProvider provider,
    required String id,
    required String title,
    required List<SessionSummary> sessions,
    required String? workspaceIdForNew,
  }) {
    final collapsed = _collapsedWorkspaceIds.contains(id);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () {
            setState(() {
              if (collapsed) {
                _collapsedWorkspaceIds.remove(id);
              } else {
                _collapsedWorkspaceIds.add(id);
              }
            });
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            child: Row(
              children: [
                Icon(
                  Icons.folder_outlined,
                  size: 16,
                  color: p.textSecondary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      color: p.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (workspaceIdForNew != null)
                  InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () async {
                      Navigator.of(context).pop();
                      await widget.onCreateSession(
                        workspaceId: workspaceIdForNew,
                      );
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: Icon(
                        Icons.add_rounded,
                        size: 15,
                        color: p.textTertiary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (!collapsed)
          for (final s in sessions) _buildSessionRow(p, provider, s),
      ],
    );
  }

  Widget _buildSessionRow(
    DshPalette p,
    SessionsProvider provider,
    SessionSummary s,
  ) {
    final isCurrent = s.sessionId == widget.currentSessionId;
    final isPinned = provider.pinnedSessionIds.contains(s.sessionId);
    final title = (s.title?.trim().isNotEmpty ?? false)
        ? s.title!
        : (s.blank ? '新会话' : s.sessionId);
    final timeStr = _formatRelativeTime(s.updatedAt.toLocal());

    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () {
          DshHaptics.selection();
          Navigator.of(context).pop();
          if (!isCurrent) {
            widget.onSelectSession(s.sessionId, title);
          }
        },
        onLongPress: () {
          DshHaptics.medium();
          _showSessionActions(provider, s, isPinned);
        },
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 7, 8, 7),
          decoration: BoxDecoration(
            color: isCurrent ? p.bgHover : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 20,
                child: isPinned
                    ? const Icon(
                        Icons.star_rounded,
                        size: 15,
                        color: DshColors.starGold,
                      )
                    : (s.running
                        ? SizedBox(
                            width: 11,
                            height: 11,
                            child: CircularProgressIndicator(
                              strokeWidth: 1.6,
                              color: p.accent,
                            ),
                          )
                        : const SizedBox.shrink()),
              ),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: p.textPrimary,
                    fontSize: 13,
                    fontWeight: isCurrent ? FontWeight.w600 : FontWeight.normal,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                timeStr,
                style: TextStyle(
                  color: p.textTertiary,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showSessionActions(
    SessionsProvider provider,
    SessionSummary s,
    bool isPinned,
  ) async {
    final p = context.dsh;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: p.bgBase,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        final sheetPalette = ctx.dsh;
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Icon(
                  isPinned ? Icons.star_border_rounded : Icons.star_rounded,
                  color: DshColors.starGold,
                ),
                title: Text(
                  isPinned ? '取消置顶' : '置顶会话',
                  style: TextStyle(color: sheetPalette.textPrimary),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  provider.togglePin(s.sessionId);
                },
              ),
              ListTile(
                leading: Icon(
                  Icons.edit_outlined,
                  color: sheetPalette.textSecondary,
                ),
                title: Text(
                  '重命名',
                  style: TextStyle(color: sheetPalette.textPrimary),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _renameSession(provider, s);
                },
              ),
              ListTile(
                leading: Icon(
                  Icons.archive_outlined,
                  color: sheetPalette.textSecondary,
                ),
                title: Text(
                  '归档会话',
                  style: TextStyle(color: sheetPalette.textPrimary),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  provider.archiveSession(s.sessionId);
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SidebarMenuItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _SidebarMenuItem({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.dsh;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 1),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              Icon(icon, size: 17, color: p.textSecondary),
              const SizedBox(width: 10),
              Text(
                label,
                style: TextStyle(
                  color: p.textPrimary,
                  fontSize: 13.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BottomFooterItem extends StatelessWidget {
  final IconData? icon;
  final Widget? leading;
  final String label;
  final Widget? trailing;
  final VoidCallback onTap;

  const _BottomFooterItem({
    this.icon,
    this.leading,
    required this.label,
    this.trailing,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.dsh;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            if (leading != null)
              leading!
            else if (icon != null)
              Icon(icon, size: 18, color: p.textSecondary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: p.textPrimary,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

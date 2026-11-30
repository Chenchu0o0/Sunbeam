import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../data/sessions_provider.dart';
import '../../theme/dsh_colors.dart';

class SessionDrawer extends StatefulWidget {
  final DshClient client;
  final String hostName;
  final String currentSessionId;
  final void Function(String sessionId, String title) onSelectSession;
  final Future<void> Function() onCreateSession;
  final VoidCallback onSwitchHost;

  const SessionDrawer({
    super.key,
    required this.client,
    required this.hostName,
    required this.currentSessionId,
    required this.onSelectSession,
    required this.onCreateSession,
    required this.onSwitchHost,
  });

  @override
  State<SessionDrawer> createState() => _SessionDrawerState();
}

class _SessionDrawerState extends State<SessionDrawer> {
  late final SessionsProvider _sessionsProvider;

  @override
  void initState() {
    super.initState();
    _sessionsProvider = SessionsProvider(client: widget.client)..start();
  }

  @override
  void dispose() {
    _sessionsProvider.dispose();
    super.dispose();
  }

  Future<void> _renameSession(SessionSummary session) async {
    final initial = session.title ?? '';
    final controller = TextEditingController(text: initial);
    final newTitle = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DshColors.bgSurface,
        title: const Text(
          '重命名会话',
          style: TextStyle(color: DshColors.textPrimary),
        ),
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
    if (newTitle == null || newTitle.isEmpty) return;

    await _sessionsProvider.renameSession(session.sessionId, newTitle);
  }

  Future<void> _archiveSession(SessionSummary session) async {
    await _sessionsProvider.archiveSession(session.sessionId);
  }

  @override
  Widget build(BuildContext context) {
    return Drawer(
      backgroundColor: DshColors.bgBase,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
              child: Row(
                children: [
                  const Icon(
                    Icons.computer_rounded,
                    color: DshColors.accent,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      widget.hostName,
                      style: const TextStyle(
                        color: DshColors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  TextButton(
                    onPressed: widget.onSwitchHost,
                    child: const Text('切换主机', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: FilledButton.icon(
                onPressed: () async {
                  Navigator.of(context).pop();
                  await widget.onCreateSession();
                },
                icon: const Icon(Icons.add_comment_rounded, size: 18),
                label: const Text('新建对话'),
              ),
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      '桌面端实时会话',
                      style: TextStyle(
                        color: DshColors.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => _sessionsProvider.refresh(),
                    icon: const Icon(
                      Icons.refresh_rounded,
                      size: 18,
                      color: DshColors.textTertiary,
                    ),
                    visualDensity: VisualDensity.compact,
                    tooltip: '立即同步',
                  ),
                ],
              ),
            ),
            Expanded(
              child: AnimatedBuilder(
                animation: _sessionsProvider,
                builder: (context, _) {
                  final sessions = _sessionsProvider.sessions;
                  if (_sessionsProvider.isLoading && sessions.isEmpty) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (_sessionsProvider.error != null && sessions.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          '同步失败: ${_sessionsProvider.error}',
                          style: const TextStyle(
                            color: DshColors.textSecondary,
                            fontSize: 12,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    );
                  }
                  if (sessions.isEmpty) {
                    return const Center(
                      child: Text(
                        '暂无其他会话',
                        style: TextStyle(
                          color: DshColors.textTertiary,
                          fontSize: 13,
                        ),
                      ),
                    );
                  }

                  return ListView.builder(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    itemCount: sessions.length,
                    itemBuilder: (_, index) {
                      final s = sessions[index];
                      final isCurrent = s.sessionId == widget.currentSessionId;
                      final title = (s.title?.trim().isNotEmpty ?? false)
                          ? s.title!
                          : (s.blank ? '空白会话' : s.sessionId);
                      final dateStr =
                          DateFormat('MM-dd HH:mm').format(s.updatedAt.toLocal());

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () {
                            Navigator.of(context).pop();
                            if (!isCurrent) {
                              widget.onSelectSession(s.sessionId, title);
                            }
                          },
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
                            decoration: BoxDecoration(
                              color: isCurrent
                                  ? DshColors.accent.withValues(alpha: 0.14)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isCurrent
                                    ? DshColors.accent.withValues(alpha: 0.45)
                                    : Colors.transparent,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  s.running
                                      ? Icons.play_circle_outline_rounded
                                      : Icons.chat_bubble_outline_rounded,
                                  size: 16,
                                  color: s.running
                                      ? DshColors.toolRunning
                                      : (isCurrent
                                          ? DshColors.accent
                                          : DshColors.textTertiary),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        title,
                                        style: TextStyle(
                                          color: isCurrent
                                              ? DshColors.textPrimary
                                              : DshColors.textSecondary,
                                          fontSize: 13,
                                          fontWeight: isCurrent
                                              ? FontWeight.w600
                                              : FontWeight.normal,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        dateStr,
                                        style: const TextStyle(
                                          color: DshColors.textTertiary,
                                          fontSize: 10,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                PopupMenuButton<String>(
                                  icon: const Icon(
                                    Icons.more_vert_rounded,
                                    size: 16,
                                    color: DshColors.textTertiary,
                                  ),
                                  color: DshColors.bgElevated,
                                  onSelected: (action) {
                                    if (action == 'rename') {
                                      _renameSession(s);
                                    } else if (action == 'archive') {
                                      _archiveSession(s);
                                    }
                                  },
                                  itemBuilder: (_) => const [
                                    PopupMenuItem(
                                      value: 'rename',
                                      child: Text('重命名'),
                                    ),
                                    PopupMenuItem(
                                      value: 'archive',
                                      child: Text('归档'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

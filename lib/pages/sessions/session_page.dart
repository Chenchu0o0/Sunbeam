import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../data/account_service.dart';
import '../../data/sessions_provider.dart';
import '../../theme/dsh_colors.dart';
import '../../widgets/common/loading_indicator.dart';

class SessionPage extends StatefulWidget {
  final String hostId;
  final String hostName;

  const SessionPage({
    super.key,
    required this.hostId,
    required this.hostName,
  });

  @override
  State<SessionPage> createState() => _SessionPageState();
}

class _SessionPageState extends State<SessionPage> {
  SessionsProvider? _sessionsProvider;
  bool _isCreating = false;

  @override
  void initState() {
    super.initState();
    final client = context.read<AccountService>().activeClient;
    if (client != null) {
      _sessionsProvider = SessionsProvider(client: client)..start();
    }
  }

  @override
  void dispose() {
    _sessionsProvider?.dispose();
    super.dispose();
  }

  Future<void> _createSession() async {
    final provider = _sessionsProvider;
    if (provider == null || _isCreating) return;

    setState(() => _isCreating = true);
    try {
      final created = await provider.createSession();
      if (!mounted) return;
      await context.push(
        '/chat/${widget.hostId}/${created.sessionId}',
        extra: {
          'hostName': widget.hostName,
          'title': '新对话',
        },
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('创建会话失败: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => _isCreating = false);
      }
    }
  }

  Future<void> _renameSession(SessionSummary session) async {
    final provider = _sessionsProvider;
    if (provider == null) return;
    final controller = TextEditingController(text: session.title ?? '');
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
    await provider.renameSession(session.sessionId, newTitle);
  }

  Future<void> _archiveSession(SessionSummary session) async {
    await _sessionsProvider?.archiveSession(session.sessionId);
  }

  @override
  Widget build(BuildContext context) {
    final provider = _sessionsProvider;
    if (provider == null) {
      return Scaffold(
        appBar: AppBar(title: Text('${widget.hostName} · 会话')),
        body: const Center(
          child: Text(
            '当前未连接到主机，请返回重试',
            style: TextStyle(color: DshColors.textSecondary),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.hostName} · 会话'),
        actions: [
          IconButton(
            icon: const Icon(
              Icons.refresh_rounded,
              color: DshColors.textSecondary,
            ),
            onPressed: () => provider.refresh(),
            tooltip: '同步会话',
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _isCreating ? null : _createSession,
        backgroundColor: DshColors.accent,
        foregroundColor: Colors.white,
        icon: _isCreating
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : const Icon(Icons.add_comment_rounded),
        label: const Text('新建对话'),
      ),
      body: AnimatedBuilder(
        animation: provider,
        builder: (context, _) {
          final sessions = provider.sessions;

          if (provider.isLoading && sessions.isEmpty) {
            return const Center(child: DshLoadingIndicator());
          }

          if (provider.error != null && sessions.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      size: 48,
                      color: DshColors.toolError,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      provider.error!,
                      style: const TextStyle(color: DshColors.textSecondary),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    OutlinedButton(
                      onPressed: () => provider.refresh(),
                      child: const Text('重试'),
                    ),
                  ],
                ),
              ),
            );
          }

          if (sessions.isEmpty) {
            return const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.forum_outlined,
                    size: 56,
                    color: DshColors.textTertiary,
                  ),
                  SizedBox(height: 14),
                  Text(
                    '暂无会话',
                    style: TextStyle(
                      color: DshColors.textSecondary,
                      fontSize: 16,
                    ),
                  ),
                  SizedBox(height: 8),
                  Text(
                    '点击右下角「新建对话」开始远程操控',
                    style: TextStyle(
                      color: DshColors.textTertiary,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            );
          }

          return RefreshIndicator(
            color: DshColors.accent,
            backgroundColor: DshColors.bgSurface,
            onRefresh: () => provider.refresh(),
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
              itemCount: sessions.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (_, index) {
                final session = sessions[index];
                final title = (session.title?.trim().isNotEmpty ?? false)
                    ? session.title!
                    : (session.blank ? '空白会话' : session.sessionId);
                final updatedText =
                    DateFormat('MM-dd HH:mm').format(session.updatedAt.toLocal());

                return InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () {
                    context.push(
                      '/chat/${widget.hostId}/${session.sessionId}',
                      extra: {
                        'hostName': widget.hostName,
                        'title': title,
                      },
                    );
                  },
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(14, 14, 6, 14),
                    decoration: BoxDecoration(
                      color: DshColors.bgSurface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: DshColors.border),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: DshColors.bgElevated,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(
                            session.running
                                ? Icons.play_circle_outline_rounded
                                : Icons.chat_bubble_outline_rounded,
                            color: session.running
                                ? DshColors.toolRunning
                                : DshColors.accent,
                            size: 20,
                          ),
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
                                      title,
                                      style: const TextStyle(
                                        color: DshColors.textPrimary,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    updatedText,
                                    style: const TextStyle(
                                      color: DshColors.textTertiary,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                              if (session.cwd != null &&
                                  session.cwd!.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  session.cwd!,
                                  style: const TextStyle(
                                    color: DshColors.textSecondary,
                                    fontSize: 12,
                                    fontFamily: 'monospace',
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ],
                          ),
                        ),
                        PopupMenuButton<String>(
                          icon: const Icon(
                            Icons.more_vert_rounded,
                            size: 18,
                            color: DshColors.textTertiary,
                          ),
                          color: DshColors.bgElevated,
                          onSelected: (action) {
                            if (action == 'rename') {
                              _renameSession(session);
                            } else if (action == 'archive') {
                              _archiveSession(session);
                            }
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: 'rename', child: Text('重命名')),
                            PopupMenuItem(value: 'archive', child: Text('归档')),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

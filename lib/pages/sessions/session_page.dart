import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../data/account_service.dart';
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
  late Future<List<SessionSummary>> _sessionsFuture;
  bool _isCreating = false;

  @override
  void initState() {
    super.initState();
    _loadSessions();
  }

  void _loadSessions() {
    final client = context.read<AccountService>().activeClient;
    setState(() {
      if (client == null) {
        _sessionsFuture = Future.error('当前未连接到主机，请返回重试');
      } else {
        _sessionsFuture = client.listSessions().then(
              (list) => list.where((s) => !s.isSubagent).toList(growable: false),
            );
      }
    });
  }

  Future<void> _createSession() async {
    final client = context.read<AccountService>().activeClient;
    if (client == null || _isCreating) return;

    setState(() => _isCreating = true);
    try {
      final created = await client.createSession();
      if (!mounted) return;
      await context.push(
        '/chat/${widget.hostId}/${created.sessionId}',
        extra: {
          'hostName': widget.hostName,
          'title': '新对话',
        },
      );
      if (mounted) _loadSessions();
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.hostName} · 会话'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded,
                color: DshColors.textSecondary),
            onPressed: _loadSessions,
            tooltip: '刷新会话',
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
      body: FutureBuilder<List<SessionSummary>>(
        future: _sessionsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: DshLoadingIndicator());
          }

          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline_rounded,
                        size: 48, color: DshColors.toolError),
                    const SizedBox(height: 12),
                    Text(
                      snapshot.error.toString(),
                      style: const TextStyle(color: DshColors.textSecondary),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    OutlinedButton(
                      onPressed: _loadSessions,
                      child: const Text('重试'),
                    ),
                  ],
                ),
              ),
            );
          }

          final sessions = snapshot.data ?? const <SessionSummary>[];
          if (sessions.isEmpty) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.forum_outlined,
                    size: 56,
                    color: DshColors.textTertiary,
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    '暂无会话',
                    style: TextStyle(
                      color: DshColors.textSecondary,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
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
            onRefresh: () async => _loadSessions(),
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
              itemCount: sessions.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, index) {
                final session = sessions[index];
                final title = (session.title?.trim().isNotEmpty ?? false)
                    ? session.title!
                    : (session.blank ? '空白会话' : session.sessionId);
                final updatedText =
                    DateFormat('MM-dd HH:mm').format(session.updatedAt.toLocal());

                return InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () async {
                    await context.push(
                      '/chat/${widget.hostId}/${session.sessionId}',
                      extra: {
                        'hostName': widget.hostName,
                        'title': title,
                      },
                    );
                    if (mounted) _loadSessions();
                  },
                  child: Container(
                    padding: const EdgeInsets.all(14),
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
                        const SizedBox(width: 6),
                        const Icon(
                          Icons.chevron_right_rounded,
                          color: DshColors.textTertiary,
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

import 'dart:async';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../data/account_service.dart';
import '../../data/chat_provider.dart';
import '../../theme/dsh_colors.dart';
import '../../widgets/approval/approval_banner.dart';
import '../../widgets/chat/model_picker_sheet.dart';
import '../../widgets/chat/permission_picker_sheet.dart';
import '../../widgets/chat/question_card.dart';
import '../../widgets/chat/session_drawer.dart';
import '../../widgets/chat/todo_progress_bar.dart';
import '../../widgets/common/loading_indicator.dart';
import '../../widgets/message/tool_group_card.dart';

class ChatPage extends StatefulWidget {
  final String hostId;
  final String hostName;
  final String sessionId;
  final String? initialTitle;

  const ChatPage({
    super.key,
    required this.hostId,
    required this.hostName,
    required this.sessionId,
    this.initialTitle,
  });

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> with WidgetsBindingObserver {
  ChatProvider? _provider;
  DshClient? _client;
  final _inputController = TextEditingController();
  final _scrollController = ScrollController();
  final _focusNode = FocusNode();
  int _lastItemCount = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final client = context.read<AccountService>().activeClient;
    _client = client;
    if (client != null) {
      final provider = ChatProvider(
        client: client,
        sessionId: widget.sessionId,
      );
      provider.addListener(_onProviderUpdate);
      provider.start();
      _provider = provider;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _provider?.onAppResumed();
    }
  }

  void _onProviderUpdate() {
    final provider = _provider;
    if (provider == null) return;
    if (provider.items.length != _lastItemCount || provider.isRunning) {
      _lastItemCount = provider.items.length;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _scrollController.animateTo(
            _scrollController.position.maxScrollExtent,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
          );
        }
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _provider?.removeListener(_onProviderUpdate);
    _provider?.dispose();
    _inputController.dispose();
    _scrollController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _sendMessage({PromptMode mode = PromptMode.queue}) async {
    final provider = _provider;
    final text = _inputController.text.trim();
    if (provider == null || text.isEmpty || !provider.isConnected) return;

    _inputController.clear();
    _focusNode.requestFocus();
    try {
      await provider.sendMessage(text, mode: mode);
    } catch (_) {
      // 错误信息由 ChatProvider 记录并在横幅展示
    }
  }

  Future<void> _createAndOpenSession() async {
    final client = _client;
    if (client == null) return;
    try {
      final created = await client.createSession();
      if (!mounted) return;
      context.pushReplacement(
        '/chat/${widget.hostId}/${created.sessionId}',
        extra: {
          'hostName': widget.hostName,
          'title': '新对话',
        },
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('新建对话失败: $e')),
      );
    }
  }

  void _openModelPicker() {
    final chatProvider = _provider;
    if (chatProvider == null) return;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ModelPickerSheet(
        catalog: chatProvider.modelCatalog,
        currentSelection: chatProvider.selectedModel,
        onRefresh: () async {
          await chatProvider.loadMetadata();
          return chatProvider.modelCatalog;
        },
        onSelect: ({
          required String provider,
          required String model,
          String? reasoningEffort,
        }) =>
            chatProvider.selectModel(
          provider: provider,
          model: model,
          reasoningEffort: reasoningEffort,
        ),
      ),
    );
  }

  void _openPermissionPicker() {
    final provider = _provider;
    if (provider == null) return;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => PermissionPickerSheet(
        options: provider.permissionOptions,
        currentPreset: provider.permissionPreset,
        onSelect: provider.selectPermissionPreset,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = _provider;
    final client = _client;
    if (provider == null || client == null) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.hostName)),
        body: const Center(
          child: Text(
            '未检测到活动主机连接，请返回主机列表重新连接。',
            style: TextStyle(color: DshColors.textSecondary),
          ),
        ),
      );
    }

    return ChangeNotifierProvider<ChatProvider>.value(
      value: provider,
      child: Scaffold(
        backgroundColor: DshColors.bgBase,
        drawer: SessionDrawer(
          client: client,
          hostName: widget.hostName,
          currentSessionId: widget.sessionId,
          onSelectSession: (sessionId, title) {
            context.pushReplacement(
              '/chat/${widget.hostId}/$sessionId',
              extra: {
                'hostName': widget.hostName,
                'title': title,
              },
            );
          },
          onCreateSession: _createAndOpenSession,
          onSwitchHost: () => context.go('/hosts'),
        ),
        appBar: _buildAppBar(),
        body: Column(
          children: [
            const _ConnectionBanner(),
            const _TodoBarWrapper(),
            const _ApprovalStack(),
            const _QuestionStack(),
            Expanded(
              child: _MessageList(scrollController: _scrollController),
            ),
            _InputIsland(
              controller: _inputController,
              focusNode: _focusNode,
              onSendQueue: () => unawaited(_sendMessage(mode: PromptMode.queue)),
              onSendSteer: () => unawaited(_sendMessage(mode: PromptMode.steer)),
              onOpenModelPicker: _openModelPicker,
              onOpenPermissionPicker: _openPermissionPicker,
            ),
          ],
        ),
      ),
    );
  }

  AppBar _buildAppBar() {
    return AppBar(
      backgroundColor: DshColors.bgSurface,
      elevation: 0,
      title: Consumer<ChatProvider>(
        builder: (_, provider, _) {
          final sessionTitle = provider.title != '新对话'
              ? provider.title
              : (widget.initialTitle ?? widget.hostName);
          return Row(
            children: [
              _StatusDot(state: provider.connectionState),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      sessionTitle,
                      style: const TextStyle(
                        color: DshColors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      widget.hostName,
                      style: const TextStyle(
                        color: DshColors.textTertiary,
                        fontSize: 11,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
      actions: [
        Consumer<ChatProvider>(
          builder: (_, provider, _) => provider.isRunning
              ? const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6),
                  child: SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(DshColors.accent),
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
        IconButton(
          onPressed: _createAndOpenSession,
          icon: const Icon(
            Icons.add_comment_outlined,
            color: DshColors.textSecondary,
          ),
          tooltip: '新建对话',
        ),
      ],
    );
  }
}

class _ConnectionBanner extends StatelessWidget {
  const _ConnectionBanner();

  @override
  Widget build(BuildContext context) {
    return Consumer<ChatProvider>(
      builder: (_, provider, _) {
        final state = provider.connectionState;
        final error = provider.errorMessage;
        if (state == DshConnectionState.connected && error == null) {
          return const SizedBox.shrink();
        }

        final (label, color, showSpinner) = switch (state) {
          DshConnectionState.connecting => ('正在连接会话…', DshColors.toolRunning, true),
          DshConnectionState.reconnecting =>
            ('连接中断，正在重连同步…', DshColors.toolRunning, true),
          DshConnectionState.unauthorized =>
            ('登录凭据已失效，请重新登录', DshColors.toolError, false),
          DshConnectionState.closed => ('连接已关闭', DshColors.textSecondary, false),
          _ => error != null
              ? (error, DshColors.toolError, false)
              : ('', Colors.transparent, false),
        };

        if (label.isEmpty) return const SizedBox.shrink();

        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          color: color.withValues(alpha: 0.12),
          child: Row(
            children: [
              if (showSpinner)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.5,
                      valueColor: AlwaysStoppedAnimation<Color>(color),
                    ),
                  ),
                ),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(color: color, fontSize: 12),
                ),
              ),
              if (!showSpinner)
                TextButton(
                  onPressed: provider.restart,
                  style: TextButton.styleFrom(
                    foregroundColor: DshColors.accent,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 28),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('重连', style: TextStyle(fontSize: 12)),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _TodoBarWrapper extends StatelessWidget {
  const _TodoBarWrapper();

  @override
  Widget build(BuildContext context) {
    return Consumer<ChatProvider>(
      builder: (_, provider, _) => TodoProgressBar(todos: provider.todos),
    );
  }
}

class _ApprovalStack extends StatelessWidget {
  const _ApprovalStack();

  @override
  Widget build(BuildContext context) {
    return Consumer<ChatProvider>(
      builder: (_, provider, _) {
        if (provider.pendingApprovals.isEmpty) return const SizedBox.shrink();

        return Column(
          children: provider.pendingApprovals.map((request) {
            return ApprovalBanner(
              key: ValueKey(request.eventId),
              request: request,
              onApprove: () => provider.respondApproval(
                request,
                ApprovalDecision.allowOnce,
              ),
              onReject: () => provider.respondApproval(
                request,
                ApprovalDecision.reject,
              ),
            );
          }).toList(),
        );
      },
    );
  }
}

class _QuestionStack extends StatelessWidget {
  const _QuestionStack();

  @override
  Widget build(BuildContext context) {
    return Consumer<ChatProvider>(
      builder: (_, provider, _) {
        if (provider.pendingQuestions.isEmpty) return const SizedBox.shrink();

        return Column(
          children: provider.pendingQuestions.map((request) {
            return QuestionCard(
              key: ValueKey(request.eventId),
              request: request,
              onSubmit: (answers) => provider.answerQuestion(request, answers),
              onReject: () => provider.rejectQuestion(request),
            );
          }).toList(),
        );
      },
    );
  }
}

sealed class _RenderEntry {
  const _RenderEntry();
}

final class _SingleEntry extends _RenderEntry {
  final ChatItem item;
  const _SingleEntry(this.item);
}

final class _ToolGroupEntry extends _RenderEntry {
  final List<ToolChatItem> tools;
  const _ToolGroupEntry(this.tools);
}

List<_RenderEntry> _groupChatItems(List<ChatItem> items) {
  final entries = <_RenderEntry>[];
  var toolBuffer = <ToolChatItem>[];

  void flushTools() {
    if (toolBuffer.isNotEmpty) {
      entries.add(_ToolGroupEntry(toolBuffer));
      toolBuffer = <ToolChatItem>[];
    }
  }

  for (final item in items) {
    if (item is ToolChatItem) {
      toolBuffer.add(item);
    } else {
      flushTools();
      entries.add(_SingleEntry(item));
    }
  }
  flushTools();
  return entries;
}

class _MessageList extends StatelessWidget {
  final ScrollController scrollController;

  const _MessageList({required this.scrollController});

  @override
  Widget build(BuildContext context) {
    return Consumer<ChatProvider>(
      builder: (_, provider, _) {
        final items = provider.items;

        if (items.isEmpty &&
            provider.connectionState == DshConnectionState.connecting) {
          return const Center(child: DshLoadingIndicator());
        }

        if (items.isEmpty) {
          return const Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.chat_bubble_outline,
                  color: DshColors.textTertiary,
                  size: 48,
                ),
                SizedBox(height: 12),
                Text(
                  '发送消息开始控制桌面端 DSH',
                  style: TextStyle(color: DshColors.textTertiary, fontSize: 14),
                ),
              ],
            ),
          );
        }

        final entries = _groupChatItems(items);
        final hasHeader = provider.hasMoreHistory;
        final totalCount = entries.length + (hasHeader ? 1 : 0);

        return ListView.builder(
          controller: scrollController,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          itemCount: totalCount,
          itemBuilder: (_, index) {
            if (hasHeader && index == 0) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Center(
                  child: OutlinedButton.icon(
                    onPressed: provider.isLoadingHistory
                        ? null
                        : provider.loadOlderHistory,
                    icon: provider.isLoadingHistory
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.history_rounded, size: 16),
                    label: Text(
                      provider.isLoadingHistory ? '正在同步历史…' : '加载更早的桌面端历史消息',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ),
              );
            }

            final entry = entries[hasHeader ? index - 1 : index];
            return switch (entry) {
              _ToolGroupEntry(:final tools) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: ToolGroupCard(
                    key: ValueKey('group_${tools.first.key}'),
                    tools: tools,
                  ),
                ),
              _SingleEntry(:final item) => _ChatItemTile(item: item),
            };
          },
        );
      },
    );
  }
}

class _ChatItemTile extends StatelessWidget {
  final ChatItem item;

  const _ChatItemTile({required this.item});

  @override
  Widget build(BuildContext context) {
    return switch (item) {
      UserChatItem user => _UserBubble(item: user),
      AssistantChatItem assistant => _AssistantBubble(item: assistant),
      ToolChatItem tool => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: ToolGroupCard(key: ValueKey(tool.key), tools: [tool]),
        ),
      NoticeChatItem notice => _NoticeBanner(item: notice),
    };
  }
}

class _UserBubble extends StatelessWidget {
  final UserChatItem item;

  const _UserBubble({required this.item});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          const Padding(
            padding: EdgeInsets.only(bottom: 4),
            child: Text(
              '你',
              style: TextStyle(
                color: DshColors.accent,
                fontSize: 11,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Container(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.80,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: DshColors.accent.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: DshColors.accent.withValues(alpha: 0.3),
              ),
            ),
            child: SelectableText(
              item.text,
              style: const TextStyle(
                color: DshColors.textPrimary,
                fontSize: 14,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AssistantBubble extends StatelessWidget {
  final AssistantChatItem item;

  const _AssistantBubble({required this.item});

  @override
  Widget build(BuildContext context) {
    if (item.text.isEmpty && item.reasoning.isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                'DSH',
                style: TextStyle(
                  color: DshColors.textSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (item.model != null && item.model!.isNotEmpty) ...[
                const SizedBox(width: 6),
                Text(
                  item.model!,
                  style: const TextStyle(
                    color: DshColors.textTertiary,
                    fontSize: 10,
                    fontFamily: 'monospace',
                  ),
                ),
              ],
              if (item.streaming) ...[
                const SizedBox(width: 6),
                const Text(
                  '正在生成…',
                  style: TextStyle(color: DshColors.accent, fontSize: 10),
                ),
              ] else if (item.interrupted) ...[
                const SizedBox(width: 6),
                const Text(
                  '已中断',
                  style: TextStyle(color: DshColors.toolWarning, fontSize: 10),
                ),
              ],
              const Spacer(),
              if (item.text.isNotEmpty)
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () async {
                    await Clipboard.setData(ClipboardData(text: item.text));
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('已复制回复内容'),
                          duration: Duration(seconds: 1),
                        ),
                      );
                    }
                  },
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    child: Icon(
                      Icons.copy_rounded,
                      size: 14,
                      color: DshColors.textTertiary,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          if (item.reasoning.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: _ReasoningBox(reasoning: item.reasoning),
            ),
          if (item.text.isNotEmpty)
            Container(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.of(context).size.width * 0.92,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: DshColors.bgSurface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: DshColors.border),
              ),
              child: MarkdownBody(
                data: item.text,
                selectable: true,
                styleSheet: MarkdownStyleSheet.fromTheme(
                  Theme.of(context),
                ).copyWith(
                  p: const TextStyle(
                    color: DshColors.textPrimary,
                    fontSize: 14,
                    height: 1.55,
                  ),
                  h1: const TextStyle(
                    color: DshColors.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                  h2: const TextStyle(
                    color: DshColors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                  h3: const TextStyle(
                    color: DshColors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                  code: const TextStyle(
                    color: DshColors.accentSecondary,
                    backgroundColor: DshColors.bgElevated,
                    fontFamily: 'monospace',
                    fontSize: 12,
                  ),
                  codeblockPadding: const EdgeInsets.all(12),
                  codeblockDecoration: BoxDecoration(
                    color: DshColors.bgElevated,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: DshColors.border),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ReasoningBox extends StatefulWidget {
  final String reasoning;

  const _ReasoningBox({required this.reasoning});

  @override
  State<_ReasoningBox> createState() => _ReasoningBoxState();
}

class _ReasoningBoxState extends State<_ReasoningBox> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        border: Border(
          left: BorderSide(color: DshColors.border, width: 2),
        ),
      ),
      padding: const EdgeInsets.only(left: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.psychology_outlined,
                    size: 14,
                    color: DshColors.textTertiary,
                  ),
                  const SizedBox(width: 6),
                  const Text(
                    '思考过程',
                    style: TextStyle(
                      color: DshColors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    _expanded ? Icons.expand_less : Icons.expand_more,
                    size: 16,
                    color: DshColors.textTertiary,
                  ),
                ],
              ),
            ),
          ),
          if (_expanded)
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 4),
              child: SelectableText(
                widget.reasoning,
                style: const TextStyle(
                  color: DshColors.textTertiary,
                  fontSize: 12,
                  height: 1.45,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _NoticeBanner extends StatelessWidget {
  final NoticeChatItem item;

  const _NoticeBanner({required this.item});

  @override
  Widget build(BuildContext context) {
    final isError = item.kind == 'error' || item.kind == 'blocked';
    final color = isError ? DshColors.toolError : DshColors.toolWarning;
    final text = item.text.isNotEmpty
        ? item.text
        : (item.failure?.message ?? item.kind);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        text,
        style: TextStyle(color: color, fontSize: 12),
      ),
    );
  }
}

class _InputIsland extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onSendQueue;
  final VoidCallback onSendSteer;
  final VoidCallback onOpenModelPicker;
  final VoidCallback onOpenPermissionPicker;

  const _InputIsland({
    required this.controller,
    required this.focusNode,
    required this.onSendQueue,
    required this.onSendSteer,
    required this.onOpenModelPicker,
    required this.onOpenPermissionPicker,
  });

  String _permissionLabel(String? preset) {
    return switch (preset) {
      'read-only' => '只读',
      'workspace-write' => '工作区可写',
      'auto' => '智能自动',
      'danger-full-access' => '完全权限',
      null || '' => '权限',
      _ => preset,
    };
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        12,
        4,
        12,
        10 + MediaQuery.of(context).padding.bottom,
      ),
      child: Consumer<ChatProvider>(
        builder: (_, provider, _) {
          final canSend = provider.isConnected && !provider.isSending;
          final selectedModel = provider.selectedModel;
          final modelLabel = selectedModel == null
              ? '选择模型'
              : (selectedModel.reasoningEffort != null &&
                      selectedModel.reasoningEffort!.isNotEmpty
                  ? '${selectedModel.model} · ${selectedModel.reasoningEffort}'
                  : selectedModel.model);
          final permLabel = _permissionLabel(provider.permissionPreset);
          final inbox = provider.inbox;

          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (inbox.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: DshColors.bgElevated,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: DshColors.border),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.schedule_send_rounded,
                        size: 14,
                        color: DshColors.toolRunning,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '排队消息 (${inbox.length})：${inbox.first.text}',
                          style: const TextStyle(
                            color: DshColors.textSecondary,
                            fontSize: 11,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              Container(
                decoration: BoxDecoration(
                  color: DshColors.bgSurface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: DshColors.border),
                ),
                padding: const EdgeInsets.fromLTRB(12, 6, 10, 8),
                child: Column(
                  children: [
                    TextField(
                      controller: controller,
                      focusNode: focusNode,
                      enabled: canSend,
                      maxLines: 5,
                      minLines: 1,
                      style: const TextStyle(
                        color: DshColors.textPrimary,
                        fontSize: 14,
                      ),
                      decoration: InputDecoration(
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        hintText: provider.isRunning
                            ? '输入消息以排队或立即插话…'
                            : (canSend ? '向桌面端 DSH 发送指令…' : '等待连接…'),
                        hintStyle: const TextStyle(
                          color: DshColors.textTertiary,
                          fontSize: 14,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 8,
                        ),
                      ),
                      textInputAction: TextInputAction.newline,
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                _ToolbarChip(
                                  icon: Icons.auto_awesome_outlined,
                                  label: modelLabel,
                                  onTap: provider.isConnected
                                      ? onOpenModelPicker
                                      : null,
                                ),
                                const SizedBox(width: 8),
                                _ToolbarChip(
                                  icon: Icons.shield_outlined,
                                  label: permLabel,
                                  onTap: provider.isConnected
                                      ? onOpenPermissionPicker
                                      : null,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (provider.isRunning) ...[
                          _SteerButton(
                            canSend: canSend,
                            controller: controller,
                            onTap: onSendSteer,
                          ),
                          const SizedBox(width: 6),
                          IconButton.filled(
                            onPressed: provider.cancelRun,
                            style: IconButton.styleFrom(
                              backgroundColor:
                                  DshColors.toolError.withValues(alpha: 0.18),
                              foregroundColor: DshColors.toolError,
                              fixedSize: const Size(36, 36),
                              padding: EdgeInsets.zero,
                            ),
                            icon: const Icon(Icons.stop_rounded, size: 18),
                            tooltip: '停止执行',
                          ),
                          const SizedBox(width: 6),
                        ],
                        _SendButton(
                          canSend: canSend,
                          onSend: onSendQueue,
                          controller: controller,
                          isQueueMode: provider.isRunning,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ToolbarChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  const _ToolbarChip({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: DshColors.bgElevated,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: DshColors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: DshColors.accent),
            const SizedBox(width: 5),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 140),
              child: Text(
                label,
                style: const TextStyle(
                  color: DshColors.textPrimary,
                  fontSize: 12,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 2),
            const Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 14,
              color: DshColors.textTertiary,
            ),
          ],
        ),
      ),
    );
  }
}

class _SteerButton extends StatelessWidget {
  final bool canSend;
  final TextEditingController controller;
  final VoidCallback onTap;

  const _SteerButton({
    required this.canSend,
    required this.controller,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (_, value, _) {
        final active = canSend && value.text.trim().isNotEmpty;
        return Tooltip(
          message: '立即插话',
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: active ? onTap : null,
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: active
                    ? DshColors.toolRunning.withValues(alpha: 0.16)
                    : DshColors.bgElevated,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: active ? DshColors.toolRunning : DshColors.border,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.bolt_rounded,
                    size: 15,
                    color: active
                        ? DshColors.toolRunning
                        : DshColors.textTertiary,
                  ),
                  const SizedBox(width: 2),
                  Text(
                    '插话',
                    style: TextStyle(
                      color: active
                          ? DshColors.toolRunning
                          : DshColors.textTertiary,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SendButton extends StatelessWidget {
  final bool canSend;
  final VoidCallback onSend;
  final TextEditingController controller;
  final bool isQueueMode;

  const _SendButton({
    required this.canSend,
    required this.onSend,
    required this.controller,
    this.isQueueMode = false,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (_, value, _) {
        final hasText = value.text.trim().isNotEmpty;
        final active = canSend && hasText;

        return GestureDetector(
          onTap: active ? onSend : null,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: active ? DshColors.accent : DshColors.bgElevated,
              shape: BoxShape.circle,
              border: Border.all(
                color: active ? DshColors.accent : DshColors.border,
              ),
            ),
            child: Icon(
              isQueueMode
                  ? Icons.playlist_add_rounded
                  : Icons.arrow_upward_rounded,
              color: active ? Colors.white : DshColors.textTertiary,
              size: 18,
            ),
          ),
        );
      },
    );
  }
}

class _StatusDot extends StatelessWidget {
  final DshConnectionState? state;

  const _StatusDot({required this.state});

  @override
  Widget build(BuildContext context) {
    final color = switch (state) {
      DshConnectionState.connected => DshColors.toolSuccess,
      DshConnectionState.connecting ||
      DshConnectionState.reconnecting =>
        DshColors.toolRunning,
      DshConnectionState.unauthorized => DshColors.toolError,
      _ => DshColors.textTertiary,
    };

    return Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

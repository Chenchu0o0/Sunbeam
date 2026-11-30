import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:provider/provider.dart';
import '../../data/account_service.dart';
import '../../data/chat_provider.dart';
import '../../theme/dsh_colors.dart';
import '../../widgets/approval/approval_banner.dart';
import '../../widgets/common/loading_indicator.dart';
import '../../widgets/message/tool_card.dart';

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

class _ChatPageState extends State<ChatPage> {
  ChatProvider? _provider;
  final _inputController = TextEditingController();
  final _scrollController = ScrollController();
  final _focusNode = FocusNode();
  int _lastItemCount = 0;

  @override
  void initState() {
    super.initState();
    final client = context.read<AccountService>().activeClient;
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
    _provider?.removeListener(_onProviderUpdate);
    _provider?.dispose();
    _inputController.dispose();
    _scrollController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _sendMessage() async {
    final provider = _provider;
    final text = _inputController.text.trim();
    if (provider == null || text.isEmpty || !provider.isConnected) return;

    _inputController.clear();
    _focusNode.requestFocus();
    try {
      await provider.sendMessage(text);
    } catch (_) {
      // 错误信息已由 ChatProvider 记录并在横幅展示
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = _provider;
    if (provider == null) {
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
        appBar: _buildAppBar(),
        body: Column(
          children: [
            const _ConnectionBanner(),
            const _ApprovalStack(),
            Expanded(
              child: _MessageList(scrollController: _scrollController),
            ),
            _InputBar(
              controller: _inputController,
              focusNode: _focusNode,
              onSend: _sendMessage,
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
                  padding: EdgeInsets.all(14),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(DshColors.accent),
                    ),
                  ),
                )
              : const SizedBox.shrink(),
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
            ('连接中断，正在重连…', DshColors.toolRunning, true),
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

        return ListView.builder(
          controller: scrollController,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          itemCount: items.length,
          itemBuilder: (_, i) => _ChatItemTile(item: items[i]),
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
          child: DshToolCard(key: ValueKey(tool.key), toolCall: tool),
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
              maxWidth: MediaQuery.of(context).size.width * 0.78,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: DshColors.accent.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: DshColors.accent.withValues(alpha: 0.3)),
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
      padding: const EdgeInsets.only(bottom: 12),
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
              if (item.streaming) ...[
                const SizedBox(width: 6),
                const Text(
                  '正在回复…',
                  style: TextStyle(
                    color: DshColors.accent,
                    fontSize: 10,
                  ),
                ),
              ] else if (item.interrupted) ...[
                const SizedBox(width: 6),
                const Text(
                  '已中断',
                  style: TextStyle(
                    color: DshColors.toolWarning,
                    fontSize: 10,
                  ),
                ),
              ],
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
                maxWidth: MediaQuery.of(context).size.width * 0.88,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: DshColors.bgSurface,
                borderRadius: BorderRadius.circular(12),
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
                    height: 1.5,
                  ),
                  code: const TextStyle(
                    color: DshColors.accentSecondary,
                    backgroundColor: DshColors.bgElevated,
                    fontFamily: 'monospace',
                    fontSize: 12,
                  ),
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
      decoration: BoxDecoration(
        color: DshColors.bgElevated,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: DshColors.borderLight),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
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
                      fontSize: 11,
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
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
              child: SelectableText(
                widget.reasoning,
                style: const TextStyle(
                  color: DshColors.textTertiary,
                  fontSize: 12,
                  height: 1.4,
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

class _InputBar extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onSend;

  const _InputBar({
    required this.controller,
    required this.focusNode,
    required this.onSend,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(
        16,
        8,
        16,
        8 + MediaQuery.of(context).padding.bottom,
      ),
      decoration: const BoxDecoration(
        color: DshColors.bgSurface,
        border: Border(top: BorderSide(color: DshColors.border)),
      ),
      child: Consumer<ChatProvider>(
        builder: (_, provider, _) {
          final canSend = provider.isConnected && !provider.isSending;

          return Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: DshColors.bgElevated,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: DshColors.border),
                  ),
                  child: TextField(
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
                      hintText: provider.isRunning
                          ? '可继续排队发送消息…'
                          : (canSend ? '发送消息…' : '等待连接…'),
                      hintStyle: const TextStyle(
                        color: DshColors.textTertiary,
                        fontSize: 14,
                      ),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                    ),
                    textInputAction: TextInputAction.newline,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              if (provider.isRunning)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: IconButton.filled(
                    onPressed: provider.cancelRun,
                    style: IconButton.styleFrom(
                      backgroundColor: DshColors.toolError.withValues(alpha: 0.18),
                      foregroundColor: DshColors.toolError,
                      fixedSize: const Size(44, 44),
                    ),
                    icon: const Icon(Icons.stop_rounded),
                    tooltip: '停止执行',
                  ),
                ),
              _SendButton(
                canSend: canSend,
                onSend: onSend,
                controller: controller,
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SendButton extends StatelessWidget {
  final bool canSend;
  final VoidCallback onSend;
  final TextEditingController controller;

  const _SendButton({
    required this.canSend,
    required this.onSend,
    required this.controller,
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
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: active ? DshColors.accent : DshColors.bgElevated,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: active ? DshColors.accent : DshColors.border,
              ),
            ),
            child: Icon(
              Icons.arrow_upward_rounded,
              color: active ? Colors.white : DshColors.textTertiary,
              size: 20,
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

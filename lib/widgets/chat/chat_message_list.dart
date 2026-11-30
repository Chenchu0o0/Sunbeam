import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../data/chat_provider.dart';
import '../../theme/dsh_colors.dart';
import '../../utils/haptics.dart';
import '../common/dsh_brand_logo.dart';
import '../common/loading_indicator.dart';
import '../message/tool_group_card.dart';
import 'chat_markdown_body.dart';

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

class ChatMessageList extends StatelessWidget {
  final ScrollController scrollController;
  final Widget emptyPlaceholder;
  final void Function(String text) onQuoteOrReuse;

  const ChatMessageList({
    super.key,
    required this.scrollController,
    required this.emptyPlaceholder,
    required this.onQuoteOrReuse,
  });

  @override
  Widget build(BuildContext context) {
    return Selector<
        ChatProvider,
        ({
          List<ChatItem> items,
          bool hasMoreHistory,
          bool isLoadingHistory,
          DshConnectionState? connectionState,
          String? errorMessage,
        })>(
      selector: (_, p) => (
        items: p.items,
        hasMoreHistory: p.hasMoreHistory,
        isLoadingHistory: p.isLoadingHistory,
        connectionState: p.connectionState,
        errorMessage: p.errorMessage,
      ),
      builder: (context, slice, _) {
        final items = slice.items;
        final provider = context.read<ChatProvider>();

        if (items.isEmpty &&
            slice.connectionState == DshConnectionState.connecting) {
          return const Center(child: DshLoadingIndicator());
        }

        if (items.isEmpty) {
          return Center(
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: emptyPlaceholder,
            ),
          );
        }

        final entries = _groupChatItems(items);
        final hasHeader = slice.hasMoreHistory;
        final totalCount = entries.length + (hasHeader ? 1 : 0);

        return ListView.builder(
          controller: scrollController,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          addAutomaticKeepAlives: false,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          itemCount: totalCount,
          itemBuilder: (_, index) {
            if (hasHeader && index == 0) {
              return RepaintBoundary(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Center(
                    child: OutlinedButton.icon(
                      onPressed: slice.isLoadingHistory
                          ? null
                          : provider.loadOlderHistory,
                      icon: slice.isLoadingHistory
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.history_rounded, size: 16),
                      label: Text(
                        slice.isLoadingHistory
                            ? '正在同步历史…'
                            : '加载更早的桌面端历史消息',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                ),
              );
            }

            final entry = entries[hasHeader ? index - 1 : index];
            return RepaintBoundary(
              child: switch (entry) {
                _ToolGroupEntry(:final tools) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: ToolGroupCard(
                      key: ValueKey('group_${tools.first.key}'),
                      tools: tools,
                    ),
                  ),
                _SingleEntry(:final item) => _ChatItemTile(
                    item: item,
                    onQuoteOrReuse: onQuoteOrReuse,
                  ),
              },
            );
          },
        );
      },
    );
  }
}

class _ChatItemTile extends StatelessWidget {
  final ChatItem item;
  final void Function(String text) onQuoteOrReuse;

  const _ChatItemTile({
    required this.item,
    required this.onQuoteOrReuse,
  });

  @override
  Widget build(BuildContext context) {
    return switch (item) {
      UserChatItem user =>
        _UserBubble(item: user, onQuoteOrReuse: onQuoteOrReuse),
      AssistantChatItem assistant =>
        _AssistantBubble(item: assistant, onQuoteOrReuse: onQuoteOrReuse),
      ToolChatItem tool => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: ToolGroupCard(key: ValueKey(tool.key), tools: [tool]),
        ),
      NoticeChatItem notice => _NoticeBanner(item: notice),
    };
  }
}

Future<void> _showMessageActionSheet(
  BuildContext context, {
  required String text,
  required String copySuccessLabel,
  required String reuseLabel,
  required void Function(String text) onQuoteOrReuse,
}) async {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return;
  DshHaptics.medium();

  final action = await showCupertinoModalPopup<String>(
    context: context,
    builder: (ctx) => CupertinoActionSheet(
      actions: [
        CupertinoActionSheetAction(
          onPressed: () => Navigator.of(ctx).pop('copy'),
          child: const Text('复制全文'),
        ),
        CupertinoActionSheetAction(
          onPressed: () => Navigator.of(ctx).pop('reuse'),
          child: Text(reuseLabel),
        ),
      ],
      cancelButton: CupertinoActionSheetAction(
        onPressed: () => Navigator.of(ctx).pop(),
        child: const Text('取消'),
      ),
    ),
  );

  if (!context.mounted || action == null) return;
  if (action == 'copy') {
    await Clipboard.setData(ClipboardData(text: trimmed));
    DshHaptics.light();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(copySuccessLabel),
          duration: const Duration(seconds: 1),
        ),
      );
    }
  } else if (action == 'reuse') {
    DshHaptics.selection();
    onQuoteOrReuse(trimmed);
  }
}

class _UserBubble extends StatelessWidget {
  final UserChatItem item;
  final void Function(String text) onQuoteOrReuse;

  const _UserBubble({
    required this.item,
    required this.onQuoteOrReuse,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.dsh;

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Align(
        alignment: Alignment.centerRight,
        child: GestureDetector(
          onLongPress: () => _showMessageActionSheet(
            context,
            text: item.text,
            copySuccessLabel: '已复制消息文本',
            reuseLabel: '填入输入框重发/编辑',
            onQuoteOrReuse: onQuoteOrReuse,
          ),
          child: Container(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.80,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: p.accentSoft,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: p.accent.withValues(alpha: 0.24),
              ),
            ),
            child: SelectableText(
              item.text,
              style: TextStyle(
                color: p.textPrimary,
                fontSize: 14,
                height: 1.5,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AssistantBubble extends StatelessWidget {
  final AssistantChatItem item;
  final void Function(String text) onQuoteOrReuse;

  const _AssistantBubble({
    required this.item,
    required this.onQuoteOrReuse,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.dsh;

    if (item.text.isEmpty && item.reasoning.isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: GestureDetector(
        onLongPress: item.text.isEmpty
            ? null
            : () => _showMessageActionSheet(
                  context,
                  text: item.text,
                  copySuccessLabel: '已复制回复内容',
                  reuseLabel: '引用到输入框追问',
                  onQuoteOrReuse: (text) => onQuoteOrReuse('> $text\n\n'),
                ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                DshBrandMark(size: 16, color: p.textPrimary),
                const SizedBox(width: 6),
                Text(
                  'DeepSeek Harness',
                  style: TextStyle(
                    color: p.textSecondary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (item.model != null && item.model!.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      item.model!,
                      style: TextStyle(
                        color: p.textTertiary,
                        fontSize: 10.5,
                        fontFamily: 'monospace',
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
                if (item.streaming) ...[
                  const SizedBox(width: 6),
                  Text(
                    '正在生成…',
                    style: TextStyle(color: p.accent, fontSize: 10.5),
                  ),
                ] else if (item.interrupted) ...[
                  const SizedBox(width: 6),
                  const Text(
                    '已中断',
                    style: TextStyle(color: DshColors.toolWarning, fontSize: 10.5),
                  ),
                ],
                const Spacer(),
                if (item.text.isNotEmpty)
                  InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () async {
                      DshHaptics.light();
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
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Icon(
                        Icons.copy_rounded,
                        size: 14,
                        color: p.textTertiary,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            if (item.reasoning.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _ReasoningBox(
                  reasoning: item.reasoning,
                  isThinking: item.streaming && item.text.isEmpty,
                ),
              ),
            if (item.text.isNotEmpty) ChatMarkdownBody(data: item.text),
          ],
        ),
      ),
    );
  }
}

class _ReasoningBox extends StatefulWidget {
  final String reasoning;
  final bool isThinking;

  const _ReasoningBox({
    required this.reasoning,
    this.isThinking = false,
  });

  @override
  State<_ReasoningBox> createState() => _ReasoningBoxState();
}

class _ReasoningBoxState extends State<_ReasoningBox> {
  bool? _userPinnedExpanded;

  bool get _isExpanded => _userPinnedExpanded ?? widget.isThinking;

  @override
  Widget build(BuildContext context) {
    final p = context.dsh;
    final expanded = _isExpanded;

    return Container(
      decoration: BoxDecoration(
        color: widget.isThinking ? p.bgSidebar : Colors.transparent,
        borderRadius: widget.isThinking ? BorderRadius.circular(10) : null,
        border: Border(
          left: BorderSide(color: p.border, width: 2),
        ),
      ),
      padding: EdgeInsets.fromLTRB(
        10,
        widget.isThinking ? 6 : 0,
        widget.isThinking ? 10 : 0,
        widget.isThinking ? 6 : 0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () {
              DshHaptics.selection();
              setState(() => _userPinnedExpanded = !expanded);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.isThinking)
                    const Padding(
                      padding: EdgeInsets.only(right: 6),
                      child: SizedBox(
                        width: 11,
                        height: 11,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.6,
                          color: DshColors.deepOrange,
                        ),
                      ),
                    )
                  else ...[
                    Icon(
                      Icons.psychology_outlined,
                      size: 14,
                      color: p.textTertiary,
                    ),
                    const SizedBox(width: 6),
                  ],
                  Text(
                    widget.isThinking ? '正在深度思考…' : '思考过程',
                    style: TextStyle(
                      color: widget.isThinking
                          ? DshColors.deepOrange
                          : p.textSecondary,
                      fontSize: 12,
                      fontWeight:
                          widget.isThinking ? FontWeight.w500 : FontWeight.normal,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    expanded ? Icons.expand_less : Icons.expand_more,
                    size: 16,
                    color: p.textTertiary,
                  ),
                ],
              ),
            ),
          ),
          if (expanded)
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 4),
              child: SelectableText(
                widget.reasoning,
                style: TextStyle(
                  color: p.textSecondary,
                  fontSize: 12.5,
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
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Text(
        text,
        style: TextStyle(color: color, fontSize: 12),
      ),
    );
  }
}

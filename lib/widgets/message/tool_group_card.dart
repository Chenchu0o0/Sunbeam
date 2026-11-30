import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import '../../theme/dsh_colors.dart';
import 'tool_card.dart';

class ToolGroupCard extends StatefulWidget {
  final List<ToolChatItem> tools;

  const ToolGroupCard({super.key, required this.tools});

  @override
  State<ToolGroupCard> createState() => _ToolGroupCardState();
}

class _ToolGroupCardState extends State<ToolGroupCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final tools = widget.tools;
    if (tools.length == 1) {
      return DshToolCard(
        key: ValueKey(tools.first.key),
        toolCall: tools.first,
      );
    }

    final runningCount = tools
        .where((t) =>
            t.status == ToolStatus.running || t.status == ToolStatus.streaming)
        .length;
    final approvalCount =
        tools.where((t) => t.status == ToolStatus.awaitingApproval).length;
    final failedCount = tools
        .where((t) =>
            t.status == ToolStatus.failed || t.status == ToolStatus.denied)
        .length;
    final successCount =
        tools.where((t) => t.status == ToolStatus.succeeded).length;

    final Color accentColor;
    final String summary;
    if (approvalCount > 0) {
      accentColor = DshColors.toolWarning;
      summary = '等待审批（$approvalCount / ${tools.length} 个工具）';
    } else if (runningCount > 0) {
      accentColor = DshColors.toolRunning;
      final activeName = tools
          .firstWhere((t) =>
              t.status == ToolStatus.running ||
              t.status == ToolStatus.streaming)
          .name;
      summary = '正在执行 $activeName · 共 ${tools.length} 个步骤';
    } else if (failedCount > 0) {
      accentColor = DshColors.toolError;
      summary = '已完成 ${tools.length} 个步骤（$failedCount 个失败）';
    } else {
      accentColor = DshColors.toolSuccess;
      summary = '已完成 $successCount 个工具调用';
    }

    final namesPreview = tools.map((t) => t.name).toSet().take(3).join(' · ');

    return Container(
      decoration: BoxDecoration(
        color: DshColors.bgSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: DshColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(
                children: [
                  if (runningCount > 0)
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation<Color>(accentColor),
                      ),
                    )
                  else
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: accentColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          summary,
                          style: const TextStyle(
                            color: DshColors.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          namesPreview,
                          style: const TextStyle(
                            color: DshColors.textTertiary,
                            fontSize: 11,
                            fontFamily: 'monospace',
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    _expanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    color: DshColors.textTertiary,
                    size: 20,
                  ),
                ],
              ),
            ),
          ),
          if (_expanded) ...[
            const Divider(height: 1, thickness: 1, color: DshColors.border),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                children: [
                  for (var i = 0; i < tools.length; i++) ...[
                    DshToolCard(
                      key: ValueKey(tools[i].key),
                      toolCall: tools[i],
                    ),
                    if (i < tools.length - 1) const SizedBox(height: 8),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

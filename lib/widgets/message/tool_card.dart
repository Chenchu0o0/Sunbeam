import 'dart:convert';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import '../../theme/dsh_colors.dart';

class DshToolCard extends StatefulWidget {
  final ToolChatItem toolCall;

  const DshToolCard({super.key, required this.toolCall});

  @override
  State<DshToolCard> createState() => _DshToolCardState();
}

class _DshToolCardState extends State<DshToolCard> {
  bool _isExpanded = false;

  Map<String, dynamic>? _decodeArguments(String raw) {
    if (raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {
      // 参数流式传输途中可能尚未形成完整 JSON
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final tc = widget.toolCall;
    final (statusColor, statusLabel) = _getStatusInfo(tc.status);
    final decodedArgs = _decodeArguments(tc.arguments);
    final resultText = tc.resultText;
    final failureText = tc.failure?.reason ?? tc.failure?.code;

    return Container(
      decoration: BoxDecoration(
        color: DshColors.bgSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: DshColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: () => setState(() => _isExpanded = !_isExpanded),
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: statusColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tc.name,
                          style: const TextStyle(
                            color: DshColors.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          statusLabel,
                          style: TextStyle(
                            color: statusColor,
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  AnimatedRotation(
                    turns: _isExpanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: const Icon(
                      Icons.expand_more_rounded,
                      color: DshColors.textTertiary,
                      size: 20,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_isExpanded) ...[
            const Divider(
              height: 1,
              thickness: 1,
              color: DshColors.border,
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (tc.arguments.trim().isNotEmpty) ...[
                    const Text(
                      '输入参数',
                      style: TextStyle(
                        color: DshColors.textSecondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (decodedArgs != null)
                      _InputDisplay(input: decodedArgs)
                    else
                      _CodeBlock(text: tc.arguments),
                    const SizedBox(height: 14),
                  ],
                  if (resultText.isNotEmpty) ...[
                    const Text(
                      '输出',
                      style: TextStyle(
                        color: DshColors.textSecondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    _CodeBlock(text: resultText, maxLines: 10),
                    const SizedBox(height: 14),
                  ],
                  if (failureText != null && failureText.isNotEmpty) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: DshColors.toolError.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: DshColors.toolError.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Text(
                        failureText,
                        style: const TextStyle(
                          color: DshColors.toolError,
                          fontSize: 12,
                          fontFamily: 'monospace',
                        ),
                        maxLines: 5,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  Container(
                    width: double.infinity,
                    height: 4,
                    decoration: BoxDecoration(
                      color: DshColors.bgElevated,
                      borderRadius: BorderRadius.circular(2),
                    ),
                    child: _StatusBar(status: tc.status),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  (Color, String) _getStatusInfo(ToolStatus status) {
    return switch (status) {
      ToolStatus.streaming => (DshColors.toolRunning, '准备参数…'),
      ToolStatus.running => (DshColors.toolRunning, '执行中…'),
      ToolStatus.awaitingApproval => (DshColors.toolWarning, '等待审批'),
      ToolStatus.succeeded => (DshColors.toolSuccess, '成功'),
      ToolStatus.failed => (DshColors.toolError, '失败'),
      ToolStatus.denied => (DshColors.toolError, '已拒绝'),
      ToolStatus.cancelled => (DshColors.textTertiary, '已取消'),
    };
  }
}

class _InputDisplay extends StatelessWidget {
  final Map<String, dynamic> input;

  const _InputDisplay({required this.input});

  @override
  Widget build(BuildContext context) {
    final entries = input.entries.toList();

    if (entries.isEmpty) {
      return const Text(
        '无参数',
        style: TextStyle(color: DshColors.textTertiary, fontSize: 12),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: entries.map((e) {
        final value = _formatValue(e.value);
        return Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 90,
                child: Text(
                  '${e.key}:',
                  style: const TextStyle(
                    color: DshColors.textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    fontFamily: 'monospace',
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: SelectableText(
                  value,
                  style: const TextStyle(
                    color: DshColors.textPrimary,
                    fontSize: 11,
                    fontFamily: 'monospace',
                    height: 1.4,
                  ),
                  maxLines: 4,
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  String _formatValue(dynamic v) {
    if (v is String) return v;
    if (v is num) return v.toString();
    if (v is bool) return v ? 'true' : 'false';
    if (v is List) return '[${v.map(_formatValue).join(', ')}]';
    if (v is Map) {
      final items = v.entries
          .take(3)
          .map((e) => '${e.key}: ${_formatValue(e.value)}')
          .join(', ');
      return v.length > 3 ? '{$items, …}' : '{$items}';
    }
    return v.toString();
  }
}

class _CodeBlock extends StatelessWidget {
  final String text;
  final int maxLines;

  const _CodeBlock({required this.text, this.maxLines = 6});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: DshColors.bgElevated,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: DshColors.border),
      ),
      child: SelectableText(
        text,
        style: const TextStyle(
          color: DshColors.textPrimary,
          fontSize: 11,
          fontFamily: 'monospace',
          height: 1.5,
        ),
        maxLines: maxLines,
      ),
    );
  }
}

class _StatusBar extends StatefulWidget {
  final ToolStatus status;

  const _StatusBar({required this.status});

  @override
  State<_StatusBar> createState() => _StatusBarState();
}

class _StatusBarState extends State<_StatusBar>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  bool get _isActive =>
      widget.status == ToolStatus.running ||
      widget.status == ToolStatus.streaming;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(seconds: 1),
      vsync: this,
    );
    if (_isActive) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(_StatusBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_isActive) {
      if (!_controller.isAnimating) _controller.repeat();
    } else {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = switch (widget.status) {
      ToolStatus.streaming || ToolStatus.running => DshColors.toolRunning,
      ToolStatus.awaitingApproval => DshColors.toolWarning,
      ToolStatus.succeeded => DshColors.toolSuccess,
      ToolStatus.failed || ToolStatus.denied => DshColors.toolError,
      ToolStatus.cancelled => DshColors.textTertiary,
    };

    if (_isActive) {
      return ScaleTransition(
        scale: Tween<double>(begin: 0.0, end: 1.0).animate(
          CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
        ),
        alignment: Alignment.centerLeft,
        child: Container(
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }
}

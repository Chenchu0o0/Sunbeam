import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import '../../theme/dsh_colors.dart';
import '../../utils/haptics.dart';

class ApprovalBanner extends StatefulWidget {
  final ApprovalRequest request;
  final Future<void> Function() onApprove;
  final Future<void> Function() onReject;

  const ApprovalBanner({
    super.key,
    required this.request,
    required this.onApprove,
    required this.onReject,
  });

  @override
  State<ApprovalBanner> createState() => _ApprovalBannerState();
}

class _ApprovalBannerState extends State<ApprovalBanner> {
  bool _isExpanded = false;
  bool _isProcessing = false;

  Future<void> _handleApprove() async {
    if (_isProcessing) return;
    DshHaptics.medium();
    setState(() => _isProcessing = true);
    try {
      await widget.onApprove();
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  Future<void> _handleReject() async {
    if (_isProcessing) return;
    DshHaptics.medium();
    setState(() => _isProcessing = true);
    try {
      await widget.onReject();
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final description = widget.request.describe('zh');
    final details = widget.request.raw;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: DshColors.toolRunning.withValues(alpha: 0.08),
        border: Border.all(
          color: DshColors.toolRunning.withValues(alpha: 0.3),
          width: 1,
        ),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: DshColors.toolRunning.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: DshColors.toolRunning.withValues(alpha: 0.3),
                    ),
                  ),
                  child: const Icon(
                    Icons.priority_high_rounded,
                    color: DshColors.toolRunning,
                    size: 18,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '待审批',
                        style: TextStyle(
                          color: DshColors.toolRunning,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.request.toolName,
                        style: const TextStyle(
                          color: DshColors.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (description.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          description,
                          style: const TextStyle(
                            color: DshColors.textSecondary,
                            fontSize: 12,
                          ),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                if (details.isNotEmpty)
                  GestureDetector(
                    onTap: () => setState(() => _isExpanded = !_isExpanded),
                    child: Icon(
                      _isExpanded
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      color: DshColors.textTertiary,
                      size: 20,
                    ),
                  ),
              ],
            ),
          ),
          if (_isExpanded && details.isNotEmpty) ...[
            Container(
              height: 1,
              color: DshColors.toolRunning.withValues(alpha: 0.1),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: _InputDetails(input: details),
            ),
          ],
          Container(
            height: 1,
            color: DshColors.toolRunning.withValues(alpha: 0.1),
          ),
          Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                Expanded(
                  child: _ActionButton(
                    label: '拒绝',
                    icon: Icons.close_rounded,
                    color: DshColors.toolError,
                    onTap: _isProcessing ? null : _handleReject,
                    isProcessing: _isProcessing,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _ActionButton(
                    label: '允许一次',
                    icon: Icons.check_rounded,
                    color: DshColors.toolSuccess,
                    onTap: _isProcessing ? null : _handleApprove,
                    isProcessing: _isProcessing,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InputDetails extends StatelessWidget {
  final Map<String, Object?> input;

  const _InputDetails({required this.input});

  @override
  Widget build(BuildContext context) {
    final entries = input.entries.take(6).toList();
    final hasMore = input.length > 6;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ...entries.map((e) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 88,
                    child: Text(
                      '${e.key}:',
                      style: const TextStyle(
                        color: DshColors.textSecondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _formatValue(e.value),
                      style: const TextStyle(
                        color: DshColors.textTertiary,
                        fontSize: 11,
                        fontFamily: 'monospace',
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            )),
        if (hasMore)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '+ ${input.length - 6} 更多字段',
              style: const TextStyle(
                color: DshColors.textTertiary,
                fontSize: 11,
              ),
            ),
          ),
      ],
    );
  }

  String _formatValue(Object? v) {
    if (v == null) return 'null';
    if (v is String) return v.length > 60 ? '${v.substring(0, 60)}…' : v;
    if (v is num) return v.toString();
    if (v is bool) return v ? 'true' : 'false';
    if (v is List) return '[${v.length} items]';
    if (v is Map) return '{${v.length} keys}';
    return v.toString();
  }
}

class _ActionButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;
  final bool isProcessing;

  const _ActionButton({
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
    required this.isProcessing,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null && !isProcessing;

    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: AnimatedOpacity(
        opacity: enabled ? 1.0 : 0.6,
        duration: const Duration(milliseconds: 150),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: color.withValues(alpha: 0.3),
              width: 1,
            ),
          ),
          child: isProcessing
              ? Center(
                  child: SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.5,
                      valueColor: AlwaysStoppedAnimation<Color>(color),
                    ),
                  ),
                )
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, color: color, size: 14),
                    const SizedBox(width: 6),
                    Text(
                      label,
                      style: TextStyle(
                        color: color,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import '../../theme/dsh_colors.dart';
import '../../utils/haptics.dart';

class QuestionCard extends StatefulWidget {
  final UserQuestionRequest request;
  final Future<void> Function(List<QuestionAnswer> answers) onSubmit;
  final Future<void> Function() onReject;

  const QuestionCard({
    super.key,
    required this.request,
    required this.onSubmit,
    required this.onReject,
  });

  @override
  State<QuestionCard> createState() => _QuestionCardState();
}

class _QuestionCardState extends State<QuestionCard> {
  final Map<String, Set<String>> _selected = {};
  final Map<String, TextEditingController> _customControllers = {};
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    for (final q in widget.request.questions) {
      _selected[q.id] = <String>{};
      _customControllers[q.id] = TextEditingController();
    }
  }

  @override
  void dispose() {
    for (final c in _customControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _canSubmit {
    if (_isSubmitting) return false;
    for (final q in widget.request.questions) {
      final picked = _selected[q.id]?.isNotEmpty ?? false;
      final custom = _customControllers[q.id]?.text.trim().isNotEmpty ?? false;
      if (!picked && !custom) return false;
    }
    return true;
  }

  Future<void> _submit() async {
    if (!_canSubmit) return;
    DshHaptics.medium();
    setState(() => _isSubmitting = true);
    try {
      final answers = widget.request.questions.map((q) {
        final selected = _selected[q.id]?.toList() ?? const <String>[];
        final custom = _customControllers[q.id]?.text.trim() ?? '';
        return QuestionAnswer(
          q.id,
          selected: selected,
          custom: custom.isNotEmpty ? custom : null,
        );
      }).toList(growable: false);
      await widget.onSubmit(answers);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _reject() async {
    if (_isSubmitting) return;
    setState(() => _isSubmitting = true);
    try {
      await widget.onReject();
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: DshColors.accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: DshColors.accent.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Row(
            children: [
              Icon(
                Icons.help_outline_rounded,
                color: DshColors.accent,
                size: 18,
              ),
              SizedBox(width: 8),
              Text(
                '桌面端等待你的选择',
                style: TextStyle(
                  color: DshColors.accent,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 280),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final q in widget.request.questions) _buildQuestion(q),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _isSubmitting ? null : _reject,
                  child: const Text('跳过 / 取消'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: _canSubmit ? _submit : null,
                  child: _isSubmitting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('提交确认'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildQuestion(UserQuestion q) {
    final selected = _selected[q.id]!;
    final controller = _customControllers[q.id]!;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (q.header != null && q.header!.isNotEmpty) ...[
            Text(
              q.header!,
              style: const TextStyle(
                color: DshColors.textSecondary,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 3),
          ],
          Text(
            q.question,
            style: const TextStyle(
              color: DshColors.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (q.detail != null && q.detail!.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: DshColors.bgElevated,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: DshColors.border),
              ),
              child: MarkdownBody(
                data: q.detail!,
                styleSheet: MarkdownStyleSheet.fromTheme(
                  Theme.of(context),
                ).copyWith(
                  p: const TextStyle(
                    color: DshColors.textSecondary,
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ),
            ),
          ],
          if (q.options.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final opt in q.options)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: _isSubmitting
                      ? null
                      : () {
                          setState(() {
                            if (q.multiSelect) {
                              if (selected.contains(opt.label)) {
                                selected.remove(opt.label);
                              } else {
                                selected.add(opt.label);
                              }
                            } else {
                              selected
                                ..clear()
                                ..add(opt.label);
                            }
                          });
                        },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: selected.contains(opt.label)
                          ? DshColors.accent.withValues(alpha: 0.16)
                          : DshColors.bgSurface,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: selected.contains(opt.label)
                            ? DshColors.accent
                            : DshColors.border,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          q.multiSelect
                              ? (selected.contains(opt.label)
                                  ? Icons.check_box_rounded
                                  : Icons.check_box_outline_blank_rounded)
                              : (selected.contains(opt.label)
                                  ? Icons.radio_button_checked_rounded
                                  : Icons.radio_button_off_rounded),
                          size: 16,
                          color: selected.contains(opt.label)
                              ? DshColors.accent
                              : DshColors.textTertiary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                opt.label,
                                style: const TextStyle(
                                  color: DshColors.textPrimary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              if (opt.description != null &&
                                  opt.description!.isNotEmpty)
                                Text(
                                  opt.description!,
                                  style: const TextStyle(
                                    color: DshColors.textSecondary,
                                    fontSize: 11,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
          const SizedBox(height: 6),
          TextField(
            controller: controller,
            enabled: !_isSubmitting,
            onChanged: (_) => setState(() {}),
            style: const TextStyle(color: DshColors.textPrimary, fontSize: 13),
            decoration: InputDecoration(
              hintText: q.options.isEmpty ? '请输入你的回答…' : '补充说明（可选）…',
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

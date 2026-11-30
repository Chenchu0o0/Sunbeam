import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import '../../theme/dsh_colors.dart';

class TodoProgressBar extends StatefulWidget {
  final List<TodoItem> todos;

  const TodoProgressBar({super.key, required this.todos});

  @override
  State<TodoProgressBar> createState() => _TodoProgressBarState();
}

class _TodoProgressBarState extends State<TodoProgressBar> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    if (widget.todos.isEmpty) return const SizedBox.shrink();

    final p = context.dsh;
    final total = widget.todos.length;
    final completed =
        widget.todos.where((t) => t.status == 'completed').length;
    final active = widget.todos.where((t) => t.status == 'in_progress');
    final headline = active.isNotEmpty
        ? active.first.content
        : (completed == total ? '全部任务已完成' : widget.todos.first.content);

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      decoration: BoxDecoration(
        color: p.bgSurface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.border),
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              child: Row(
                children: [
                  Icon(
                    Icons.checklist_rounded,
                    size: 16,
                    color: p.accent,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      headline,
                      style: TextStyle(
                        color: p.textPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '$completed/$total',
                    style: TextStyle(
                      color: p.textSecondary,
                      fontSize: 11,
                      fontFamily: 'monospace',
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    _expanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 18,
                    color: p.textTertiary,
                  ),
                ],
              ),
            ),
          ),
          if (_expanded) ...[
            Divider(height: 1, thickness: 1, color: p.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              child: Column(
                children: widget.todos.map((t) {
                  final (icon, color) = switch (t.status) {
                    'completed' => (
                        Icons.check_circle_rounded,
                        DshColors.toolSuccess
                      ),
                    'in_progress' => (
                        Icons.timelapse_rounded,
                        DshColors.toolRunning
                      ),
                    _ => (
                        Icons.radio_button_unchecked_rounded,
                        p.textTertiary
                      ),
                  };

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(icon, size: 15, color: color),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            t.content,
                            style: TextStyle(
                              color: t.status == 'completed'
                                  ? p.textTertiary
                                  : p.textPrimary,
                              fontSize: 12,
                              decoration: t.status == 'completed'
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

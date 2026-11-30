import 'package:flutter/material.dart';
import '../../theme/dsh_colors.dart';

class PermissionPickerSheet extends StatefulWidget {
  final List<({String value, String name, String? description})> options;
  final String? currentPreset;
  final Future<void> Function(String preset) onSelect;

  const PermissionPickerSheet({
    super.key,
    required this.options,
    required this.currentPreset,
    required this.onSelect,
  });

  @override
  State<PermissionPickerSheet> createState() => _PermissionPickerSheetState();
}

class _PermissionPickerSheetState extends State<PermissionPickerSheet> {
  static const List<({String value, String name, String? description})>
      _fallbackOptions = [
    (value: 'read-only', name: '只读模式', description: '仅读取工作区与信息，禁止写入或执行命令'),
    (
      value: 'workspace-write',
      name: '工作区可写',
      description: '允许修改当前工作区文件，危险操作仍需审批'
    ),
    (value: 'auto', name: '智能自动', description: '常规开发操作自动放行，高风险操作询问确认'),
    (
      value: 'danger-full-access',
      name: '完全权限',
      description: '允许直接修改系统与执行全部命令，请谨慎开启'
    ),
  ];

  bool _isSubmitting = false;
  String? _error;

  Color _presetColor(String value) {
    return switch (value) {
      'read-only' => DshColors.accent,
      'workspace-write' => DshColors.toolSuccess,
      'auto' => DshColors.toolRunning,
      'danger-full-access' => DshColors.toolError,
      _ => DshColors.textSecondary,
    };
  }

  IconData _presetIcon(String value) {
    return switch (value) {
      'read-only' => Icons.visibility_outlined,
      'workspace-write' => Icons.edit_note_rounded,
      'auto' => Icons.auto_fix_high_rounded,
      'danger-full-access' => Icons.shield_outlined,
      _ => Icons.security_rounded,
    };
  }

  String _localizedLabel(String value, String fallbackName) {
    return switch (value) {
      'read-only' => '只读模式 (read-only)',
      'workspace-write' => '工作区可写 (workspace-write)',
      'auto' => '智能自动 (auto)',
      'danger-full-access' => '完全权限 (danger-full-access)',
      _ => fallbackName.isNotEmpty ? fallbackName : value,
    };
  }

  Future<void> _handleTap(String preset) async {
    if (_isSubmitting) return;
    setState(() {
      _isSubmitting = true;
      _error = null;
    });
    try {
      await widget.onSelect(preset);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '切换权限失败: $e');
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = widget.options.isNotEmpty ? widget.options : _fallbackOptions;

    return SafeArea(
      child: Container(
        decoration: const BoxDecoration(
          color: DshColors.bgSurface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
          border: Border(top: BorderSide(color: DshColors.border)),
        ),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: DshColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              '切换桌面端执行权限',
              style: TextStyle(
                color: DshColors.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              '控制桌面端 DSH 在当前会话中的文件写入与命令执行范围',
              style: TextStyle(color: DshColors.textSecondary, fontSize: 12),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: const TextStyle(color: DshColors.toolError, fontSize: 12),
              ),
            ],
            const SizedBox(height: 14),
            for (final opt in list)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: _isSubmitting ? null : () => _handleTap(opt.value),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: widget.currentPreset == opt.value
                          ? _presetColor(opt.value).withValues(alpha: 0.12)
                          : DshColors.bgElevated,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: widget.currentPreset == opt.value
                            ? _presetColor(opt.value).withValues(alpha: 0.6)
                            : DshColors.border,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          _presetIcon(opt.value),
                          color: _presetColor(opt.value),
                          size: 20,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _localizedLabel(opt.value, opt.name),
                                style: const TextStyle(
                                  color: DshColors.textPrimary,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (opt.description != null &&
                                  opt.description!.isNotEmpty) ...[
                                const SizedBox(height: 3),
                                Text(
                                  opt.description!,
                                  style: const TextStyle(
                                    color: DshColors.textSecondary,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (widget.currentPreset == opt.value)
                          Icon(
                            Icons.check_circle_rounded,
                            color: _presetColor(opt.value),
                            size: 18,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

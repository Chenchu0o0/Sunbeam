import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import '../../theme/dsh_colors.dart';
import '../../utils/haptics.dart';

typedef ModelSelectCallback = Future<void> Function({
  required String provider,
  required String model,
  String? reasoningEffort,
});

class ModelPickerSheet extends StatefulWidget {
  final ModelCatalog? catalog;
  final ModelSelection? currentSelection;
  final Future<ModelCatalog?> Function() onRefresh;
  final ModelSelectCallback onSelect;

  const ModelPickerSheet({
    super.key,
    required this.catalog,
    required this.currentSelection,
    required this.onRefresh,
    required this.onSelect,
  });

  @override
  State<ModelPickerSheet> createState() => _ModelPickerSheetState();
}

class _ModelPickerSheetState extends State<ModelPickerSheet> {
  ModelCatalog? _catalog;
  ModelInfo? _pendingModel;
  String? _selectedEffort;
  bool _isRefreshing = false;
  bool _isSubmitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _catalog = widget.catalog;
    _initSelectedModel();
    if (_catalog == null || _catalog!.models.isEmpty) {
      _refreshCatalog();
    }
  }

  void _initSelectedModel() {
    final current = widget.currentSelection;
    final catalog = _catalog;
    if (current == null || catalog == null) return;
    for (final m in catalog.models) {
      if (m.provider == current.provider && m.id == current.model) {
        _pendingModel = m;
        _selectedEffort = current.reasoningEffort ?? m.defaultEffort;
        return;
      }
    }
  }

  Future<void> _refreshCatalog() async {
    if (_isRefreshing) return;
    setState(() {
      _isRefreshing = true;
      _error = null;
    });
    try {
      final latest = await widget.onRefresh();
      if (!mounted) return;
      setState(() {
        _catalog = latest;
        _initSelectedModel();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '加载模型列表失败: $e');
    } finally {
      if (mounted) setState(() => _isRefreshing = false);
    }
  }

  Future<void> _applySelection(ModelInfo model, String? effort) async {
    if (_isSubmitting) return;
    DshHaptics.selection();
    setState(() {
      _isSubmitting = true;
      _error = null;
    });
    try {
      await widget.onSelect(
        provider: model.provider,
        model: model.id,
        reasoningEffort: effort,
      );
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '切换模型失败: $e');
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final catalog = _catalog;
    final groups = catalog?.groups ?? const <ProviderGroup>[];
    final failures = catalog?.failures ?? const [];

    return SafeArea(
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.78,
        ),
        decoration: const BoxDecoration(
          color: DshColors.bgSurface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
          border: Border(top: BorderSide(color: DshColors.border)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: DshColors.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 10, 8),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      '选择模型与思考深度',
                      style: TextStyle(
                        color: DshColors.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: _isRefreshing ? null : _refreshCatalog,
                    icon: _isRefreshing
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(
                            Icons.refresh_rounded,
                            color: DshColors.textSecondary,
                          ),
                    tooltip: '刷新模型目录',
                  ),
                ],
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: DshColors.toolError.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: DshColors.toolError.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Text(
                    _error!,
                    style: const TextStyle(
                      color: DshColors.toolError,
                      fontSize: 12,
                    ),
                  ),
                ),
              ),
            Flexible(
              child: groups.isEmpty
                  ? _buildEmptyState(failures)
                  : ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                      children: [
                        for (final group in groups) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 10, 4, 6),
                            child: Text(
                              group.name,
                              style: const TextStyle(
                                color: DshColors.textSecondary,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          for (final model in group.models)
                            _buildModelTile(model),
                        ],
                      ],
                    ),
            ),
            if (_pendingModel != null && _pendingModel!.efforts.isNotEmpty)
              _buildEffortPanel(_pendingModel!),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(
    List<({String provider, String name, String message})> failures,
  ) {
    return Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.auto_awesome_outlined,
            size: 42,
            color: DshColors.textTertiary,
          ),
          const SizedBox(height: 12),
          Text(
            _isRefreshing ? '正在从桌面端获取可用模型…' : '暂无可用模型',
            style: const TextStyle(
              color: DshColors.textSecondary,
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            '请确认 Windows 桌面端 DSH 已配置模型 API Key 或服务商凭据，然后点击刷新。',
            textAlign: TextAlign.center,
            style: TextStyle(color: DshColors.textTertiary, fontSize: 12),
          ),
          if (failures.isNotEmpty) ...[
            const SizedBox(height: 12),
            for (final f in failures)
              Text(
                '${f.name}: ${f.message}',
                style: const TextStyle(
                  color: DshColors.toolWarning,
                  fontSize: 11,
                ),
                textAlign: TextAlign.center,
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildModelTile(ModelInfo model) {
    final current = widget.currentSelection;
    final isCurrent = current != null &&
        current.provider == model.provider &&
        current.model == model.id;
    final isFocused = _pendingModel != null &&
        _pendingModel!.provider == model.provider &&
        _pendingModel!.id == model.id;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: _isSubmitting
            ? null
            : () {
                DshHaptics.selection();
                if (model.efforts.isEmpty) {
                  _applySelection(model, null);
                } else {
                  setState(() {
                    _pendingModel = model;
                    _selectedEffort = isCurrent
                        ? (current.reasoningEffort ?? model.defaultEffort)
                        : (model.defaultEffort ?? model.efforts.first.id);
                  });
                }
              },
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isFocused || isCurrent
                ? DshColors.accent.withValues(alpha: 0.12)
                : DshColors.bgElevated,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isFocused || isCurrent
                  ? DshColors.accent.withValues(alpha: 0.6)
                  : DshColors.border,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            model.name,
                            style: const TextStyle(
                              color: DshColors.textPrimary,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (isCurrent) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: DshColors.accent.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text(
                              '当前',
                              style: TextStyle(
                                color: DshColors.accent,
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (model.description != null &&
                        model.description!.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        model.description!,
                        style: const TextStyle(
                          color: DshColors.textSecondary,
                          fontSize: 12,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
              if (model.efforts.isNotEmpty)
                const Icon(
                  Icons.tune_rounded,
                  size: 18,
                  color: DshColors.textTertiary,
                )
              else if (isCurrent)
                const Icon(
                  Icons.check_circle_rounded,
                  size: 18,
                  color: DshColors.accent,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEffortPanel(ModelInfo model) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      decoration: const BoxDecoration(
        color: DshColors.bgElevated,
        border: Border(top: BorderSide(color: DshColors.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '思考深度（${model.name}）',
            style: const TextStyle(
              color: DshColors.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: model.efforts.map((effort) {
              final selected = _selectedEffort == effort.id;
              return ChoiceChip(
                label: Text(effort.name),
                selected: selected,
                onSelected: _isSubmitting
                    ? null
                    : (_) => setState(() => _selectedEffort = effort.id),
                selectedColor: DshColors.accent.withValues(alpha: 0.25),
                backgroundColor: DshColors.bgSurface,
                labelStyle: TextStyle(
                  color: selected ? DshColors.accent : DshColors.textPrimary,
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                ),
                side: BorderSide(
                  color: selected ? DshColors.accent : DshColors.border,
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _isSubmitting
                ? null
                : () => _applySelection(model, _selectedEffort),
            child: _isSubmitting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Text('应用模型设置'),
          ),
        ],
      ),
    );
  }
}

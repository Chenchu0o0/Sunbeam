import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../data/account_service.dart';
import '../../theme/dsh_colors.dart';
import '../../utils/haptics.dart';

class ModelsSettingsTab extends StatefulWidget {
  const ModelsSettingsTab({super.key});

  @override
  State<ModelsSettingsTab> createState() => _ModelsSettingsTabState();
}

class _ModelsSettingsTabState extends State<ModelsSettingsTab> {
  bool _isLoading = false;
  String? _error;
  ProviderSettings? _providerSettings;
  Map<String, CredentialStatus> _credentials = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final client = context.read<AccountService>().activeClient;
    if (client == null) return;

    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final settings = await client.providerSettings();
      final refs = <String>{
        'DEEPSEEK_API_KEY',
        if (settings != null)
          for (final p in settings.profiles)
            if ((p.apiKeyEnv ?? '').isNotEmpty) p.apiKeyEnv!,
      }.toList(growable: false);
      final creds = await client.describeCredentials(refs);

      if (!mounted) return;
      setState(() {
        _providerSettings = settings;
        _credentials = creds;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '加载模型配置失败: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _editOfficialDeepSeekKey() async {
    final client = context.read<AccountService>().activeClient;
    if (client == null) return;

    final status = _credentials['DEEPSEEK_API_KEY'];
    if (status != null && !status.writable) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('当前 DEEPSEEK_API_KEY 由桌面端启动环境变量提供，无法远程覆盖。'),
        ),
      );
      return;
    }

    DshHaptics.selection();
    final controller = TextEditingController();
    var obscure = true;
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('配置官方 DeepSeek API'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                r'密钥将加密发送并保存至 Windows 桌面端 $DSH_HOME/.credentials.yaml。',
                style: TextStyle(color: DshColors.textSecondary, fontSize: 12),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                obscureText: obscure,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: 'DEEPSEEK_API_KEY',
                  hintText: 'sk-...',
                  suffixIcon: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: '从剪贴板粘贴',
                        icon: const Icon(Icons.content_paste_rounded, size: 18),
                        onPressed: () async {
                          final data =
                              await Clipboard.getData(Clipboard.kTextPlain);
                          final text = data?.text?.trim();
                          if (text != null && text.isNotEmpty) {
                            DshHaptics.light();
                            controller.text = text;
                          }
                        },
                      ),
                      IconButton(
                        tooltip: obscure ? '显示密钥' : '隐藏密钥',
                        icon: Icon(
                          obscure
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          size: 18,
                        ),
                        onPressed: () =>
                            setDialogState(() => obscure = !obscure),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          actions: [
            if (status?.configured == true)
              TextButton(
                onPressed: () => Navigator.of(ctx).pop('clear'),
                style:
                    TextButton.styleFrom(foregroundColor: DshColors.toolError),
                child: const Text('清除密钥'),
              ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop('save'),
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    final key = controller.text.trim();
    controller.dispose();

    if (action == null) return;
    try {
      if (action == 'clear') {
        await client.clearProviderKey(ref: 'DEEPSEEK_API_KEY');
      } else if (action == 'save' && key.isNotEmpty) {
        await client.setProviderKey(key, ref: 'DEEPSEEK_API_KEY');
      }
      DshHaptics.medium();
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('操作失败: $e')),
      );
    }
  }

  Future<void> _openProviderEditor({ProviderProfile? existing}) async {
    final client = context.read<AccountService>().activeClient;
    if (client == null) return;

    DshHaptics.selection();
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _CustomProviderSheet(
        client: client,
        existing: existing,
        revision: _providerSettings?.revision,
      ),
    );
    if (saved == true && mounted) {
      await _load();
    }
  }

  Future<bool> _confirmAndDeleteProvider(ProviderProfile profile) async {
    final client = context.read<AccountService>().activeClient;
    if (client == null) return false;

    DshHaptics.medium();
    final confirm = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('删除模型提供商'),
        content: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('确定要从桌面端移除「${profile.label}」吗？'),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return false;

    try {
      await client.removeProvider(
        profile.route,
        expectedRevision: _providerSettings?.revision,
      );
      if (!mounted) return false;
      DshHaptics.light();
      await _load();
      return true;
    } catch (e) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('删除失败: $e')),
      );
      return false;
    }
  }

  String _protocolShortLabel(ProviderApi? api) {
    return switch (api) {
      ProviderApi.openaiCompletions => 'Chat',
      ProviderApi.openaiResponses => 'Responses',
      ProviderApi.anthropicMessages => 'Anthropic',
      null => '兼容',
    };
  }

  String _extractHostLabel(String? baseUrl) {
    if (baseUrl == null || baseUrl.trim().isEmpty) return '';
    final uri = Uri.tryParse(baseUrl.trim());
    if (uri == null || uri.host.isEmpty) return baseUrl.trim();
    return uri.host;
  }

  @override
  Widget build(BuildContext context) {
    final account = context.watch<AccountService>();
    final client = account.activeClient;

    if (client == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            '请先在「远程主机」中连接 Windows 桌面端，然后管理官方及第三方模型提供商。',
            textAlign: TextAlign.center,
            style: TextStyle(color: DshColors.textSecondary, fontSize: 13),
          ),
        ),
      );
    }

    if (_isLoading && _providerSettings == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final deepseekConfigured = _credentials['DEEPSEEK_API_KEY']?.configured == true;
    final profiles = _providerSettings?.profiles ?? const <ProviderProfile>[];

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            '模型与 API 供应商',
            style: TextStyle(
              color: DshColors.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            '管理官方账号与第三方兼容接口（左滑自定义卡片可快速删除）。',
            style: TextStyle(color: DshColors.textSecondary, fontSize: 12.5),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: DshColors.toolError.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                _error!,
                style: const TextStyle(color: DshColors.toolError, fontSize: 12),
              ),
            ),
          ],
          const SizedBox(height: 16),
          _ProviderCard(
            title: 'DeepSeek 账号',
            subtitle: account.isLoggedIn ? '已通过当前远程账号关联' : '未登录远程账号',
            statusActive: account.isLoggedIn,
            statusLabel: account.isLoggedIn ? '已登录' : '未登录',
          ),
          const SizedBox(height: 10),
          _ProviderCard(
            title: 'DeepSeek 官方 API',
            subtitle: deepseekConfigured
                ? '密钥已安全保存在桌面端'
                : '配置 DEEPSEEK_API_KEY 后使用官方直连',
            statusActive: deepseekConfigured,
            statusLabel: deepseekConfigured ? '已配置' : '未配置',
            onTap: _editOfficialDeepSeekKey,
            trailing: OutlinedButton(
              onPressed: _editOfficialDeepSeekKey,
              style: OutlinedButton.styleFrom(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                minimumSize: const Size(0, 32),
              ),
              child: const Text('配置', style: TextStyle(fontSize: 12)),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: Text(
                  '第三方模型供应商 (${profiles.length})',
                  style: const TextStyle(
                    color: DshColors.textSecondary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                onPressed: () {
                  DshHaptics.light();
                  _load();
                },
                icon: const Icon(
                  Icons.refresh_rounded,
                  size: 18,
                  color: DshColors.textSecondary,
                ),
                tooltip: '刷新列表',
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (final p in profiles) ...[
            Builder(
              builder: (context) {
                final canRemove = _providerSettings?.removable(p.route) ?? true;
                final host = _extractHostLabel(p.baseUrl);
                final subtitleParts = <String>[
                  if (host.isNotEmpty) host,
                  '${p.models.length} 个模型',
                ];
                final card = _ProviderCard(
                  title: p.label,
                  subtitle: subtitleParts.join(' · '),
                  badgeText: _protocolShortLabel(p.protocol),
                  statusActive: p.apiKeyEnv == null ||
                      _credentials[p.apiKeyEnv]?.configured == true,
                  onTap: () => _openProviderEditor(existing: p),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      OutlinedButton(
                        onPressed: () => _openProviderEditor(existing: p),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          minimumSize: const Size(0, 30),
                        ),
                        child: const Text('编辑', style: TextStyle(fontSize: 12)),
                      ),
                      if (canRemove) ...[
                        const SizedBox(width: 4),
                        IconButton(
                          tooltip: '删除供应商',
                          onPressed: () => _confirmAndDeleteProvider(p),
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            size: 18,
                            color: DshColors.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                );

                if (!canRemove) return card;
                return Dismissible(
                  key: ValueKey('provider_${p.route}'),
                  direction: DismissDirection.endToStart,
                  confirmDismiss: (_) => _confirmAndDeleteProvider(p),
                  background: Container(
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    decoration: BoxDecoration(
                      color: DshColors.toolError.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.delete_outline_rounded,
                          color: DshColors.toolError,
                          size: 20,
                        ),
                        SizedBox(width: 4),
                        Text(
                          '删除',
                          style: TextStyle(
                            color: DshColors.toolError,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  child: card,
                );
              },
            ),
            const SizedBox(height: 10),
          ],
          const SizedBox(height: 4),
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => _openProviderEditor(),
            child: Container(
              height: 48,
              decoration: BoxDecoration(
                color: DshColors.bgBase,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: DshColors.border),
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.add_rounded, size: 18, color: DshColors.accent),
                  SizedBox(width: 6),
                  Text(
                    '添加第三方模型提供商',
                    style: TextStyle(
                      color: DshColors.accent,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProviderCard extends StatelessWidget {
  final String title;
  final String? subtitle;
  final String? badgeText;
  final bool statusActive;
  final String? statusLabel;
  final VoidCallback? onTap;
  final Widget? trailing;

  const _ProviderCard({
    required this.title,
    this.subtitle,
    this.badgeText,
    required this.statusActive,
    this.statusLabel,
    this.onTap,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final dotColor =
        statusActive ? DshColors.toolSuccess : DshColors.textTertiary;

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: DshColors.bgBase,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: DshColors.border),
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
                          title,
                          style: const TextStyle(
                            color: DshColors.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (badgeText != null) ...[
                        const SizedBox(width: 7),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: DshColors.bgElevated,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(color: DshColors.border),
                          ),
                          child: Text(
                            badgeText!,
                            style: const TextStyle(
                              color: DshColors.textSecondary,
                              fontSize: 10,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(width: 7),
                      Container(
                        width: 7,
                        height: 7,
                        decoration:
                            BoxDecoration(color: dotColor, shape: BoxShape.circle),
                      ),
                      if (statusLabel != null) ...[
                        const SizedBox(width: 5),
                        Text(
                          statusLabel!,
                          style: TextStyle(color: dotColor, fontSize: 11.5),
                        ),
                      ],
                    ],
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      subtitle!,
                      style: const TextStyle(
                        color: DshColors.textSecondary,
                        fontSize: 11.5,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 8),
              trailing!,
            ],
          ],
        ),
      ),
    );
  }
}

class _ProviderPreset {
  final String label;
  final String defaultName;
  final ProviderApi protocol;
  final String baseUrl;

  const _ProviderPreset({
    required this.label,
    required this.defaultName,
    required this.protocol,
    required this.baseUrl,
  });
}

const _providerPresets = <_ProviderPreset>[
  _ProviderPreset(
    label: '自定义',
    defaultName: '',
    protocol: ProviderApi.openaiCompletions,
    baseUrl: '',
  ),
  _ProviderPreset(
    label: 'OpenAI',
    defaultName: 'OpenAI',
    protocol: ProviderApi.openaiResponses,
    baseUrl: 'https://api.openai.com/v1',
  ),
  _ProviderPreset(
    label: 'Anthropic',
    defaultName: 'Anthropic',
    protocol: ProviderApi.anthropicMessages,
    baseUrl: 'https://api.anthropic.com/v1',
  ),
  _ProviderPreset(
    label: 'OpenRouter',
    defaultName: 'OpenRouter',
    protocol: ProviderApi.openaiCompletions,
    baseUrl: 'https://openrouter.ai/api/v1',
  ),
  _ProviderPreset(
    label: 'SiliconFlow',
    defaultName: 'SiliconFlow',
    protocol: ProviderApi.openaiCompletions,
    baseUrl: 'https://api.siliconflow.cn/v1',
  ),
];

class _CustomProviderSheet extends StatefulWidget {
  final DshClient client;
  final ProviderProfile? existing;
  final int? revision;

  const _CustomProviderSheet({
    required this.client,
    this.existing,
    this.revision,
  });

  @override
  State<_CustomProviderSheet> createState() => _CustomProviderSheetState();
}

class _CustomProviderSheetState extends State<_CustomProviderSheet> {
  final _nameController = TextEditingController();
  final _routeController = TextEditingController();
  final _baseUrlController = TextEditingController();
  final _apiKeyController = TextEditingController();
  final _manualModelController = TextEditingController();
  final _modelFilterController = TextEditingController();

  ProviderApi _protocol = ProviderApi.openaiCompletions;
  String _selectedPreset = '自定义';
  bool _obscureApiKey = true;
  bool _isDiscovering = false;
  bool _isSaving = false;
  String? _error;

  List<String> _discoveredModels = const [];
  final Set<String> _selectedModels = <String>{};

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final p = widget.existing;
    if (p != null) {
      _nameController.text = p.displayName ?? p.route;
      _routeController.text = p.route;
      _baseUrlController.text = p.baseUrl ?? '';
      _protocol = p.protocol ?? ProviderApi.openaiCompletions;
      final existingIds =
          p.models.map((m) => m.id).where((id) => id.isNotEmpty).toList();
      _selectedModels.addAll(existingIds);
    }
    _modelFilterController.addListener(_onFilterChanged);
  }

  void _onFilterChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _modelFilterController.removeListener(_onFilterChanged);
    _nameController.dispose();
    _routeController.dispose();
    _baseUrlController.dispose();
    _apiKeyController.dispose();
    _manualModelController.dispose();
    _modelFilterController.dispose();
    super.dispose();
  }

  void _applyPreset(_ProviderPreset preset) {
    DshHaptics.selection();
    setState(() {
      _selectedPreset = preset.label;
      _protocol = preset.protocol;
      if (preset.baseUrl.isNotEmpty) {
        _baseUrlController.text = preset.baseUrl;
      }
      if (preset.defaultName.isNotEmpty &&
          (_nameController.text.trim().isEmpty ||
              _providerPresets
                  .any((item) => item.defaultName == _nameController.text.trim()))) {
        _nameController.text = preset.defaultName;
      }
      _error = null;
    });
  }

  String _autoRoute(String name) {
    final lower = name
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    if (lower.isEmpty || !RegExp(r'^[a-z]').hasMatch(lower)) {
      return 'custom-${DateTime.now().millisecondsSinceEpoch % 10000}';
    }
    return lower;
  }

  void _commitManualInputToSelection() {
    final raw = _manualModelController.text.trim();
    if (raw.isEmpty) return;
    final parsed = raw
        .split(RegExp(r'[,\n]+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty);
    setState(() {
      _selectedModels.addAll(parsed);
      _manualModelController.clear();
    });
    DshHaptics.light();
  }

  Future<void> _discoverModels() async {
    final baseUrl = _baseUrlController.text.trim();
    if (baseUrl.isEmpty) {
      setState(() => _error = '请先填写 Base URL');
      return;
    }

    DshHaptics.light();
    setState(() {
      _isDiscovering = true;
      _error = null;
    });

    try {
      final apiKey = _apiKeyController.text.trim();
      final list = await widget.client.discoverModels(
        provider: _isEditing && apiKey.isEmpty ? widget.existing!.route : null,
        baseUrl: baseUrl,
        api: _protocol,
        apiKey: apiKey.isNotEmpty ? apiKey : null,
      );
      if (!mounted) return;
      final ids = list
          .map((m) => m.id.trim())
          .where((id) => id.isNotEmpty)
          .toSet()
          .toList(growable: false);

      if (ids.isEmpty) {
        setState(() => _error = '接口未返回模型列表，请在下方手动输入模型 ID');
      } else {
        setState(() {
          _discoveredModels = ids;
          if (_selectedModels.isEmpty) {
            _selectedModels.addAll(ids.take(8));
          }
        });
        DshHaptics.medium();
      }
    } catch (e) {
      if (mounted) setState(() => _error = '拉取模型失败: $e');
    } finally {
      if (mounted) setState(() => _isDiscovering = false);
    }
  }

  Future<void> _save() async {
    _commitManualInputToSelection();

    final name = _nameController.text.trim();
    final route = _isEditing
        ? widget.existing!.route
        : (_routeController.text.trim().isNotEmpty
            ? _routeController.text.trim().toLowerCase()
            : _autoRoute(name));
    final baseUrl = _baseUrlController.text.trim();
    final apiKey = _apiKeyController.text.trim();
    final modelIds = _selectedModels.toList(growable: false);

    if (name.isEmpty || baseUrl.isEmpty || modelIds.isEmpty) {
      setState(() => _error = '请填写名称、Base URL，并至少选择或添加一个模型 ID');
      return;
    }
    if (!providerRoutePattern.hasMatch(route)) {
      setState(() => _error = '路由 ID 须以小写字母开头，仅含小写字母、数字和连字符');
      return;
    }

    setState(() {
      _isSaving = true;
      _error = null;
    });

    try {
      final keyRef =
          widget.existing?.apiKeyEnv ?? deriveProviderKeyRef(route);
      if (apiKey.isNotEmpty) {
        await widget.client.setProviderKey(apiKey, ref: keyRef);
      }

      final specs =
          modelIds.map((id) => ProviderModelSpec(id: id)).toList(growable: false);

      if (_isEditing) {
        await widget.client.updateProvider(
          route,
          displayName: name,
          api: _protocol,
          baseUrl: baseUrl,
          apiKeyEnv: keyRef,
          models: specs,
          expectedRevision: widget.revision,
        );
      } else {
        await widget.client.saveProvider(
          ProviderProfile(
            route: route,
            displayName: name,
            api: _protocol.wire,
            baseUrl: baseUrl,
            apiKeyEnv: keyRef,
            models: specs,
          ),
          expectedRevision: widget.revision,
        );
      }
      DshHaptics.medium();
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = '保存失败: $e');
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = _modelFilterController.text.trim().toLowerCase();
    final filteredDiscovered = query.isEmpty
        ? _discoveredModels
        : _discoveredModels
            .where((id) => id.toLowerCase().contains(query))
            .toList(growable: false);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.9,
        ),
        decoration: const BoxDecoration(
          color: DshColors.bgBase,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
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
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 10, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _isEditing ? '编辑模型提供商' : '添加模型提供商',
                        style: const TextStyle(
                          color: DshColors.textPrimary,
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(false),
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 20,
                        color: DshColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!_isEditing) ...[
                        const Text(
                          '快速预设',
                          style: TextStyle(
                            color: DshColors.textSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 8),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final preset in _providerPresets) ...[
                                _PresetPill(
                                  label: preset.label,
                                  selected: _selectedPreset == preset.label,
                                  onTap: () => _applyPreset(preset),
                                ),
                                const SizedBox(width: 8),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],
                      TextField(
                        controller: _nameController,
                        decoration: const InputDecoration(
                          labelText: '显示名称',
                          hintText: '例如 OpenRouter / SiliconFlow',
                        ),
                      ),
                      if (!_isEditing) ...[
                        const SizedBox(height: 10),
                        TextField(
                          controller: _routeController,
                          decoration: const InputDecoration(
                            labelText: '路由标识（可选，默认自动生成）',
                            hintText: '例如 openrouter',
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      const Text(
                        '接口协议',
                        style: TextStyle(
                          color: DshColors.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: _ProtocolOptionCard(
                              title: 'OpenAI Chat',
                              subtitle: '/chat/completions',
                              selected:
                                  _protocol == ProviderApi.openaiCompletions,
                              onTap: () {
                                DshHaptics.selection();
                                setState(
                                  () =>
                                      _protocol = ProviderApi.openaiCompletions,
                                );
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _ProtocolOptionCard(
                              title: 'Responses',
                              subtitle: '/responses',
                              selected: _protocol == ProviderApi.openaiResponses,
                              onTap: () {
                                DshHaptics.selection();
                                setState(
                                  () => _protocol = ProviderApi.openaiResponses,
                                );
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _ProtocolOptionCard(
                              title: 'Anthropic',
                              subtitle: '/messages',
                              selected:
                                  _protocol == ProviderApi.anthropicMessages,
                              onTap: () {
                                DshHaptics.selection();
                                setState(
                                  () =>
                                      _protocol = ProviderApi.anthropicMessages,
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _baseUrlController,
                        keyboardType: TextInputType.url,
                        decoration: const InputDecoration(
                          labelText: 'Base URL',
                          hintText: 'https://api.example.com/v1',
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _apiKeyController,
                        obscureText: _obscureApiKey,
                        decoration: InputDecoration(
                          labelText:
                              _isEditing ? 'API Key（留空保持不变）' : 'API Key',
                          hintText: 'sk-...',
                          suffixIcon: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: '从剪贴板粘贴',
                                icon: const Icon(
                                  Icons.content_paste_rounded,
                                  size: 18,
                                ),
                                onPressed: () async {
                                  final data = await Clipboard.getData(
                                    Clipboard.kTextPlain,
                                  );
                                  final text = data?.text?.trim();
                                  if (text != null && text.isNotEmpty) {
                                    DshHaptics.light();
                                    _apiKeyController.text = text;
                                  }
                                },
                              ),
                              IconButton(
                                tooltip: _obscureApiKey ? '显示密钥' : '隐藏密钥',
                                icon: Icon(
                                  _obscureApiKey
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                  size: 18,
                                ),
                                onPressed: () => setState(
                                  () => _obscureApiKey = !_obscureApiKey,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '模型配置（已选 ${_selectedModels.length} 个）',
                              style: const TextStyle(
                                color: DshColors.textSecondary,
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: _isDiscovering ? null : _discoverModels,
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              minimumSize: const Size(0, 30),
                            ),
                            icon: _isDiscovering
                                ? const SizedBox(
                                    width: 13,
                                    height: 13,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(
                                    Icons.auto_fix_high_rounded,
                                    size: 15,
                                  ),
                            label: const Text(
                              '自动拉取模型',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                      if (_discoveredModels.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: DshColors.bgSidebar,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: DshColors.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _modelFilterController,
                                      decoration: const InputDecoration(
                                        isDense: true,
                                        hintText: '搜索筛选模型 ID…',
                                        prefixIcon: Icon(
                                          Icons.search_rounded,
                                          size: 17,
                                        ),
                                        contentPadding: EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 8,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  TextButton(
                                    onPressed: () {
                                      DshHaptics.light();
                                      setState(
                                        () => _selectedModels
                                            .addAll(filteredDiscovered),
                                      );
                                    },
                                    child: const Text(
                                      '全选',
                                      style: TextStyle(fontSize: 12),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () {
                                      DshHaptics.light();
                                      setState(_selectedModels.clear);
                                    },
                                    child: const Text(
                                      '清空',
                                      style: TextStyle(fontSize: 12),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxHeight: 165),
                                child: SingleChildScrollView(
                                  child: Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      for (final id in filteredDiscovered)
                                        _SelectableModelChip(
                                          id: id,
                                          selected:
                                              _selectedModels.contains(id),
                                          onTap: () {
                                            DshHaptics.selection();
                                            setState(() {
                                              if (_selectedModels.contains(id)) {
                                                _selectedModels.remove(id);
                                              } else {
                                                _selectedModels.add(id);
                                              }
                                            });
                                          },
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (_selectedModels.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final id in _selectedModels)
                              Container(
                                padding: const EdgeInsets.fromLTRB(
                                  10,
                                  4,
                                  6,
                                  4,
                                ),
                                decoration: BoxDecoration(
                                  color: DshColors.accentSoft,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      id,
                                      style: const TextStyle(
                                        color: DshColors.accent,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    GestureDetector(
                                      onTap: () {
                                        DshHaptics.selection();
                                        setState(
                                          () => _selectedModels.remove(id),
                                        );
                                      },
                                      child: const Icon(
                                        Icons.close_rounded,
                                        size: 14,
                                        color: DshColors.accent,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 8),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _manualModelController,
                              onSubmitted: (_) => _commitManualInputToSelection(),
                              decoration: const InputDecoration(
                                labelText: '手动添加模型 ID',
                                hintText: '例如 gpt-4o, claude-sonnet-4-5',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: OutlinedButton(
                              onPressed: _commitManualInputToSelection,
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 14,
                                ),
                              ),
                              child: const Text('添加'),
                            ),
                          ),
                        ],
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: DshColors.toolError.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            _error!,
                            style: const TextStyle(
                              color: DshColors.toolError,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: _isSaving ? null : _save,
                        child: _isSaving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text('保存到桌面端'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PresetPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _PresetPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(9),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? DshColors.accentSoft : DshColors.bgElevated,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: selected ? DshColors.accent : DshColors.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? DshColors.accent : DshColors.textSecondary,
            fontSize: 12.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _ProtocolOptionCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  const _ProtocolOptionCard({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? DshColors.accentSoft : DshColors.bgElevated,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? DshColors.accent : DshColors.border,
            width: selected ? 1.4 : 1,
          ),
        ),
        child: Column(
          children: [
            Text(
              title,
              style: TextStyle(
                color: selected ? DshColors.accent : DshColors.textPrimary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: const TextStyle(
                color: DshColors.textTertiary,
                fontSize: 10,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

class _SelectableModelChip extends StatelessWidget {
  final String id;
  final bool selected;
  final VoidCallback onTap;

  const _SelectableModelChip({
    required this.id,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? DshColors.accentSoft : DshColors.bgBase,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? DshColors.accent : DshColors.border,
          ),
        ),
        child: Text(
          id,
          style: TextStyle(
            color: selected ? DshColors.accent : DshColors.textPrimary,
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
          ),
        ),
      ),
    );
  }
}

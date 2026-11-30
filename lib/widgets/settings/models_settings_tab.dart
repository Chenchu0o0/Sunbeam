import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../data/account_service.dart';
import '../../theme/dsh_colors.dart';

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

    final controller = TextEditingController();
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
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
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'DEEPSEEK_API_KEY',
                hintText: 'sk-...',
              ),
            ),
          ],
        ),
        actions: [
          if (status?.configured == true)
            TextButton(
              onPressed: () => Navigator.of(ctx).pop('clear'),
              style: TextButton.styleFrom(foregroundColor: DshColors.toolError),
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

  Future<void> _deleteProvider(ProviderProfile profile) async {
    final client = context.read<AccountService>().activeClient;
    if (client == null) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除模型提供商'),
        content: Text('确定要移除「${profile.label}」吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: DshColors.toolError),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    try {
      await client.removeProvider(
        profile.route,
        expectedRevision: _providerSettings?.revision,
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('删除失败: $e')),
      );
    }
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
            '模型',
            style: TextStyle(
              color: DshColors.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            '填入各提供商的 API 密钥即可使用其模型。',
            style: TextStyle(color: DshColors.textSecondary, fontSize: 13),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: const TextStyle(color: DshColors.toolError, fontSize: 12),
            ),
          ],
          const SizedBox(height: 16),
          // DeepSeek 官方账号状态卡
          _ProviderCard(
            title: 'DeepSeek 账号',
            statusActive: account.isLoggedIn,
            statusLabel: account.isLoggedIn ? '已登录' : '未登录',
          ),
          const SizedBox(height: 10),
          // 官方 DeepSeek API 入口卡
          _ProviderCard(
            title: 'DeepSeek',
            statusActive: deepseekConfigured,
            trailing: OutlinedButton(
              onPressed: _editOfficialDeepSeekKey,
              style: OutlinedButton.styleFrom(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                minimumSize: const Size(0, 32),
              ),
              child: const Text('编辑', style: TextStyle(fontSize: 12)),
            ),
          ),
          const SizedBox(height: 10),
          // 第三方自定义 API 提供商
          for (final p in profiles) ...[
            _ProviderCard(
              title: p.label,
              isCustom: true,
              statusActive:
                  p.apiKeyEnv == null ||
                  _credentials[p.apiKeyEnv]?.configured == true,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OutlinedButton(
                    onPressed: () => _openProviderEditor(existing: p),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 6,
                      ),
                      minimumSize: const Size(0, 32),
                    ),
                    child: const Text('编辑', style: TextStyle(fontSize: 12)),
                  ),
                  if (_providerSettings?.removable(p.route) ?? true) ...[
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: () => _deleteProvider(p),
                      style: TextButton.styleFrom(
                        foregroundColor: DshColors.toolError,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        minimumSize: const Size(0, 32),
                      ),
                      child: const Text('删除', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
          const SizedBox(height: 4),
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => _openProviderEditor(),
            child: Container(
              height: 46,
              decoration: BoxDecoration(
                color: DshColors.bgBase,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: DshColors.border),
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.add_rounded, size: 18, color: DshColors.textPrimary),
                  SizedBox(width: 6),
                  Text(
                    '添加模型提供商',
                    style: TextStyle(
                      color: DshColors.textPrimary,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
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
  final bool isCustom;
  final bool statusActive;
  final String? statusLabel;
  final Widget? trailing;

  const _ProviderCard({
    required this.title,
    this.isCustom = false,
    required this.statusActive,
    this.statusLabel,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final dotColor =
        statusActive ? DshColors.toolSuccess : DshColors.textTertiary;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: DshColors.bgBase,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: DshColors.border),
      ),
      child: Row(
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
          if (isCustom) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: DshColors.bgElevated,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: DshColors.border),
              ),
              child: const Text(
                '自定义',
                style: TextStyle(
                  color: DshColors.textSecondary,
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
          const SizedBox(width: 8),
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          if (statusLabel != null) ...[
            const SizedBox(width: 5),
            Text(
              statusLabel!,
              style: TextStyle(color: dotColor, fontSize: 12),
            ),
          ],
          const Spacer(),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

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
  final _modelsController = TextEditingController();

  ProviderApi _protocol = ProviderApi.openaiCompletions;
  bool _isDiscovering = false;
  bool _isSaving = false;
  String? _error;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final p = widget.existing;
    if (p != null) {
      _nameController.text = p.displayName ?? p.route;
      _routeController.text = p.route;
      _baseUrlController.text = p.baseUrl ?? '';
      _modelsController.text = p.models.map((m) => m.id).join(', ');
      _protocol = p.protocol ?? ProviderApi.openaiCompletions;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _routeController.dispose();
    _baseUrlController.dispose();
    _apiKeyController.dispose();
    _modelsController.dispose();
    super.dispose();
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

  Future<void> _discoverModels() async {
    final baseUrl = _baseUrlController.text.trim();
    if (baseUrl.isEmpty) {
      setState(() => _error = '请先填写 Base URL');
      return;
    }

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
      if (list.isEmpty) {
        setState(() => _error = '接口未返回模型列表，请手动填写模型 ID');
      } else {
        _modelsController.text = list.map((m) => m.id).join(', ');
      }
    } catch (e) {
      if (mounted) setState(() => _error = '获取模型失败: $e');
    } finally {
      if (mounted) setState(() => _isDiscovering = false);
    }
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    final route = _isEditing
        ? widget.existing!.route
        : (_routeController.text.trim().isNotEmpty
            ? _routeController.text.trim().toLowerCase()
            : _autoRoute(name));
    final baseUrl = _baseUrlController.text.trim();
    final apiKey = _apiKeyController.text.trim();
    final modelIds = _modelsController.text
        .split(RegExp(r'[,\n]+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList(growable: false);

    if (name.isEmpty || baseUrl.isEmpty || modelIds.isEmpty) {
      setState(() => _error = '请填写名称、Base URL 和至少一个模型 ID');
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
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = '保存失败: $e');
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.85,
        ),
        decoration: const BoxDecoration(
          color: DshColors.bgBase,
          borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
        ),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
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
                Text(
                  _isEditing ? '编辑模型提供商' : '添加模型提供商',
                  style: const TextStyle(
                    color: DshColors.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _nameController,
                  decoration: const InputDecoration(
                    labelText: '显示名称',
                    hintText: '例如 LaneAI-1 / OpenRouter',
                  ),
                ),
                if (!_isEditing) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: _routeController,
                    decoration: const InputDecoration(
                      labelText: '路由标识（可选，默认自动生成）',
                      hintText: '例如 custom-laneai',
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                DropdownButtonFormField<ProviderApi>(
                  initialValue: _protocol,
                  decoration: const InputDecoration(labelText: '接口协议'),
                  items: const [
                    DropdownMenuItem(
                      value: ProviderApi.openaiCompletions,
                      child: Text('OpenAI Completions (/v1/chat/completions)'),
                    ),
                    DropdownMenuItem(
                      value: ProviderApi.openaiResponses,
                      child: Text('OpenAI Responses (/v1/responses)'),
                    ),
                    DropdownMenuItem(
                      value: ProviderApi.anthropicMessages,
                      child: Text('Anthropic Messages (/v1/messages)'),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _protocol = v);
                  },
                ),
                const SizedBox(height: 10),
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
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: _isEditing ? 'API Key（留空保持不变）' : 'API Key',
                    hintText: 'sk-...',
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '模型列表（逗号分隔）',
                        style: TextStyle(
                          color: DshColors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _isDiscovering ? null : _discoverModels,
                      icon: _isDiscovering
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.auto_fix_high_rounded, size: 16),
                      label: const Text('自动拉取模型', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
                TextField(
                  controller: _modelsController,
                  maxLines: 3,
                  minLines: 2,
                  decoration: const InputDecoration(
                    hintText: 'gpt-4o, claude-sonnet-4-5, deepseek-chat',
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _error!,
                    style: const TextStyle(
                      color: DshColors.toolError,
                      fontSize: 12,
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
      ),
    );
  }
}

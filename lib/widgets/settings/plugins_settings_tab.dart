import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../data/account_service.dart';
import '../../theme/dsh_colors.dart';

class PluginsSettingsTab extends StatefulWidget {
  const PluginsSettingsTab({super.key});

  @override
  State<PluginsSettingsTab> createState() => _PluginsSettingsTabState();
}

class _PluginsSettingsTabState extends State<PluginsSettingsTab> {
  bool _isLoading = false;
  String? _error;
  List<PluginBundle> _bundles = const [];
  final Set<String> _toggling = {};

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
      final list = await client.listBundles();
      if (!mounted) return;
      setState(() => _bundles = list);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '加载插件列表失败: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _toggleBundle(PluginBundle bundle, bool enabled) async {
    final client = context.read<AccountService>().activeClient;
    if (client == null || _toggling.contains(bundle.name)) return;

    setState(() => _toggling.add(bundle.name));
    try {
      final result = await client.setBundleEnabled(bundle.name, enabled);
      if (!mounted) return;
      if (result.application == PluginApplication.restartRequired) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('「${bundle.title()}」已更新，桌面端重启后生效')),
        );
      } else if (result.application == PluginApplication.failed) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '操作失败: ${result.error?.diagnostic ?? result.error?.code ?? '请检查桌面端状态'}',
            ),
          ),
        );
      }
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('切换插件失败: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => _toggling.remove(bundle.name));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final client = context.watch<AccountService>().activeClient;
    if (client == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            '请先在「远程主机」中连接 Windows 桌面端，即可同步查看并管理桌面端已安装的插件。',
            textAlign: TextAlign.center,
            style: TextStyle(color: DshColors.textSecondary, fontSize: 13),
          ),
        ),
      );
    }

    if (_isLoading && _bundles.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: DshColors.bgBase,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: DshColors.border),
            ),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: DshColors.accentSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.language_rounded,
                    color: DshColors.accent,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '桌面端网页版（完整插件界面）',
                        style: TextStyle(
                          color: DshColors.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        '通过加密隧道直接在手机打开桌面端 Web 界面及所有插件面板',
                        style: TextStyle(
                          color: DshColors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () => context.push('/desktop-web'),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                  ),
                  child: const Text('打开', style: TextStyle(fontSize: 12.5)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              const Expanded(
                child: Text(
                  '桌面端已安装插件',
                  style: TextStyle(
                    color: DshColors.textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                onPressed: _load,
                icon: const Icon(
                  Icons.refresh_rounded,
                  size: 18,
                  color: DshColors.textSecondary,
                ),
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 6),
            Text(
              _error!,
              style: const TextStyle(color: DshColors.toolError, fontSize: 12),
            ),
          ],
          const SizedBox(height: 6),
          if (_bundles.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: DshColors.bgBase,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: DshColors.border),
              ),
              child: const Text(
                '桌面端暂未返回插件包列表（请确认桌面端运行的是 0.2.x 版本）。',
                textAlign: TextAlign.center,
                style: TextStyle(color: DshColors.textSecondary, fontSize: 13),
              ),
            )
          else
            for (final b in _bundles) ...[
              _BundleCard(
                bundle: b,
                isToggling: _toggling.contains(b.name),
                onToggle: b.readOnlyReason == null && b.installed
                    ? (val) => _toggleBundle(b, val)
                    : null,
              ),
              const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }
}

class _BundleCard extends StatelessWidget {
  final PluginBundle bundle;
  final bool isToggling;
  final ValueChanged<bool>? onToggle;

  const _BundleCard({
    required this.bundle,
    required this.isToggling,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final title = bundle.title('zh');
    final summary = bundle.summary('zh');

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: DshColors.bgBase,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: DshColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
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
                    if (bundle.version != null) ...[
                      const SizedBox(width: 6),
                      Text(
                        'v${bundle.version}',
                        style: const TextStyle(
                          color: DshColors.textTertiary,
                          fontSize: 11,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ],
                    if (bundle.official) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: DshColors.accentSoft,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Text(
                          '官方',
                          style: TextStyle(
                            color: DshColors.accent,
                            fontSize: 10,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (title != bundle.name) ...[
                  const SizedBox(height: 2),
                  Text(
                    bundle.name,
                    style: const TextStyle(
                      color: DshColors.textTertiary,
                      fontSize: 11,
                      fontFamily: 'monospace',
                    ),
                  ),
                ],
                if (summary != null && summary.trim().isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(
                    summary,
                    style: const TextStyle(
                      color: DshColors.textSecondary,
                      fontSize: 12,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                if (bundle.error != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    bundle.error!.diagnostic ?? bundle.error!.code,
                    style: const TextStyle(
                      color: DshColors.toolError,
                      fontSize: 11,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          if (isToggling)
            const Padding(
              padding: EdgeInsets.all(10),
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            Switch(
              value: bundle.enabled,
              activeThumbColor: DshColors.accent,
              onChanged: onToggle,
            ),
        ],
      ),
    );
  }
}

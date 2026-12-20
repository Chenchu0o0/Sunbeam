import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../data/host_manager.dart';
import '../../data/host_profile.dart';
import '../../data/theme_controller.dart';
import '../../data/voice_input_service.dart';
import '../../theme/sunbeam_colors.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _barkCtrl = TextEditingController();
  final _ntfyCtrl = TextEditingController();
  final _customHostCtrl = TextEditingController();
  bool _loadedProfile = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loadedProfile) {
      final profile = context.read<HostManager>().activeProfile;
      if (profile != null) {
        _barkCtrl.text = profile.barkUrl ?? '';
        _ntfyCtrl.text = profile.ntfyUrl ?? '';
        _customHostCtrl.text = profile.customHost ?? '';
      }
      _loadedProfile = true;
    }
  }

  @override
  void dispose() {
    _barkCtrl.dispose();
    _ntfyCtrl.dispose();
    _customHostCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.sb;
    final themeCtrl = context.watch<ThemeController>();
    final voice = context.watch<VoiceInputService>();
    final manager = context.watch<HostManager>();
    final profile = manager.activeProfile;
    final client = manager.client;

    return Scaffold(
      appBar: AppBar(title: const Text('Sunbeam 设置')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (profile != null && client != null) ...[
            _SectionTitle('画质与桌面控制'),
            Card(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '画面清晰度档位',
                          style: TextStyle(
                            color: p.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: VideoQuality.values.map((q) {
                            final selected = client.quality == q;
                            return ChoiceChip(
                              label: Text('${q.label} (${q.subtitle})'),
                              selected: selected,
                              selectedColor: p.accentSoft,
                              onSelected: (_) {
                                client.startCapture(
                                  client.activeTarget,
                                  quality: q,
                                );
                                unawaited(
                                  manager.updateHostProfile(
                                    profile.copyWith(quality: q),
                                  ),
                                );
                              },
                            );
                          }).toList(growable: false),
                        ),
                      ],
                    ),
                  ),
                  Divider(color: p.borderLight, height: 1),
                  SwitchListTile(
                    title: const Text('防止电脑自动息屏锁屏'),
                    subtitle: const Text('远程操控期间保持 Windows 亮屏解锁'),
                    value: client.keepAwake,
                    onChanged: (v) {
                      client.setKeepAwake(v);
                      unawaited(
                        manager.updateHostProfile(profile.copyWith(keepAwake: v)),
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            _SectionTitle('免服务器离线推送（Bark / ntfy）'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    TextField(
                      controller: _barkCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Bark Key 或完整 URL',
                        hintText: 'https://api.day.app/你的Key',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _ntfyCtrl,
                      decoration: const InputDecoration(
                        labelText: 'ntfy Topic URL（可选）',
                        hintText: 'https://ntfy.sh/你的频道',
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton(
                            onPressed: () {
                              final bark = _barkCtrl.text.trim();
                              final ntfy = _ntfyCtrl.text.trim();
                              client.updateNotifyConfig(
                                barkUrl: bark.isEmpty ? null : bark,
                                ntfyUrl: ntfy.isEmpty ? null : ntfy,
                              );
                              unawaited(
                                manager.updateHostProfile(
                                  profile.copyWith(
                                    barkUrl: bark.isEmpty ? null : bark,
                                    ntfyUrl: ntfy.isEmpty ? null : ntfy,
                                  ),
                                ),
                              );
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('已同步至桌面伴侣')),
                              );
                            },
                            child: const Text('保存并下发'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        OutlinedButton(
                          onPressed: client.sendNotifyTest,
                          child: const Text('测试推送'),
                        ),
                      ],
                    ),
                    if (client.notifyFeedback != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        client.notifyFeedback!,
                        style: TextStyle(color: p.accent, fontSize: 12),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            _SectionTitle('当前主机网络'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'LAN: ${profile.lanIps.isEmpty ? "无" : profile.lanIps.join(", ")}\n'
                      'Tailscale: ${profile.tailscaleIp ?? "无"}\n'
                      '端口: ${profile.port}\n'
                      '证书指纹: ${profile.fingerprint}',
                      style: TextStyle(
                        color: p.textSecondary,
                        fontSize: 12,
                        fontFamily: 'monospace',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _customHostCtrl,
                      decoration: const InputDecoration(
                        labelText: '备用自定义地址 / 域名（可选）',
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        FilledButton.tonal(
                          onPressed: () {
                            final next = profile.copyWith(
                              customHost: _customHostCtrl.text.trim().isEmpty
                                  ? null
                                  : _customHostCtrl.text.trim(),
                            );
                            unawaited(manager.updateHostProfile(next));
                            unawaited(manager.connectHost(next));
                          },
                          child: const Text('保存并重测速'),
                        ),
                        const Spacer(),
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: SunbeamColors.danger,
                          ),
                          onPressed: () async {
                            await manager.removeHost(profile.hostId);
                            if (context.mounted) context.go('/');
                          },
                          child: const Text('移除此主机'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],

          _SectionTitle('语音与外观'),
          Card(
            child: Column(
              children: [
                ListTile(
                  title: const Text('原生语音识别语言'),
                  subtitle: Text(voice.localeId),
                  trailing: DropdownButton<String>(
                    value: voice.localeId,
                    underline: const SizedBox.shrink(),
                    items: const [
                      DropdownMenuItem(value: 'zh_CN', child: Text('中文（zh_CN）')),
                      DropdownMenuItem(value: 'en_US', child: Text('English（en_US）')),
                    ],
                    onChanged: (v) {
                      if (v != null) voice.setLocale(v);
                    },
                  ),
                ),
                Divider(color: p.borderLight, height: 1),
                ListTile(
                  title: const Text('主题外观'),
                  trailing: DropdownButton<ThemeMode>(
                    value: themeCtrl.themeMode,
                    underline: const SizedBox.shrink(),
                    items: const [
                      DropdownMenuItem(value: ThemeMode.dark, child: Text('深空暗黑')),
                      DropdownMenuItem(value: ThemeMode.light, child: Text('极简浅白')),
                      DropdownMenuItem(value: ThemeMode.system, child: Text('跟随系统')),
                    ],
                    onChanged: (m) {
                      if (m != null) unawaited(themeCtrl.setThemeMode(m));
                    },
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

class _SectionTitle extends StatelessWidget {
  final String text;
  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) {
    final p = context.sb;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          color: p.textSecondary,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

import 'dart:async';
import 'package:flutter/cupertino.dart';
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

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: Scaffold(
      backgroundColor: p.bgBase,
      appBar: AppBar(
        backgroundColor: p.bgBase,
        title: const Text('设置'),
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => context.pop(),
          child: Icon(CupertinoIcons.chevron_back, color: p.textPrimary),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 36),
        children: [
          if (profile != null && client != null) ...[
            CupertinoListSection.insetGrouped(
              backgroundColor: p.bgBase,
              header: Text(
                '画质与桌面控制',
                style: TextStyle(fontSize: 12.5, color: p.textSecondary),
              ),
              children: [
                Container(
                  color: p.bgSurface,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '画面清晰度',
                        style: TextStyle(
                          color: p.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: CupertinoSlidingSegmentedControl<VideoQuality>(
                          backgroundColor: p.bgBase,
                          thumbColor: p.isDark ? p.bgElevated : Colors.white,
                          groupValue: client.quality,
                          children: {
                            for (final q in VideoQuality.values)
                              q: Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 4),
                                child: Text(
                                  q.label,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    color: p.textPrimary,
                                  ),
                                ),
                              ),
                          },
                          onValueChanged: (q) {
                            if (q == null) return;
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
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        client.quality.subtitle,
                        style: TextStyle(color: p.textTertiary, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                CupertinoListTile(
                  backgroundColor: p.bgSurface,
                  title: Text(
                    '防止电脑自动息屏',
                    style: TextStyle(color: p.textPrimary, fontSize: 15),
                  ),
                  subtitle: Text(
                    '操控期间保持 Windows 解锁亮屏',
                    style: TextStyle(color: p.textTertiary, fontSize: 12),
                  ),
                  trailing: CupertinoSwitch(
                    value: client.keepAwake,
                    activeTrackColor: SunbeamColors.onlineGreen,
                    onChanged: (v) {
                      client.setKeepAwake(v);
                      unawaited(
                        manager.updateHostProfile(
                          profile.copyWith(keepAwake: v),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),

            CupertinoListSection.insetGrouped(
              backgroundColor: p.bgBase,
              header: Text(
                '免服务器推送（BARK / NTFY）',
                style: TextStyle(fontSize: 12.5, color: p.textSecondary),
              ),
              children: [
                Container(
                  color: p.bgSurface,
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    children: [
                      CupertinoTextField(
                        controller: _barkCtrl,
                        placeholder: 'Bark Key 或完整 URL',
                        onTapOutside: (_) =>
                            FocusManager.instance.primaryFocus?.unfocus(),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: p.bgBase,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        style: TextStyle(color: p.textPrimary, fontSize: 14),
                        placeholderStyle:
                            TextStyle(color: p.textTertiary, fontSize: 14),
                      ),
                      const SizedBox(height: 10),
                      CupertinoTextField(
                        controller: _ntfyCtrl,
                        placeholder: 'ntfy Topic URL（可选）',
                        onTapOutside: (_) =>
                            FocusManager.instance.primaryFocus?.unfocus(),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: p.bgBase,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        style: TextStyle(color: p.textPrimary, fontSize: 14),
                        placeholderStyle:
                            TextStyle(color: p.textTertiary, fontSize: 14),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: SizedBox(
                              height: 42,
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
                          ),
                          const SizedBox(width: 10),
                          SizedBox(
                            height: 42,
                            child: OutlinedButton(
                              onPressed: client.sendNotifyTest,
                              child: const Text('测试'),
                            ),
                          ),
                        ],
                      ),
                      if (client.notifyFeedback != null) ...[
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            client.notifyFeedback!,
                            style:
                                TextStyle(color: p.textSecondary, fontSize: 12),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),

            CupertinoListSection.insetGrouped(
              backgroundColor: p.bgBase,
              header: Text(
                '当前主机网络',
                style: TextStyle(fontSize: 12.5, color: p.textSecondary),
              ),
              children: [
                Container(
                  color: p.bgSurface,
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _InfoRow(
                        label: 'LAN',
                        value: profile.lanIps.isEmpty
                            ? '无'
                            : profile.lanIps.join(', '),
                      ),
                      const SizedBox(height: 6),
                      _InfoRow(
                        label: 'Tailscale',
                        value: profile.tailscaleIp ?? '无',
                      ),
                      const SizedBox(height: 6),
                      _InfoRow(label: '端口', value: '${profile.port}'),
                      const SizedBox(height: 6),
                      Text(
                        '指纹：${profile.fingerprint}',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                          color: p.textTertiary,
                        ),
                      ),
                      const SizedBox(height: 12),
                      CupertinoTextField(
                        controller: _customHostCtrl,
                        placeholder: '备用自定义地址 / 域名（可选）',
                        onTapOutside: (_) =>
                            FocusManager.instance.primaryFocus?.unfocus(),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: p.bgBase,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        style: TextStyle(color: p.textPrimary, fontSize: 14),
                        placeholderStyle:
                            TextStyle(color: p.textTertiary, fontSize: 14),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          OutlinedButton(
                            onPressed: () {
                              final next = profile.copyWith(
                                customHost:
                                    _customHostCtrl.text.trim().isEmpty
                                        ? null
                                        : _customHostCtrl.text.trim(),
                              );
                              unawaited(manager.updateHostProfile(next));
                              unawaited(manager.connectHost(next));
                            },
                            child: const Text('保存并重测速'),
                          ),
                          const Spacer(),
                          CupertinoButton(
                            padding: EdgeInsets.zero,
                            onPressed: () async {
                              await manager.removeHost(profile.hostId);
                              if (context.mounted) context.go('/');
                            },
                            child: const Text(
                              '移除此主机',
                              style: TextStyle(
                                color: SunbeamColors.dangerRed,
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],

          CupertinoListSection.insetGrouped(
            backgroundColor: p.bgBase,
            header: Text(
              '语音与外观',
              style: TextStyle(fontSize: 12.5, color: p.textSecondary),
            ),
            children: [
              Container(
                color: p.bgSurface,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '语音识别语言',
                      style: TextStyle(
                        color: p.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: CupertinoSlidingSegmentedControl<String>(
                        backgroundColor: p.bgBase,
                        thumbColor: p.isDark ? p.bgElevated : Colors.white,
                        groupValue: voice.localeId,
                        children: {
                          'zh_CN': Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Text(
                              '中文',
                              style: TextStyle(
                                fontSize: 13.5,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                          'en_US': Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Text(
                              'English',
                              style: TextStyle(
                                fontSize: 13.5,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                        },
                        onValueChanged: (v) {
                          if (v != null) voice.setLocale(v);
                        },
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                color: p.bgSurface,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '外观模式',
                      style: TextStyle(
                        color: p.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: CupertinoSlidingSegmentedControl<ThemeMode>(
                        backgroundColor: p.bgBase,
                        thumbColor: p.isDark ? p.bgElevated : Colors.white,
                        groupValue: themeCtrl.themeMode,
                        children: {
                          ThemeMode.system: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Text(
                              '自动',
                              style: TextStyle(
                                fontSize: 13.5,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                          ThemeMode.light: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Text(
                              '浅色',
                              style: TextStyle(
                                fontSize: 13.5,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                          ThemeMode.dark: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Text(
                              '深色',
                              style: TextStyle(
                                fontSize: 13.5,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                        },
                        onValueChanged: (m) {
                          if (m != null) unawaited(themeCtrl.setThemeMode(m));
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _InfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final p = context.sb;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 72,
          child: Text(
            label,
            style: TextStyle(fontSize: 13, color: p.textSecondary),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              fontSize: 13,
              fontFamily: 'monospace',
              color: p.textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}

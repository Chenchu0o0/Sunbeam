import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../data/host_manager.dart';
import '../../data/sunbeam_host_client.dart';
import '../../theme/sunbeam_colors.dart';
import '../../utils/haptics.dart';
import '../../widgets/common/sunbeam_brand_logo.dart';
import '../../widgets/workspace/desktop_viewport.dart';
import '../../widgets/workspace/terminal_workspace.dart';
import '../../widgets/workspace/voice_composer_bar.dart';

enum _WorkspaceMode { desktop, terminal }

class WorkspacePage extends StatefulWidget {
  const WorkspacePage({super.key});

  @override
  State<WorkspacePage> createState() => _WorkspacePageState();
}

class _WorkspacePageState extends State<WorkspacePage> {
  _WorkspaceMode _mode = _WorkspaceMode.desktop;
  int? _activePtyId;

  @override
  Widget build(BuildContext context) {
    final p = context.sb;
    final manager = context.watch<HostManager>();
    final client = manager.client;

    if (client == null) {
      return _DisconnectedScaffold(manager: manager);
    }

    return AnimatedBuilder(
      animation: client,
      builder: (context, _) {
        final routeLabel = manager.activeRoute?.label ?? '直连';
        final rtt = client.rttMs;
        final badgeColor = switch (client.phase) {
          SunbeamConnectionPhase.connected => SunbeamColors.emerald,
          SunbeamConnectionPhase.connecting ||
          SunbeamConnectionPhase.reconnecting =>
            SunbeamColors.amber,
          _ => SunbeamColors.danger,
        };

        return Scaffold(
          drawer: _HostDrawer(manager: manager),
          appBar: AppBar(
            titleSpacing: 0,
            title: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        client.profile.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                      Row(
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: badgeColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            client.paused
                                ? '已暂停控制'
                                : client.isConnected
                                    ? (rtt != null
                                        ? '$routeLabel · ${rtt}ms'
                                        : routeLabel)
                                    : (client.phase ==
                                            SunbeamConnectionPhase.reconnecting
                                        ? '重连中…'
                                        : '连接中…'),
                            style: TextStyle(
                              fontSize: 11,
                              color: p.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                // 双模切换胶囊
                SegmentedButton<_WorkspaceMode>(
                  showSelectedIcon: false,
                  style: ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: const WidgetStatePropertyAll(
                      EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    ),
                    backgroundColor: WidgetStateProperty.resolveWith((states) {
                      if (states.contains(WidgetState.selected)) {
                        return p.accentSoft;
                      }
                      return p.bgElevated;
                    }),
                  ),
                  segments: const [
                    ButtonSegment(
                      value: _WorkspaceMode.desktop,
                      label: Text('视窗', style: TextStyle(fontSize: 12)),
                    ),
                    ButtonSegment(
                      value: _WorkspaceMode.terminal,
                      label: Text('终端', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                  selected: {_mode},
                  onSelectionChanged: (selection) {
                    SunbeamHaptics.selection();
                    setState(() => _mode = selection.first);
                  },
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: '设置',
                icon: const Icon(Icons.tune_rounded),
                onPressed: () => context.push('/settings'),
              ),
            ],
          ),
          body: Column(
            children: [
              if (client.lastError != null && !client.isConnected)
                Container(
                  width: double.infinity,
                  color: SunbeamColors.danger.withValues(alpha: 0.14),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          client.lastError!,
                          style: const TextStyle(
                            color: SunbeamColors.danger,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => unawaited(manager.connectHost(client.profile)),
                        child: const Text('重连'),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: _mode == _WorkspaceMode.desktop
                    ? DesktopViewport(client: client)
                    : TerminalWorkspace(
                        client: client,
                        onActiveSessionChanged: (id) => _activePtyId = id,
                      ),
              ),
              VoiceComposerBar(
                targetHint: _mode == _WorkspaceMode.desktop
                    ? '输入或长按说话，将注入当前桌面窗口…'
                    : '输入或长按说话，将发送到当前终端…',
                showSubmitEnterToggle: true,
                onSend: (text, submitEnter) {
                  if (_mode == _WorkspaceMode.desktop) {
                    client.sendText(text, submitEnter: submitEnter);
                  } else {
                    final id = _activePtyId ??
                        (client.ptySessions.isNotEmpty
                            ? client.ptySessions.first.id
                            : null);
                    if (id == null) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('请先新建一个终端标签')),
                      );
                      return;
                    }
                    client.sendPtyInput(
                      id,
                      submitEnter ? '$text\r' : text,
                    );
                  }
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

class _DisconnectedScaffold extends StatelessWidget {
  final HostManager manager;

  const _DisconnectedScaffold({required this.manager});

  @override
  Widget build(BuildContext context) {
    final p = context.sb;
    return Scaffold(
      appBar: AppBar(
        title: const SunbeamBrandHeader(),
        actions: [
          IconButton(
            tooltip: '设置',
            icon: const Icon(Icons.tune_rounded),
            onPressed: () => context.push('/settings'),
          ),
        ],
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SunbeamBrandMark(size: 72),
              const SizedBox(height: 18),
              Text(
                'Sunbeam 晴束',
                style: TextStyle(
                  color: p.textPrimary,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '无服务器 · 局域网 / Tailscale 直连遥控你的 Windows 桌面与终端',
                textAlign: TextAlign.center,
                style: TextStyle(color: p.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: p.accent,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 12,
                  ),
                ),
                onPressed: () => context.push('/pairing'),
                icon: const Icon(Icons.qr_code_scanner_rounded),
                label: const Text('发现或配对电脑'),
              ),
              if (manager.hosts.isNotEmpty) ...[
                const SizedBox(height: 18),
                ...manager.hosts.map(
                  (h) => Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: OutlinedButton.icon(
                      onPressed: () => unawaited(manager.connectHost(h)),
                      icon: const Icon(Icons.desktop_windows_rounded, size: 18),
                      label: Text('直连 ${h.displayName}'),
                    ),
                  ),
                ),
              ],
              if (manager.statusMessage != null) ...[
                const SizedBox(height: 14),
                Text(
                  manager.statusMessage!,
                  style: TextStyle(color: p.textTertiary, fontSize: 12),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _HostDrawer extends StatelessWidget {
  final HostManager manager;

  const _HostDrawer({required this.manager});

  @override
  Widget build(BuildContext context) {
    final p = context.sb;
    return Drawer(
      backgroundColor: p.bgSurface,
      child: SafeArea(
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Align(
                alignment: Alignment.centerLeft,
                child: SunbeamBrandHeader(),
              ),
            ),
            Divider(color: p.border, height: 1),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  Text(
                    '已配对主机',
                    style: TextStyle(
                      color: p.textTertiary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ...manager.hosts.map((h) {
                    final active = manager.activeProfile?.hostId == h.hostId;
                    return ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      tileColor: active ? p.accentSoft : Colors.transparent,
                      leading: Icon(
                        Icons.desktop_windows_rounded,
                        color: active ? p.accent : p.textSecondary,
                      ),
                      title: Text(
                        h.displayName,
                        style: TextStyle(
                          color: p.textPrimary,
                          fontWeight:
                              active ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                      subtitle: Text(
                        '${h.lanIps.isNotEmpty ? h.lanIps.first : h.tailscaleIp ?? ''}:${h.port}',
                        style: TextStyle(color: p.textTertiary, fontSize: 11),
                      ),
                      onTap: () {
                        Navigator.of(context).pop();
                        unawaited(manager.connectHost(h));
                      },
                    );
                  }),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.tonalIcon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    context.push('/pairing');
                  },
                  icon: const Icon(Icons.add_link_rounded),
                  label: const Text('添加 / 扫码配对新电脑'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

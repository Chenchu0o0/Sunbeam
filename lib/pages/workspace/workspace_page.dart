import 'dart:async';
import 'dart:ui';
import 'package:flutter/cupertino.dart';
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

  Future<void> _openHostSheet(HostManager manager) async {
    SunbeamHaptics.selection();
    final p = context.sb;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        return ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
            child: Container(
              color: p.glassFill,
              padding: EdgeInsets.fromLTRB(
                16,
                10,
                16,
                MediaQuery.of(ctx).padding.bottom + 16,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: p.textTertiary.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const SunbeamBrandHeader(),
                      const Spacer(),
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(32, 32),
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          context.push('/settings');
                        },
                        child: Icon(
                          CupertinoIcons.gear,
                          size: 20,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Container(
                    decoration: BoxDecoration(
                      color: p.bgSurface,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < manager.hosts.length; i++) ...[
                          if (i > 0)
                            Divider(
                              height: 0.5,
                              indent: 48,
                              color: p.borderLight,
                            ),
                          _HostRow(
                            name: manager.hosts[i].displayName,
                            subtitle: [
                              if (manager.hosts[i].lanIps.isNotEmpty)
                                manager.hosts[i].lanIps.first,
                              if (manager.hosts[i].tailscaleIp != null)
                                'TS ${manager.hosts[i].tailscaleIp}',
                            ].join(' · '),
                            active: manager.activeProfile?.hostId ==
                                manager.hosts[i].hostId,
                            onTap: () {
                              SunbeamHaptics.selection();
                              Navigator.of(ctx).pop();
                              unawaited(manager.connectHost(manager.hosts[i]));
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: FilledButton.icon(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        context.push('/pairing');
                      },
                      icon: const Icon(CupertinoIcons.qrcode_viewfinder, size: 18),
                      label: const Text('扫码 / 发现新电脑'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _openWindowSheet(SunbeamHostClient client) async {
    SunbeamHaptics.selection();
    client.refreshWindows();
    final p = context.sb;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        return AnimatedBuilder(
          animation: client,
          builder: (ctx, _) {
            final windows = client.windows;
            return ClipRRect(
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(20)),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                child: Container(
                  color: p.glassFill,
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(ctx).size.height * 0.65,
                  ),
                  padding: EdgeInsets.fromLTRB(
                    16,
                    10,
                    16,
                    MediaQuery.of(ctx).padding.bottom + 14,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: p.textTertiary.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Text(
                            '选择追踪窗口',
                            style: TextStyle(
                              color: p.textPrimary,
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const Spacer(),
                          CupertinoButton(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(32, 32),
                            onPressed: client.refreshWindows,
                            child: Icon(
                              CupertinoIcons.refresh,
                              size: 18,
                              color: p.textPrimary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Flexible(
                        child: Container(
                          decoration: BoxDecoration(
                            color: p.bgSurface,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: ListView.separated(
                            shrinkWrap: true,
                            itemCount: windows.length,
                            separatorBuilder: (_, _) => Divider(
                              height: 0.5,
                              indent: 46,
                              color: p.borderLight,
                            ),
                            itemBuilder: (_, i) {
                              final win = windows[i];
                              final selected = win.id == client.activeTarget;
                              return InkWell(
                                onTap: () {
                                  SunbeamHaptics.selection();
                                  client.startCapture(win.id);
                                  Navigator.of(ctx).pop();
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 12,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        win.isDesktop
                                            ? CupertinoIcons.desktopcomputer
                                            : CupertinoIcons.macwindow,
                                        size: 19,
                                        color: selected
                                            ? p.textPrimary
                                            : p.textSecondary,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              win.isDesktop
                                                  ? '全桌面（主显示器）'
                                                  : win.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 14,
                                                fontWeight: selected
                                                    ? FontWeight.w600
                                                    : FontWeight.w400,
                                                color: p.textPrimary,
                                              ),
                                            ),
                                            if (!win.isDesktop &&
                                                win.processName.isNotEmpty)
                                              Text(
                                                '${win.processName} · ${win.width}×${win.height}',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color: p.textTertiary,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      if (selected)
                                        Icon(
                                          CupertinoIcons.checkmark,
                                          size: 16,
                                          color: p.textPrimary,
                                        ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  String _activeWindowLabel(SunbeamHostClient client) {
    for (final w in client.windows) {
      if (w.id == client.activeTarget) {
        return w.isDesktop ? '全桌面' : w.title;
      }
    }
    return '全桌面';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.sb;
    final manager = context.watch<HostManager>();
    final client = manager.client;

    if (client == null) {
      return _MinimalHomeScaffold(manager: manager);
    }

    return AnimatedBuilder(
      animation: client,
      builder: (context, _) {
        final routeLabel = manager.activeRoute?.label ?? '直连';
        final rtt = client.rttMs;
        final badgeColor = switch (client.phase) {
          SunbeamConnectionPhase.connected => SunbeamColors.onlineGreen,
          SunbeamConnectionPhase.connecting ||
          SunbeamConnectionPhase.reconnecting =>
            SunbeamColors.warningAmber,
          _ => SunbeamColors.dangerRed,
        };

        final statusText = client.paused
            ? '已暂停'
            : client.isConnected
                ? (rtt != null ? '$routeLabel ${rtt}ms' : routeLabel)
                : (client.phase == SunbeamConnectionPhase.reconnecting
                    ? '重连中'
                    : '连接中');

        return Scaffold(
          backgroundColor: p.bgBase,
          body: Column(
            children: [
              // 极简 1 行 iOS 毛玻璃顶栏
              ClipRect(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                  child: Container(
                    padding: EdgeInsets.fromLTRB(
                      12,
                      MediaQuery.of(context).padding.top + 6,
                      8,
                      8,
                    ),
                    decoration: BoxDecoration(
                      color: p.glassFill,
                      border: Border(
                        bottom: BorderSide(color: p.borderLight, width: 0.5),
                      ),
                    ),
                    child: Row(
                      children: [
                        // 左侧：主机切换按钮 + 状态圆点
                        GestureDetector(
                          onTap: () => unawaited(_openHostSheet(manager)),
                          behavior: HitTestBehavior.opaque,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: badgeColor,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  ConstrainedBox(
                                    constraints:
                                        const BoxConstraints(maxWidth: 88),
                                    child: Text(
                                      client.profile.displayName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: p.textPrimary,
                                        height: 1.1,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    statusText,
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: p.textSecondary,
                                      height: 1.1,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),

                        // 中间：目标窗口选择器胶囊（视窗模式）或终端标题
                        Expanded(
                          child: Center(
                            child: _mode == _WorkspaceMode.desktop
                                ? GestureDetector(
                                    onTap: () =>
                                        unawaited(_openWindowSheet(client)),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 11,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: p.bgElevated
                                            .withValues(alpha: 0.78),
                                        borderRadius:
                                            BorderRadius.circular(18),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Flexible(
                                            child: Text(
                                              _activeWindowLabel(client),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w600,
                                                color: p.textPrimary,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 3),
                                          Icon(
                                            CupertinoIcons.chevron_down,
                                            size: 12,
                                            color: p.textSecondary,
                                          ),
                                        ],
                                      ),
                                    ),
                                  )
                                : Text(
                                    '原生终端',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: p.textPrimary,
                                    ),
                                  ),
                          ),
                        ),

                        // 右侧：视窗/终端 一键切换 + 设置
                        CupertinoButton(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          minimumSize: const Size(34, 34),
                          onPressed: () {
                            SunbeamHaptics.selection();
                            setState(() {
                              _mode = _mode == _WorkspaceMode.desktop
                                  ? _WorkspaceMode.terminal
                                  : _WorkspaceMode.desktop;
                            });
                          },
                          child: Icon(
                            _mode == _WorkspaceMode.desktop
                                ? CupertinoIcons
                                    .chevron_left_slash_chevron_right
                                : CupertinoIcons.macwindow,
                            size: 19,
                            color: p.textPrimary,
                          ),
                        ),
                        CupertinoButton(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          minimumSize: const Size(34, 34),
                          onPressed: () => context.push('/settings'),
                          child: Icon(
                            CupertinoIcons.slider_horizontal_3,
                            size: 19,
                            color: p.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              if (client.lastError != null && !client.isConnected)
                Container(
                  width: double.infinity,
                  color: SunbeamColors.dangerRed.withValues(alpha: 0.12),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          client.lastError!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: SunbeamColors.dangerRed,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      CupertinoButton(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: const Size(0, 26),
                        onPressed: () =>
                            unawaited(manager.connectHost(client.profile)),
                        child: const Text(
                          '重连',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: SunbeamColors.dangerRed,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

              // 主视口
              Expanded(
                child: _mode == _WorkspaceMode.desktop
                    ? DesktopViewport(client: client)
                    : TerminalWorkspace(
                        client: client,
                        onActiveSessionChanged: (id) => _activePtyId = id,
                      ),
              ),

              // Sharkode 极简底部语音/草稿输入区
              VoiceComposerBar(
                targetHint:
                    _mode == _WorkspaceMode.desktop ? '发送指令到窗口…' : '发送到当前终端…',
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
                    client.sendPtyInput(id, submitEnter ? '$text\r' : text);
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

class _HostRow extends StatelessWidget {
  final String name;
  final String subtitle;
  final bool active;
  final VoidCallback onTap;

  const _HostRow({
    required this.name,
    required this.subtitle,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.sb;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Icon(
              CupertinoIcons.desktopcomputer,
              size: 20,
              color: active ? p.textPrimary : p.textSecondary,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                      color: p.textPrimary,
                    ),
                  ),
                  if (subtitle.isNotEmpty)
                    Text(
                      subtitle,
                      style: TextStyle(fontSize: 12, color: p.textTertiary),
                    ),
                ],
              ),
            ),
            if (active)
              Icon(
                CupertinoIcons.checkmark_circle_fill,
                size: 18,
                color: SunbeamColors.onlineGreen,
              ),
          ],
        ),
      ),
    );
  }
}

/// 未连接时的极简 Sharkode 风首页：右上角扫码与设置，主体直接呈现已配对与局域网发现设备。
class _MinimalHomeScaffold extends StatelessWidget {
  final HostManager manager;

  const _MinimalHomeScaffold({required this.manager});

  @override
  Widget build(BuildContext context) {
    final p = context.sb;
    return Scaffold(
      backgroundColor: p.bgBase,
      appBar: AppBar(
        backgroundColor: p.bgBase,
        centerTitle: false,
        title: const SunbeamBrandHeader(),
        actions: [
          CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            minimumSize: const Size(36, 36),
            onPressed: () => context.push('/pairing'),
            child: Icon(
              CupertinoIcons.qrcode_viewfinder,
              size: 22,
              color: p.textPrimary,
            ),
          ),
          CupertinoButton(
            padding: const EdgeInsets.only(left: 4, right: 12),
            minimumSize: const Size(36, 36),
            onPressed: () => context.push('/settings'),
            child: Icon(
              CupertinoIcons.slider_horizontal_3,
              size: 21,
              color: p.textPrimary,
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          if (manager.hosts.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(left: 6, bottom: 8),
              child: Text(
                '我的电脑',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: p.textSecondary,
                ),
              ),
            ),
            Container(
              decoration: BoxDecoration(
                color: p.bgSurface,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                children: [
                  for (var i = 0; i < manager.hosts.length; i++) ...[
                    if (i > 0)
                      Divider(height: 0.5, indent: 48, color: p.borderLight),
                    _HostRow(
                      name: manager.hosts[i].displayName,
                      subtitle: [
                        if (manager.hosts[i].lanIps.isNotEmpty)
                          'LAN ${manager.hosts[i].lanIps.first}',
                        if (manager.hosts[i].tailscaleIp != null)
                          'TS ${manager.hosts[i].tailscaleIp}',
                      ].join(' · '),
                      active: false,
                      onTap: () =>
                          unawaited(manager.connectHost(manager.hosts[i])),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 22),
          ],

          if (manager.discoveredHosts.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(left: 6, bottom: 8),
              child: Text(
                '局域网发现',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: p.textSecondary,
                ),
              ),
            ),
            Container(
              decoration: BoxDecoration(
                color: p.bgSurface,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                children: [
                  for (var i = 0; i < manager.discoveredHosts.length; i++) ...[
                    if (i > 0)
                      Divider(height: 0.5, indent: 48, color: p.borderLight),
                    _HostRow(
                      name: manager.discoveredHosts[i].name,
                      subtitle:
                          '${manager.discoveredHosts[i].address}:${manager.discoveredHosts[i].port}',
                      active: false,
                      onTap: () => context.push('/pairing'),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 22),
          ],

          if (manager.hosts.isEmpty) ...[
            const SizedBox(height: 44),
            const Center(child: SunbeamBrandMark(size: 76)),
            const SizedBox(height: 18),
            Center(
              child: Text(
                'Sunbeam',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                  letterSpacing: -0.5,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Center(
              child: Text(
                '局域网 / Tailscale 直连 · 无服务器遥控电脑',
                style: TextStyle(fontSize: 13, color: p.textSecondary),
              ),
            ),
            const SizedBox(height: 28),
          ],

          SizedBox(
            width: double.infinity,
            height: 48,
            child: FilledButton.icon(
              onPressed: () => context.push('/pairing'),
              icon: const Icon(CupertinoIcons.qrcode_viewfinder, size: 19),
              label: const Text('发现或配对电脑'),
            ),
          ),

          if (manager.statusMessage != null) ...[
            const SizedBox(height: 12),
            Center(
              child: Text(
                manager.statusMessage!,
                style: TextStyle(fontSize: 12, color: p.textTertiary),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

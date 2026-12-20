import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../data/host_manager.dart';
import '../../data/sunbeam_host_client.dart';
import '../../theme/sunbeam_colors.dart';
import '../../utils/haptics.dart';
import '../../widgets/common/paper_grid_backdrop.dart';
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
  final _composerKey = GlobalKey<VoiceComposerBarState>();

  _WorkspaceMode _mode = _WorkspaceMode.desktop;
  bool _manualPadOpen = false;
  bool _phoneInputActive = false;
  bool _fullscreen = false;
  int? _activePtyId;

  void _dismissKeyboard() {
    FocusManager.instance.primaryFocus?.unfocus();
  }

  /// 复刻 Sharkode `PairView.devices` 设备选择暖纸 Sheet
  Future<void> _openDeviceSheet(HostManager manager) async {
    _dismissKeyboard();
    SunbeamHaptics.selection();
    final p = context.sb;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: p.bgBase,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        ),
        padding: EdgeInsets.fromLTRB(
          16,
          10,
          16,
          MediaQuery.of(ctx).padding.bottom + 18,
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
                Text(
                  '我的电脑',
                  style: TextStyle(
                    color: p.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                Text(
                  '${manager.hosts.length} 台',
                  style: TextStyle(color: p.textTertiary, fontSize: 13),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (manager.hosts.isNotEmpty)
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
                          indent: 46,
                          color: p.borderLight,
                        ),
                      _DeviceRow(
                        name: manager.hosts[i].displayName,
                        subtitle: [
                          if (manager.hosts[i].lanIps.isNotEmpty)
                            manager.hosts[i].lanIps.first,
                          if (manager.hosts[i].tailscaleIp != null)
                            'TS ${manager.hosts[i].tailscaleIp}',
                        ].join(' · '),
                        active: manager.activeProfile?.hostId ==
                            manager.hosts[i].hostId,
                        onSelect: () {
                          SunbeamHaptics.selection();
                          Navigator.of(ctx).pop();
                          unawaited(manager.connectHost(manager.hosts[i]));
                        },
                        onDelete: () async {
                          await manager.removeHost(manager.hosts[i].hostId);
                          if (ctx.mounted) Navigator.of(ctx).pop();
                        },
                      ),
                    ],
                  ],
                ),
              ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: SunbeamColors.lacquer,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(25),
                  ),
                ),
                onPressed: () {
                  Navigator.of(ctx).pop();
                  context.push('/pairing');
                },
                icon: const Icon(CupertinoIcons.qrcode_viewfinder, size: 19),
                label: const Text('扫描绑定码'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 复刻 Sharkode `WindowPicker` 带搜索框的暖纸窗口选择器 Sheet
  Future<void> _openWindowSheet(SunbeamHostClient client) async {
    _dismissKeyboard();
    SunbeamHaptics.selection();
    client.refreshWindows();
    final p = context.sb;
    String query = '';

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AnimatedBuilder(
          animation: client,
          builder: (ctx, _) {
            final filtered = client.windows.where((w) {
              if (query.trim().isEmpty) return true;
              final q = query.trim().toLowerCase();
              return w.title.toLowerCase().contains(q) ||
                  w.processName.toLowerCase().contains(q);
            }).toList(growable: false);

            return Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.82,
              ),
              decoration: BoxDecoration(
                color: p.bgBase,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(22)),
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
                        '选择窗口',
                        style: TextStyle(
                          color: p.textPrimary,
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(34, 34),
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
                  CupertinoSearchTextField(
                    placeholder: '搜索窗口或应用名',
                    onChanged: (v) => setModalState(() => query = v),
                  ),
                  const SizedBox(height: 12),
                  Flexible(
                    child: Container(
                      decoration: BoxDecoration(
                        color: p.bgSurface,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: ListView.separated(
                        shrinkWrap: true,
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => Divider(
                          height: 0.5,
                          indent: 46,
                          color: p.borderLight,
                        ),
                        itemBuilder: (_, i) {
                          final win = filtered[i];
                          final selected = win.id == client.activeTarget;
                          return InkWell(
                            onTap: () {
                              _dismissKeyboard();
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
                                    size: 20,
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
                                              ? '查看主屏幕（全桌面）'
                                              : win.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 14.5,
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
                                              fontSize: 11.5,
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
            );
          },
        ),
      ),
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

  void _openHistory() {
    unawaited(
      showDraftHistorySheet(
        context,
        onPick: (text) {
          _composerKey.currentState?.setDraftFromHistory(text);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.sb;
    final manager = context.watch<HostManager>();
    final client = manager.client;
    final keyboardOpen = MediaQuery.of(context).viewInsets.bottom > 0;

    if (client == null) {
      return _SharkodeHomeScaffold(
        manager: manager,
        onOpenDevices: () => unawaited(_openDeviceSheet(manager)),
        onOpenHistory: _openHistory,
      );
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

        final hideTopChrome =
            _fullscreen || (_phoneInputActive && keyboardOpen);

        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: _dismissKeyboard,
          child: Scaffold(
            backgroundColor: p.bgBase,
            body: Column(
              children: [
                // 顶部双行导航区（完全复刻 Sharkode RemoteDesktopView）
                if (!hideTopChrome)
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      20,
                      MediaQuery.of(context).padding.top + 6,
                      12,
                      10,
                    ),
                    child: Column(
                      children: [
                        // 第一行：品牌标 + 右侧纯图标组
                        Row(
                          children: [
                            const SunbeamBrandHeader(),
                            const Spacer(),
                            if (_mode == _WorkspaceMode.desktop)
                              _TopIconBtn(
                                icon: CupertinoIcons.keyboard,
                                active: _manualPadOpen,
                                onTap: () {
                                  _dismissKeyboard();
                                  SunbeamHaptics.selection();
                                  setState(() {
                                    _manualPadOpen = !_manualPadOpen;
                                    if (_manualPadOpen) {
                                      _phoneInputActive = false;
                                    }
                                  });
                                },
                              ),
                            _TopIconBtn(
                              icon: _mode == _WorkspaceMode.desktop
                                  ? CupertinoIcons
                                      .chevron_left_slash_chevron_right
                                  : CupertinoIcons.macwindow,
                              active: _mode == _WorkspaceMode.terminal,
                              onTap: () {
                                _dismissKeyboard();
                                SunbeamHaptics.selection();
                                setState(() {
                                  _mode = _mode == _WorkspaceMode.desktop
                                      ? _WorkspaceMode.terminal
                                      : _WorkspaceMode.desktop;
                                });
                              },
                            ),
                            _TopIconBtn(
                              icon: CupertinoIcons.clock,
                              onTap: _openHistory,
                            ),
                            _TopIconBtn(
                              icon: CupertinoIcons.qrcode_viewfinder,
                              onTap: () {
                                _dismissKeyboard();
                                context.push('/pairing');
                              },
                            ),
                            _TopIconBtn(
                              icon: CupertinoIcons.gear,
                              onTap: () {
                                _dismissKeyboard();
                                context.push('/settings');
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),

                        // 第二行：左描边胶囊（窗口选择器）+ 右浅灰胶囊（设备选择器）
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: Row(
                            children: [
                              // 左：描边胶囊窗口选择器（高 34pt，#1B1B1B@18% 0.75pt）
                              Expanded(
                                child: GestureDetector(
                                  onTap: _mode == _WorkspaceMode.desktop
                                      ? () => unawaited(_openWindowSheet(client))
                                      : null,
                                  child: Container(
                                    height: 34,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(17),
                                      border: Border.all(
                                        color: p.pillStroke,
                                        width: 0.75,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          _mode == _WorkspaceMode.desktop
                                              ? CupertinoIcons.macwindow
                                              : CupertinoIcons
                                                  .chevron_left_slash_chevron_right,
                                          size: 16,
                                          color: p.textPrimary,
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            _mode == _WorkspaceMode.desktop
                                                ? _activeWindowLabel(client)
                                                : '原生终端',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w500,
                                              color: p.textPrimary,
                                            ),
                                          ),
                                        ),
                                        if (_mode == _WorkspaceMode.desktop)
                                          Icon(
                                            CupertinoIcons
                                                .chevron_up_chevron_down,
                                            size: 12,
                                            color: p.textSecondary,
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),

                              // 右：浅灰填充胶囊设备选择器（高 34pt，#000@4.5%）
                              GestureDetector(
                                onTap: () => unawaited(_openDeviceSheet(manager)),
                                child: Container(
                                  height: 34,
                                  constraints:
                                      const BoxConstraints(maxWidth: 165),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: p.pillFill,
                                    borderRadius: BorderRadius.circular(17),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 7,
                                        height: 7,
                                        decoration: BoxDecoration(
                                          color: badgeColor,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Flexible(
                                        child: Text(
                                          client.profile.displayName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w500,
                                            color: p.textPrimary,
                                          ),
                                        ),
                                      ),
                                      if (rtt != null && client.isConnected) ...[
                                        const SizedBox(width: 4),
                                        Text(
                                          '$routeLabel ${rtt}ms',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            color: p.textTertiary,
                                          ),
                                        ),
                                      ],
                                      const SizedBox(width: 3),
                                      Icon(
                                        CupertinoIcons.chevron_down,
                                        size: 11,
                                        color: p.textSecondary,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                if (client.lastError != null &&
                    !client.isConnected &&
                    !_fullscreen)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: SunbeamColors.dangerRed.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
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
                          minimumSize: const Size(0, 24),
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

                // 中间主舞台（视窗 + 40pt 拖拽把柄 + 微网格/触摸板，或原生终端）
                Expanded(
                  child: _mode == _WorkspaceMode.desktop
                      ? DesktopViewport(
                          client: client,
                          manualPadOpen: _manualPadOpen,
                          fullscreen: _fullscreen,
                          onToggleManualPad: () {
                            _dismissKeyboard();
                            setState(() {
                              _manualPadOpen = !_manualPadOpen;
                              if (_manualPadOpen) _phoneInputActive = false;
                            });
                          },
                          onToggleFullscreen: () {
                            _dismissKeyboard();
                            setState(() => _fullscreen = !_fullscreen);
                          },
                          onOpenPhoneInput: () {
                            setState(() {
                              _manualPadOpen = false;
                              _phoneInputActive = !_phoneInputActive;
                            });
                          },
                        )
                      : TerminalWorkspace(
                          client: client,
                          onActiveSessionChanged: (id) => _activePtyId = id,
                        ),
                ),

                // 底部对讲胶囊 / 尖尾草稿气泡 / 贴键盘输入条（触摸板展开或全屏时自动隐藏）
                if (!_fullscreen && (!_manualPadOpen || _phoneInputActive))
                  VoiceComposerBar(
                    key: _composerKey,
                    targetHint: _mode == _WorkspaceMode.desktop
                        ? '输入或按住说话，发送到当前窗口…'
                        : '输入或按住说话，发送到当前终端…',
                    phoneInputActive: _phoneInputActive,
                    onClosePhoneInput: () {
                      setState(() => _phoneInputActive = false);
                    },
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
          ),
        );
      },
    );
  }
}

class _TopIconBtn extends StatelessWidget {
  final IconData icon;
  final bool active;
  final VoidCallback onTap;

  const _TopIconBtn({
    required this.icon,
    this.active = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.sb;
    return CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: const Size(38, 38),
      onPressed: onTap,
      child: Container(
        width: 32,
        height: 32,
        decoration: active
            ? BoxDecoration(
                color: p.accent,
                shape: BoxShape.circle,
              )
            : null,
        child: Icon(
          icon,
          size: 19,
          color: active ? p.accentForeground : p.textPrimary,
        ),
      ),
    );
  }
}

class _DeviceRow extends StatelessWidget {
  final String name;
  final String subtitle;
  final bool active;
  final VoidCallback onSelect;
  final VoidCallback onDelete;

  const _DeviceRow({
    required this.name,
    required this.subtitle,
    required this.active,
    required this.onSelect,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.sb;
    return InkWell(
      onTap: onSelect,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: active ? SunbeamColors.onlineGreen : p.textTertiary,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                      if (active) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: p.pillStroke,
                              width: 0.75,
                            ),
                          ),
                          child: Text(
                            '当前',
                            style: TextStyle(
                              fontSize: 10.5,
                              color: p.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (subtitle.isNotEmpty)
                    Text(
                      subtitle,
                      style: TextStyle(fontSize: 12, color: p.textTertiary),
                    ),
                ],
              ),
            ),
            CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(32, 32),
              onPressed: onDelete,
              child: const Icon(
                CupertinoIcons.trash,
                size: 16,
                color: SunbeamColors.dangerRed,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 复刻 Sharkode 未连接首页：暖纸微网格背景 + 顶栏双行 + 左下角大标题与漆黑 50pt 主胶囊按钮
class _SharkodeHomeScaffold extends StatelessWidget {
  final HostManager manager;
  final VoidCallback onOpenDevices;
  final VoidCallback onOpenHistory;

  const _SharkodeHomeScaffold({
    required this.manager,
    required this.onOpenDevices,
    required this.onOpenHistory,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.sb;
    return Scaffold(
      backgroundColor: p.bgBase,
      body: Stack(
        children: [
          const Positioned.fill(child: PaperGridBackdrop()),
          SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 顶部双行导航
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 6, 12, 8),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          const SunbeamBrandHeader(),
                          const Spacer(),
                          _TopIconBtn(
                            icon: CupertinoIcons.clock,
                            onTap: onOpenHistory,
                          ),
                          _TopIconBtn(
                            icon: CupertinoIcons.qrcode_viewfinder,
                            onTap: () => context.push('/pairing'),
                          ),
                          _TopIconBtn(
                            icon: CupertinoIcons.gear,
                            onTap: () => context.push('/settings'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          const Spacer(),
                          GestureDetector(
                            onTap: manager.hosts.isNotEmpty
                                ? onOpenDevices
                                : () => context.push('/pairing'),
                            child: Container(
                              height: 34,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 12),
                              decoration: BoxDecoration(
                                color: p.pillFill,
                                borderRadius: BorderRadius.circular(17),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    CupertinoIcons.desktopcomputer,
                                    size: 15,
                                    color: p.textPrimary,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    manager.hosts.isNotEmpty
                                        ? '${manager.hosts.length} 台电脑'
                                        : '绑定电脑',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                const Spacer(),

                // 左下角焦点文案 + 漆黑 50pt 主胶囊按钮
                Padding(
                  padding: const EdgeInsets.fromLTRB(28, 0, 28, 34),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SunbeamBrandMark(size: 52),
                      const SizedBox(height: 20),
                      Text(
                        manager.hosts.isEmpty ? '绑定你的电脑' : '随时掌控桌面',
                        style: TextStyle(
                          fontSize: 32,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.6,
                          color: p.textPrimary,
                          height: 1.15,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '局域网 / Tailscale 无服务器直连 · 语音先审后发',
                        style: TextStyle(
                          fontSize: 14,
                          color: p.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 24),
                      if (manager.hosts.isNotEmpty) ...[
                        for (final h in manager.hosts)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: SizedBox(
                              width: double.infinity,
                              height: 50,
                              child: FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: SunbeamColors.lacquer,
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(25),
                                  ),
                                ),
                                onPressed: () =>
                                    unawaited(manager.connectHost(h)),
                                icon: const Icon(
                                  CupertinoIcons.desktopcomputer,
                                  size: 18,
                                ),
                                label: Text('直连 ${h.displayName}'),
                              ),
                            ),
                          ),
                      ] else
                        SizedBox(
                          width: double.infinity,
                          height: 50,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: SunbeamColors.lacquer,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(25),
                              ),
                            ),
                            onPressed: () => context.push('/pairing'),
                            icon: const Icon(
                              CupertinoIcons.qrcode_viewfinder,
                              size: 19,
                            ),
                            label: const Text('扫描绑定码'),
                          ),
                        ),
                      if (manager.statusMessage != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          manager.statusMessage!,
                          style: TextStyle(
                            fontSize: 12,
                            color: p.textTertiary,
                          ),
                        ),
                      ],
                    ],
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

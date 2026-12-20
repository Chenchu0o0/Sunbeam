import 'dart:async';
import 'dart:ui';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../data/sunbeam_host_client.dart';
import '../../theme/sunbeam_colors.dart';
import '../../utils/haptics.dart';

/// Sharkode 风格桌面视窗：
/// - 完整纵向沉浸画面 + 单击涟漪反馈 / 长按右键 / 双击放大还原 / 双指捏合缩放
/// - 右下角可折叠毛玻璃悬浮工具胶囊
/// - 虚拟触摸板模式支持上下分屏可拖拽分隔条（单指移光标、轻点左键、双指右键/滚轮、拖拽锁定）
class DesktopViewport extends StatefulWidget {
  final SunbeamHostClient client;

  const DesktopViewport({super.key, required this.client});

  @override
  State<DesktopViewport> createState() => _DesktopViewportState();
}

class _DesktopViewportState extends State<DesktopViewport> {
  bool _touchpadMode = false;
  bool _showHotkeys = false;
  bool _toolsExpanded = true;
  bool _dragLocked = false;
  double _touchpadHeight = 190;
  BoxFit _fitMode = BoxFit.contain;

  Offset? _tapRipplePos;
  Timer? _rippleTimer;

  final _transformController = TransformationController();
  Offset? _doubleTapLocalPos;

  @override
  void dispose() {
    _rippleTimer?.cancel();
    _transformController.dispose();
    super.dispose();
  }

  void _sendShortcut(int vk, {List<String> modifiers = const []}) {
    SunbeamHaptics.selection();
    widget.client.sendKey(vk: vk, modifiers: modifiers);
  }

  void _showTapRipple(Offset pos) {
    _rippleTimer?.cancel();
    setState(() => _tapRipplePos = pos);
    _rippleTimer = Timer(const Duration(milliseconds: 260), () {
      if (mounted) setState(() => _tapRipplePos = null);
    });
  }

  void _handleDoubleTap() {
    final currentScale = _transformController.value.getMaxScaleOnAxis();
    if (currentScale > 1.2) {
      _transformController.value = Matrix4.identity();
    } else {
      final pos = _doubleTapLocalPos ?? Offset.zero;
      const zoom = 2.2;
      _transformController.value = Matrix4.identity()
        ..translateByDouble(-pos.dx * (zoom - 1), -pos.dy * (zoom - 1), 0, 1)
        ..scaleByDouble(zoom, zoom, 1, 1);
    }
    SunbeamHaptics.selection();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.sb;
    final client = widget.client;
    final frame = client.latestFrame;
    final cursor = client.cursorPos;

    return Column(
      children: [
        // 沉浸式全高实时视窗画布
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(
                child: Container(
                  color: Colors.black,
                  child: frame == null
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const CupertinoActivityIndicator(
                                color: Colors.white70,
                                radius: 12,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                '正在等待桌面画面…',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.65),
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        )
                      : InteractiveViewer(
                          transformationController: _transformController,
                          maxScale: 6.0,
                          minScale: 1.0,
                          child: Center(
                            child: LayoutBuilder(
                              builder: (ctx, constraints) {
                                final w = constraints.maxWidth;
                                final h = constraints.maxHeight;
                                return GestureDetector(
                                  onDoubleTapDown: (d) =>
                                      _doubleTapLocalPos = d.localPosition,
                                  onDoubleTap: _handleDoubleTap,
                                  onTapUp: _touchpadMode
                                      ? null
                                      : (details) {
                                          final nx = (details.localPosition.dx /
                                                  w)
                                              .clamp(0.0, 1.0);
                                          final ny = (details.localPosition.dy /
                                                  h)
                                              .clamp(0.0, 1.0);
                                          SunbeamHaptics.light();
                                          _showTapRipple(details.localPosition);
                                          client.sendMouse(
                                            kind: 'click',
                                            nx: nx,
                                            ny: ny,
                                            button: 'left',
                                          );
                                        },
                                  onLongPressStart: _touchpadMode
                                      ? null
                                      : (details) {
                                          final nx = (details.localPosition.dx /
                                                  w)
                                              .clamp(0.0, 1.0);
                                          final ny = (details.localPosition.dy /
                                                  h)
                                              .clamp(0.0, 1.0);
                                          SunbeamHaptics.medium();
                                          _showTapRipple(details.localPosition);
                                          client.sendMouse(
                                            kind: 'click',
                                            nx: nx,
                                            ny: ny,
                                            button: 'right',
                                          );
                                        },
                                  child: Stack(
                                    alignment: Alignment.center,
                                    children: [
                                      Image.memory(
                                        frame,
                                        gaplessPlayback: true,
                                        fit: _fitMode,
                                      ),
                                      if (cursor != null && _touchpadMode)
                                        Positioned(
                                          left: (cursor.nx * w)
                                              .clamp(0, (w - 12).clamp(0, w)),
                                          top: (cursor.ny * h)
                                              .clamp(0, (h - 12).clamp(0, h)),
                                          child: IgnorePointer(
                                            child: Container(
                                              width: 12,
                                              height: 12,
                                              decoration: BoxDecoration(
                                                color: Colors.white,
                                                shape: BoxShape.circle,
                                                border: Border.all(
                                                  color: Colors.black,
                                                  width: 2,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      if (_tapRipplePos != null)
                                        Positioned(
                                          left: _tapRipplePos!.dx - 16,
                                          top: _tapRipplePos!.dy - 16,
                                          child: IgnorePointer(
                                            child: Container(
                                              width: 32,
                                              height: 32,
                                              decoration: BoxDecoration(
                                                shape: BoxShape.circle,
                                                border: Border.all(
                                                  color: Colors.white
                                                      .withValues(alpha: 0.9),
                                                  width: 2,
                                                ),
                                                color: Colors.white
                                                    .withValues(alpha: 0.16),
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                ),
              ),

              // 右下角半透明毛玻璃悬浮工具胶囊
              Positioned(
                right: 12,
                bottom: 12,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(22),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.62),
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.16),
                          width: 0.6,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_toolsExpanded) ...[
                            _FloatIconBtn(
                              icon: CupertinoIcons.hand_draw,
                              active: _touchpadMode,
                              tooltip: '虚拟触摸板',
                              onTap: () {
                                SunbeamHaptics.selection();
                                setState(() {
                                  _touchpadMode = !_touchpadMode;
                                  if (!_touchpadMode && _dragLocked) {
                                    _dragLocked = false;
                                    client.sendMouse(
                                      kind: 'up',
                                      button: 'left',
                                    );
                                  }
                                });
                              },
                            ),
                            _FloatIconBtn(
                              icon: CupertinoIcons.keyboard,
                              active: _showHotkeys,
                              tooltip: '快捷键',
                              onTap: () {
                                SunbeamHaptics.selection();
                                setState(() => _showHotkeys = !_showHotkeys);
                              },
                            ),
                            _FloatIconBtn(
                              icon: _fitMode == BoxFit.contain
                                  ? CupertinoIcons.arrow_up_left_arrow_down_right
                                  : CupertinoIcons.arrow_down_right_arrow_up_left,
                              active: _fitMode == BoxFit.cover,
                              tooltip: '适应/填充',
                              onTap: () {
                                SunbeamHaptics.selection();
                                setState(() {
                                  _fitMode = _fitMode == BoxFit.contain
                                      ? BoxFit.cover
                                      : BoxFit.contain;
                                });
                              },
                            ),
                            _FloatIconBtn(
                              icon: CupertinoIcons.refresh,
                              active: false,
                              tooltip: '刷新画面',
                              onTap: () {
                                SunbeamHaptics.selection();
                                client.refreshWindows();
                                client.startCapture(client.activeTarget);
                              },
                            ),
                          ],
                          _FloatIconBtn(
                            icon: _toolsExpanded
                                ? CupertinoIcons.chevron_right
                                : CupertinoIcons.ellipsis,
                            active: false,
                            tooltip: _toolsExpanded ? '收起工具' : '展开工具',
                            onTap: () {
                              SunbeamHaptics.selection();
                              setState(() => _toolsExpanded = !_toolsExpanded);
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),

        // 上下分屏可拖拽分隔条 + 虚拟触摸板
        if (_touchpadMode) ...[
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragUpdate: (d) {
              setState(() {
                _touchpadHeight =
                    (_touchpadHeight - d.delta.dy).clamp(120.0, 360.0);
              });
            },
            child: Container(
              height: 16,
              width: double.infinity,
              color: p.bgSurface,
              alignment: Alignment.center,
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: p.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
          _SplitVirtualTouchpad(
            height: _touchpadHeight,
            dragLocked: _dragLocked,
            onMoveRel: (dx, dy) =>
                client.sendMouse(kind: 'move_rel', dx: dx, dy: dy),
            onClick: (btn) {
              SunbeamHaptics.light();
              client.sendMouse(kind: 'click', button: btn);
            },
            onScroll: (delta) =>
                client.sendMouse(kind: 'wheel', delta: delta),
            onToggleDrag: () {
              SunbeamHaptics.medium();
              setState(() => _dragLocked = !_dragLocked);
              client.sendMouse(
                kind: _dragLocked ? 'down' : 'up',
                button: 'left',
              );
            },
          ),
        ],

        // iOS 键帽风格悬浮快捷键条
        if (_showHotkeys)
          Container(
            height: 44,
            decoration: BoxDecoration(
              color: p.bgBase,
              border: Border(top: BorderSide(color: p.borderLight, width: 0.5)),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                _KeycapChip('Esc', () => _sendShortcut(0x1B)),
                _KeycapChip('Tab', () => _sendShortcut(0x09)),
                _KeycapChip('Enter', () => _sendShortcut(0x0D)),
                _KeycapChip('⌫', () => _sendShortcut(0x08)),
                _KeycapChip(
                  'Ctrl+C',
                  () => _sendShortcut(0x43, modifiers: const ['ctrl']),
                ),
                _KeycapChip(
                  'Ctrl+V',
                  () => _sendShortcut(0x56, modifiers: const ['ctrl']),
                ),
                _KeycapChip(
                  'Ctrl+Z',
                  () => _sendShortcut(0x5A, modifiers: const ['ctrl']),
                ),
                _KeycapChip('↑', () => _sendShortcut(0x26)),
                _KeycapChip('↓', () => _sendShortcut(0x28)),
                _KeycapChip('←', () => _sendShortcut(0x25)),
                _KeycapChip('→', () => _sendShortcut(0x27)),
              ],
            ),
          ),
      ],
    );
  }
}

class _FloatIconBtn extends StatelessWidget {
  final IconData icon;
  final bool active;
  final String tooltip;
  final VoidCallback onTap;

  const _FloatIconBtn({
    required this.icon,
    required this.active,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: active ? Colors.white : Colors.transparent,
            shape: BoxShape.circle,
          ),
          child: Icon(
            icon,
            size: 17,
            color: active ? Colors.black : Colors.white,
          ),
        ),
      ),
    );
  }
}

class _KeycapChip extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _KeycapChip(this.label, this.onTap);

  @override
  Widget build(BuildContext context) {
    final p = context.sb;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: p.bgSurface,
            borderRadius: BorderRadius.circular(8),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: p.isDark ? 0.35 : 0.12),
                offset: const Offset(0, 1),
                blurRadius: 0,
              ),
            ],
          ),
          child: Text(
            label,
            style: TextStyle(
              color: p.textPrimary,
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

class _SplitVirtualTouchpad extends StatefulWidget {
  final double height;
  final bool dragLocked;
  final void Function(double dx, double dy) onMoveRel;
  final void Function(String button) onClick;
  final void Function(int delta) onScroll;
  final VoidCallback onToggleDrag;

  const _SplitVirtualTouchpad({
    required this.height,
    required this.dragLocked,
    required this.onMoveRel,
    required this.onClick,
    required this.onScroll,
    required this.onToggleDrag,
  });

  @override
  State<_SplitVirtualTouchpad> createState() => _SplitVirtualTouchpadState();
}

class _SplitVirtualTouchpadState extends State<_SplitVirtualTouchpad> {
  int _pointerCount = 0;
  Offset? _lastFocalPoint;

  @override
  Widget build(BuildContext context) {
    final p = context.sb;
    return Container(
      height: widget.height,
      color: p.bgSurface,
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Column(
        children: [
          Expanded(
            child: Listener(
              onPointerDown: (_) => setState(() => _pointerCount++),
              onPointerUp: (_) =>
                  setState(() => _pointerCount = (_pointerCount - 1).clamp(0, 10)),
              onPointerCancel: (_) => setState(() => _pointerCount = 0),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () =>
                    widget.onClick(_pointerCount >= 2 ? 'right' : 'left'),
                onScaleStart: (d) => _lastFocalPoint = d.focalPoint,
                onScaleUpdate: (d) {
                  final prev = _lastFocalPoint;
                  _lastFocalPoint = d.focalPoint;
                  if (prev == null) return;
                  final delta = d.focalPoint - prev;
                  if (d.pointerCount >= 2) {
                    widget.onScroll((-delta.dy * 4).round());
                  } else {
                    widget.onMoveRel(delta.dx * 1.9, delta.dy * 1.9);
                  }
                },
                onScaleEnd: (_) => _lastFocalPoint = null,
                child: Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: p.bgBase,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: widget.dragLocked
                          ? SunbeamColors.onlineGreen
                          : p.borderLight,
                      width: widget.dragLocked ? 1.2 : 0.6,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    widget.dragLocked
                        ? '拖拽锁定中 · 单指拖动 · 再次点击解除'
                        : '单指移光标 · 轻点左键 · 双指滚动',
                    style: TextStyle(
                      fontSize: 12,
                      color: widget.dragLocked
                          ? SunbeamColors.onlineGreen
                          : p.textTertiary,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _PadButton(
                  label: '左键',
                  onTap: () => widget.onClick('left'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _PadButton(
                  label: widget.dragLocked ? '释放拖拽' : '拖拽锁定',
                  active: widget.dragLocked,
                  onTap: widget.onToggleDrag,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _PadButton(
                  label: '右键',
                  onTap: () => widget.onClick('right'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PadButton extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _PadButton({
    required this.label,
    this.active = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.sb;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? p.accent : p.bgBase,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: active ? p.accentForeground : p.textPrimary,
          ),
        ),
      ),
    );
  }
}

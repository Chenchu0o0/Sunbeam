import 'dart:async';
import 'dart:ui';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../data/sunbeam_host_client.dart';
import '../../theme/sunbeam_colors.dart';
import '../../utils/haptics.dart';
import '../common/paper_grid_backdrop.dart';

/// 1:1 复刻 Sharkode 视窗舞台 + 40pt 拖拽把柄 + 下方 `PaperGridBackdrop` / `ManualGlassPad`
class DesktopViewport extends StatefulWidget {
  final SunbeamHostClient client;
  final bool manualPadOpen;
  final bool fullscreen;
  final VoidCallback onToggleManualPad;
  final VoidCallback onToggleFullscreen;
  final VoidCallback onOpenPhoneInput;

  const DesktopViewport({
    super.key,
    required this.client,
    required this.manualPadOpen,
    required this.fullscreen,
    required this.onToggleManualPad,
    required this.onToggleFullscreen,
    required this.onOpenPhoneInput,
  });

  @override
  State<DesktopViewport> createState() => _DesktopViewportState();
}

class _DesktopViewportState extends State<DesktopViewport> {
  double _viewportRatio = 0.56; // 可由 40pt 拖柄无级调节的视窗占比
  bool _dragLocked = false;
  Offset? _tapRipplePos;
  Timer? _rippleTimer;

  final _transformController = TransformationController();
  Offset? _doubleTapLocalPos;
  double _wheelAccum = 0;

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
    _rippleTimer = Timer(const Duration(milliseconds: 220), () {
      if (mounted) setState(() => _tapRipplePos = null);
    });
  }

  void _handleDoubleTap() {
    if (MediaQuery.of(context).viewInsets.bottom > 0) {
      FocusManager.instance.primaryFocus?.unfocus();
      return;
    }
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

  Widget _buildCanvas(BuildContext context, {required bool fullscreen}) {
    final client = widget.client;
    final frame = client.latestFrame;
    final cursor = client.cursorPos;

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: fullscreen ? 0 : 12),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(fullscreen ? 0 : 10),
        child: Container(
          color: Colors.black,
          width: double.infinity,
          height: double.infinity,
          child: frame == null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CupertinoActivityIndicator(
                        color: Colors.white70,
                        radius: 11,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '正在等待画面…',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.6),
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                )
              : InteractiveViewer(
                  transformationController: _transformController,
                  maxScale: 4.0,
                  minScale: 1.0,
                  panEnabled:
                      _transformController.value.getMaxScaleOnAxis() > 1.05,
                  child: Center(
                    child: LayoutBuilder(
                      builder: (ctx, constraints) {
                        final w = constraints.maxWidth;
                        final h = constraints.maxHeight;
                        return GestureDetector(
                          onDoubleTapDown: (d) =>
                              _doubleTapLocalPos = d.localPosition,
                          onDoubleTap: _handleDoubleTap,
                          onTapUp: (details) {
                            // 键盘展开时优先收起键盘，绝不误触电脑点击
                            if (MediaQuery.of(context).viewInsets.bottom > 0) {
                              FocusManager.instance.primaryFocus?.unfocus();
                              return;
                            }
                            if (widget.manualPadOpen) return;
                            final nx =
                                (details.localPosition.dx / w).clamp(0.0, 1.0);
                            final ny =
                                (details.localPosition.dy / h).clamp(0.0, 1.0);
                            SunbeamHaptics.light();
                            _showTapRipple(details.localPosition);
                            client.sendMouse(
                              kind: 'click',
                              nx: nx,
                              ny: ny,
                              button: 'left',
                            );
                          },
                          onLongPressStart: (details) {
                            if (MediaQuery.of(context).viewInsets.bottom > 0) {
                              FocusManager.instance.primaryFocus?.unfocus();
                              return;
                            }
                            if (widget.manualPadOpen) return;
                            final nx =
                                (details.localPosition.dx / w).clamp(0.0, 1.0);
                            final ny =
                                (details.localPosition.dy / h).clamp(0.0, 1.0);
                            SunbeamHaptics.medium();
                            _showTapRipple(details.localPosition);
                            client.sendMouse(
                              kind: 'click',
                              nx: nx,
                              ny: ny,
                              button: 'right',
                            );
                          },
                          onVerticalDragUpdate:
                              widget.manualPadOpen ? null : (details) {
                            if (_transformController.value
                                    .getMaxScaleOnAxis() >
                                1.05) {
                              return;
                            }
                            _wheelAccum += details.delta.dy;
                            if (_wheelAccum.abs() >= 14) {
                              final delta = (-_wheelAccum * 3.2).round();
                              _wheelAccum = 0;
                              client.sendMouse(kind: 'wheel', delta: delta);
                            }
                          },
                          onVerticalDragEnd: (_) => _wheelAccum = 0,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Image.memory(
                                frame,
                                gaplessPlayback: true,
                                fit: BoxFit.contain,
                              ),
                              if (cursor != null && widget.manualPadOpen)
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
                              // Sharkode 同款 26x26 白边黑心点击涟漪
                              if (_tapRipplePos != null)
                                Positioned(
                                  left: _tapRipplePos!.dx - 13,
                                  top: _tapRipplePos!.dy - 13,
                                  child: IgnorePointer(
                                    child: Container(
                                      width: 26,
                                      height: 26,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: Colors.black
                                            .withValues(alpha: 0.45),
                                        border: Border.all(
                                          color: Colors.white,
                                          width: 2,
                                        ),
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
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.sb;

    // 全屏模式：画面铺满，右下角 48×48 圆形毛玻璃浮钮组
    if (widget.fullscreen) {
      return Stack(
        children: [
          Positioned.fill(child: _buildCanvas(context, fullscreen: true)),
          Positioned(
            right: 14,
            bottom: MediaQuery.of(context).padding.bottom + 14,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _GlassCircleButton(
                  icon: CupertinoIcons.keyboard,
                  active: widget.manualPadOpen,
                  onTap: widget.onToggleManualPad,
                ),
                const SizedBox(height: 10),
                _GlassCircleButton(
                  icon: CupertinoIcons.arrow_down_right_arrow_up_left,
                  active: false,
                  onTap: widget.onToggleFullscreen,
                ),
              ],
            ),
          ),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final totalH = constraints.maxHeight;
        final keyboardOpen = MediaQuery.of(context).viewInsets.bottom > 0;
        final minCanvasH = 150.0;
        final handleH = 40.0;
        final maxCanvasH = (totalH - handleH - (widget.manualPadOpen ? 200 : 16))
            .clamp(minCanvasH, totalH);
        final canvasH = keyboardOpen
            ? (totalH - handleH).clamp(minCanvasH, totalH)
            : (totalH * _viewportRatio).clamp(minCanvasH, maxCanvasH);

        return Column(
          children: [
            // 中间视窗画布
            SizedBox(
              height: canvasH,
              child: _buildCanvas(context, fullscreen: false),
            ),

            // 40pt 拖拽把柄与快捷操作条
            SizedBox(
              height: handleH,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // 居中可上下拖动把柄
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onVerticalDragUpdate: (d) {
                        if (totalH <= 0) return;
                        setState(() {
                          _viewportRatio =
                              (_viewportRatio + d.delta.dy / totalH)
                                  .clamp(0.26, 0.86);
                        });
                      },
                      child: SizedBox(
                        width: 110,
                        height: handleH,
                        child: Center(
                          child: Container(
                            width: 44,
                            height: 4,
                            decoration: BoxDecoration(
                              color: p.textPrimary.withValues(alpha: 0.42),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      ),
                    ),

                    // 左右快捷控件
                    Row(
                      children: [
                        CupertinoButton(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(34, 34),
                          onPressed: () {
                            SunbeamHaptics.selection();
                            widget.onOpenPhoneInput();
                          },
                          child: Icon(
                            CupertinoIcons.keyboard,
                            size: 18,
                            color: p.textSecondary,
                          ),
                        ),
                        CupertinoButton(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(34, 34),
                          onPressed: () {
                            SunbeamHaptics.selection();
                            widget.onToggleFullscreen();
                          },
                          child: Icon(
                            CupertinoIcons.arrow_up_left_arrow_down_right,
                            size: 16,
                            color: p.textSecondary,
                          ),
                        ),
                        CupertinoButton(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(34, 34),
                          onPressed: () {
                            SunbeamHaptics.selection();
                            widget.client.refreshWindows();
                            widget.client
                                .startCapture(widget.client.activeTarget);
                          },
                          child: Icon(
                            CupertinoIcons.refresh,
                            size: 16,
                            color: p.textSecondary,
                          ),
                        ),
                        const Spacer(),
                        // 右侧「回到底部」浅灰胶囊
                        GestureDetector(
                          onTap: () {
                            SunbeamHaptics.selection();
                            widget.client
                                .sendMouse(kind: 'wheel', delta: -1400);
                          },
                          child: Container(
                            height: 26,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            decoration: BoxDecoration(
                              color: p.pillFill,
                              borderRadius: BorderRadius.circular(13),
                            ),
                            alignment: Alignment.center,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  CupertinoIcons.arrow_down_to_line,
                                  size: 12,
                                  color: p.textSecondary,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  '回到底部',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w500,
                                    color: p.textSecondary,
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
            ),

            // 把柄下方：PaperGrid 微网格 或 形态 B（ManualGlassPad 触摸板 + 快捷键）
            Expanded(
              child: widget.manualPadOpen
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                      child: _ManualGlassPad(
                        dragLocked: _dragLocked,
                        onShortcut: _sendShortcut,
                        onMoveRel: (dx, dy) => widget.client
                            .sendMouse(kind: 'move_rel', dx: dx, dy: dy),
                        onClick: (btn) {
                          SunbeamHaptics.light();
                          widget.client.sendMouse(kind: 'click', button: btn);
                        },
                        onScroll: (delta) => widget.client
                            .sendMouse(kind: 'wheel', delta: delta),
                        onToggleDrag: () {
                          SunbeamHaptics.medium();
                          setState(() => _dragLocked = !_dragLocked);
                          widget.client.sendMouse(
                            kind: _dragLocked ? 'down' : 'up',
                            button: 'left',
                          );
                        },
                      ),
                    )
                  : const SizedBox.expand(child: PaperGridBackdrop()),
            ),
          ],
        );
      },
    );
  }
}

class _GlassCircleButton extends StatelessWidget {
  final IconData icon;
  final bool active;
  final VoidCallback onTap;

  const _GlassCircleButton({
    required this.icon,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: ClipOval(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: active
                  ? Colors.white
                  : Colors.black.withValues(alpha: 0.56),
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.2),
                width: 0.8,
              ),
            ),
            child: Icon(
              icon,
              size: 20,
              color: active ? Colors.black : Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}

/// 复刻 Sharkode `ManualGlassPad`（圆角 24pt 毛玻璃壳 + 紧凑快捷键 + 圆角 16pt 触摸板）
class _ManualGlassPad extends StatefulWidget {
  final bool dragLocked;
  final void Function(int vk, {List<String> modifiers}) onShortcut;
  final void Function(double dx, double dy) onMoveRel;
  final void Function(String button) onClick;
  final void Function(int delta) onScroll;
  final VoidCallback onToggleDrag;

  const _ManualGlassPad({
    required this.dragLocked,
    required this.onShortcut,
    required this.onMoveRel,
    required this.onClick,
    required this.onScroll,
    required this.onToggleDrag,
  });

  @override
  State<_ManualGlassPad> createState() => _ManualGlassPadState();
}

class _ManualGlassPadState extends State<_ManualGlassPad> {
  int _pointerCount = 0;
  Offset? _lastFocal;

  @override
  Widget build(BuildContext context) {
    final p = context.sb;
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: p.bgSurface.withValues(alpha: 0.82),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: p.pillStroke, width: 0.75),
          ),
          child: Column(
            children: [
              // 顶部紧凑快捷键行
              SizedBox(
                height: 36,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    _MiniKey('Esc', () => widget.onShortcut(0x1B)),
                    _MiniKey('Tab', () => widget.onShortcut(0x09)),
                    _MiniKey('Enter', () => widget.onShortcut(0x0D)),
                    _MiniKey('⌫', () => widget.onShortcut(0x08)),
                    _MiniKey(
                      'Ctrl+C',
                      () => widget.onShortcut(0x43, modifiers: const ['ctrl']),
                    ),
                    _MiniKey(
                      'Ctrl+V',
                      () => widget.onShortcut(0x56, modifiers: const ['ctrl']),
                    ),
                    _MiniKey(
                      'Ctrl+Z',
                      () => widget.onShortcut(0x5A, modifiers: const ['ctrl']),
                    ),
                    _MiniKey('↑', () => widget.onShortcut(0x26)),
                    _MiniKey('↓', () => widget.onShortcut(0x28)),
                    _MiniKey('←', () => widget.onShortcut(0x25)),
                    _MiniKey('→', () => widget.onShortcut(0x27)),
                  ],
                ),
              ),
              const SizedBox(height: 8),

              // 圆角 16pt 触摸板
              Expanded(
                child: Listener(
                  onPointerDown: (_) => setState(() => _pointerCount++),
                  onPointerUp: (_) => setState(
                    () => _pointerCount = (_pointerCount - 1).clamp(0, 10),
                  ),
                  onPointerCancel: (_) => setState(() => _pointerCount = 0),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () =>
                        widget.onClick(_pointerCount >= 2 ? 'right' : 'left'),
                    onScaleStart: (d) => _lastFocal = d.focalPoint,
                    onScaleUpdate: (d) {
                      final prev = _lastFocal;
                      _lastFocal = d.focalPoint;
                      if (prev == null) return;
                      final delta = d.focalPoint - prev;
                      if (d.pointerCount >= 2) {
                        widget.onScroll((-delta.dy * 4).round());
                      } else {
                        widget.onMoveRel(delta.dx * 1.9, delta.dy * 1.9);
                      }
                    },
                    onScaleEnd: (_) => _lastFocal = null,
                    child: Container(
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: p.pillFill,
                        borderRadius: BorderRadius.circular(16),
                        border: widget.dragLocked
                            ? Border.all(
                                color: SunbeamColors.onlineGreen,
                                width: 1.2,
                              )
                            : null,
                      ),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              CupertinoIcons.hand_draw,
                              size: 26,
                              color: p.textTertiary.withValues(alpha: 0.45),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              widget.dragLocked
                                  ? '拖拽锁定中 · 再次点击解除'
                                  : '单指移光标 · 轻点左键 · 双指滚动',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: widget.dragLocked
                                    ? SunbeamColors.onlineGreen
                                    : p.textTertiary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),

              // 底部左右键与拖拽锁定
              Row(
                children: [
                  Expanded(
                    child: _PadActionBtn(
                      label: '左键',
                      onTap: () => widget.onClick('left'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _PadActionBtn(
                      label: widget.dragLocked ? '释放拖拽' : '拖拽锁定',
                      active: widget.dragLocked,
                      onTap: widget.onToggleDrag,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _PadActionBtn(
                      label: '右键',
                      onTap: () => widget.onClick('right'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniKey extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _MiniKey(this.label, this.onTap);

  @override
  Widget build(BuildContext context) {
    final p = context.sb;
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: p.textPrimary.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: p.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

class _PadActionBtn extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _PadActionBtn({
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
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? p.accent : p.pillFill,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
            color: active ? p.accentForeground : p.textPrimary,
          ),
        ),
      ),
    );
  }
}

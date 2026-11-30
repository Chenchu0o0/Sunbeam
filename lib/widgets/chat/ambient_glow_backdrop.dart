import 'dart:math' as math;
import 'package:flutter/material.dart';

/// 主界面 Gemini 风格多色动态环境光效层：
/// - 在底层缓慢漂移 3 团径向渐变光晕，颜色由用户选定的 [colors] 驱动（非固定绿色）。
/// - [isActive] 为 true（如 AI 正在思考或流式回复）时适度提升亮度与律动幅度。
/// - 切后台自动停止动画、整体包裹 RepaintBoundary，兼顾流畅度与省电。
class AmbientGlowBackdrop extends StatefulWidget {
  final bool enabled;
  final bool isActive;
  final bool isDark;
  final List<Color> colors;
  final Widget child;

  const AmbientGlowBackdrop({
    super.key,
    required this.enabled,
    required this.isActive,
    required this.isDark,
    required this.colors,
    required this.child,
  });

  @override
  State<AmbientGlowBackdrop> createState() => _AmbientGlowBackdropState();
}

class _AmbientGlowBackdropState extends State<AmbientGlowBackdrop>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _controller;

  bool get _shouldAnimate => widget.enabled && widget.colors.isNotEmpty;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 16),
    );
    if (_shouldAnimate) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant AmbientGlowBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_shouldAnimate && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!_shouldAnimate && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_shouldAnimate && !_controller.isAnimating) {
        _controller.repeat();
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      if (_controller.isAnimating) {
        _controller.stop();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_shouldAnimate) {
      return widget.child;
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          child: RepaintBoundary(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (_, _) => CustomPaint(
                painter: _AmbientGlowPainter(
                  progress: _controller.value,
                  colors: widget.colors,
                  isDark: widget.isDark,
                  isActive: widget.isActive,
                ),
                size: Size.infinite,
              ),
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}

class _AmbientGlowPainter extends CustomPainter {
  final double progress;
  final List<Color> colors;
  final bool isDark;
  final bool isActive;

  const _AmbientGlowPainter({
    required this.progress,
    required this.colors,
    required this.isDark,
    required this.isActive,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || colors.isEmpty) return;

    final theta = progress * math.pi * 2;
    final shortest = size.shortestSide;
    final baseAlpha = isDark
        ? (isActive ? 0.25 : 0.16)
        : (isActive ? 0.17 : 0.10);

    final c0 = colors[0];
    final c1 = colors.length > 1 ? colors[1] : colors[0];
    final c2 = colors.length > 2 ? colors[2] : c1;

    final orbs = [
      (
        center: Offset(
          size.width * (0.24 + 0.16 * math.sin(theta)),
          size.height * (0.18 + 0.09 * math.cos(theta * 1.1)),
        ),
        radius: shortest * (isActive ? 0.78 : 0.68),
        color: c0.withValues(alpha: baseAlpha),
      ),
      (
        center: Offset(
          size.width * (0.78 + 0.14 * math.cos(theta + 1.9)),
          size.height * (0.34 + 0.12 * math.sin(theta * 0.9 + 0.7)),
        ),
        radius: shortest * (isActive ? 0.72 : 0.62),
        color: c1.withValues(alpha: baseAlpha * 0.92),
      ),
      (
        center: Offset(
          size.width * (0.50 + 0.22 * math.sin(theta + 3.6)),
          size.height * (0.78 + 0.08 * math.cos(theta * 1.2 + 2.1)),
        ),
        radius: shortest * (isActive ? 0.80 : 0.66),
        color: c2.withValues(alpha: baseAlpha * 0.85),
      ),
    ];

    for (final orb in orbs) {
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [orb.color, orb.color.withValues(alpha: 0)],
          stops: const [0.0, 1.0],
        ).createShader(Rect.fromCircle(center: orb.center, radius: orb.radius));
      canvas.drawCircle(orb.center, orb.radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _AmbientGlowPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.isDark != isDark ||
        oldDelegate.isActive != isActive ||
        oldDelegate.colors != colors;
  }
}

/// 输入胶囊流光边框：聚焦输入或 AI 流式输出时沿圆角边框流动多色微光。
class GlowComposerFrame extends StatefulWidget {
  final bool enabled;
  final bool active;
  final bool isDark;
  final List<Color> colors;
  final Color idleBorderColor;
  final Color backgroundColor;
  final double borderRadius;
  final Widget child;

  const GlowComposerFrame({
    super.key,
    required this.enabled,
    required this.active,
    required this.isDark,
    required this.colors,
    required this.idleBorderColor,
    required this.backgroundColor,
    this.borderRadius = 20,
    required this.child,
  });

  @override
  State<GlowComposerFrame> createState() => _GlowComposerFrameState();
}

class _GlowComposerFrameState extends State<GlowComposerFrame>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _controller;

  bool get _shouldAnimate =>
      widget.enabled && widget.active && widget.colors.isNotEmpty;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 5),
    );
    if (_shouldAnimate) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant GlowComposerFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_shouldAnimate && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!_shouldAnimate && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_shouldAnimate && !_controller.isAnimating) {
        _controller.repeat();
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      if (_controller.isAnimating) {
        _controller.stop();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shadowColor = _shouldAnimate
        ? widget.colors.first.withValues(alpha: widget.isDark ? 0.24 : 0.16)
        : Colors.black.withValues(alpha: widget.isDark ? 0.25 : 0.04);

    if (!_shouldAnimate) {
      return AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        decoration: BoxDecoration(
          color: widget.backgroundColor,
          borderRadius: BorderRadius.circular(widget.borderRadius),
          border: Border.all(color: widget.idleBorderColor),
          boxShadow: [
            BoxShadow(
              color: shadowColor,
              blurRadius: 12,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: widget.child,
      );
    }

    return AnimatedBuilder(
      animation: _controller,
      builder: (_, child) {
        final sweepColors = <Color>[
          ...widget.colors,
          widget.colors.first,
        ];
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.borderRadius),
            boxShadow: [
              BoxShadow(
                color: shadowColor,
                blurRadius: 18,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: CustomPaint(
            painter: _SweepBorderPainter(
              progress: _controller.value,
              colors: sweepColors,
              borderRadius: widget.borderRadius,
              strokeWidth: 1.6,
            ),
            child: Container(
              margin: const EdgeInsets.all(1.5),
              decoration: BoxDecoration(
                color: widget.backgroundColor,
                borderRadius: BorderRadius.circular(widget.borderRadius - 1.5),
              ),
              child: child,
            ),
          ),
        );
      },
      child: widget.child,
    );
  }
}

class _SweepBorderPainter extends CustomPainter {
  final double progress;
  final List<Color> colors;
  final double borderRadius;
  final double strokeWidth;

  const _SweepBorderPainter({
    required this.progress,
    required this.colors,
    required this.borderRadius,
    required this.strokeWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || colors.isEmpty) return;

    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(strokeWidth / 2),
      Radius.circular(borderRadius),
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..shader = SweepGradient(
        colors: colors,
        transform: GradientRotation(progress * math.pi * 2),
      ).createShader(rect);

    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(covariant _SweepBorderPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.colors != colors ||
        oldDelegate.borderRadius != borderRadius;
  }
}

import 'package:flutter/material.dart';
import '../../theme/sunbeam_colors.dart';

/// 复刻 Sharkode `PreviewGrid`：步长 3.5pt、1px 极细淡灰垂直渐变纸面微网格。
class PaperGridBackdrop extends StatelessWidget {
  final Widget? child;

  const PaperGridBackdrop({super.key, this.child});

  @override
  Widget build(BuildContext context) {
    final isDark = context.sb.isDark;
    return CustomPaint(
      painter: _PaperGridPainter(isDark: isDark),
      child: child,
    );
  }
}

class _PaperGridPainter extends CustomPainter {
  final bool isDark;

  const _PaperGridPainter({required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    const step = 3.5;
    final baseColor = isDark ? Colors.white : Colors.black;
    final shader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      stops: [
        0.0,
        0.25,
        (76.0 / size.height).clamp(0.3, 1.0),
      ],
      colors: [
        baseColor.withValues(alpha: 0.0),
        baseColor.withValues(alpha: isDark ? 0.025 : 0.015),
        baseColor.withValues(alpha: isDark ? 0.06 : 0.042),
      ],
    ).createShader(Offset.zero & size);

    final paint = Paint()
      ..shader = shader
      ..strokeWidth = 0.5
      ..isAntiAlias = false;

    for (double x = 0; x <= size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (double y = 0; y <= size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _PaperGridPainter oldDelegate) =>
      oldDelegate.isDark != isDark;
}

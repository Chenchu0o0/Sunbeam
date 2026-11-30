import 'package:flutter/material.dart';
import '../../theme/dsh_colors.dart';

class DshBrandMark extends StatelessWidget {
  final double size;
  final Color color;

  const DshBrandMark({
    super.key,
    this.size = 24,
    this.color = DshColors.textPrimary,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _WhalePainter(color: color),
    );
  }
}

class _WhalePainter extends CustomPainter {
  final Color color;

  const _WhalePainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    final body = Path()
      ..moveTo(w * 0.14, h * 0.54)
      ..cubicTo(w * 0.12, h * 0.30, w * 0.34, h * 0.20, w * 0.56, h * 0.24)
      ..cubicTo(w * 0.72, h * 0.27, w * 0.80, h * 0.42, w * 0.82, h * 0.52)
      ..cubicTo(w * 0.87, h * 0.46, w * 0.94, h * 0.38, w * 0.94, h * 0.30)
      ..cubicTo(w * 0.90, h * 0.34, w * 0.85, h * 0.36, w * 0.82, h * 0.34)
      ..cubicTo(w * 0.85, h * 0.25, w * 0.90, h * 0.20, w * 0.96, h * 0.20)
      ..cubicTo(w * 0.95, h * 0.36, w * 0.90, h * 0.54, w * 0.80, h * 0.64)
      ..cubicTo(w * 0.68, h * 0.78, w * 0.40, h * 0.82, w * 0.22, h * 0.72)
      ..cubicTo(w * 0.15, h * 0.68, w * 0.14, h * 0.60, w * 0.14, h * 0.54)
      ..close();

    canvas.drawPath(body, paint);

    final eyePaint = Paint()
      ..color = DshColors.bgBase
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    canvas.drawCircle(Offset(w * 0.30, h * 0.48), w * 0.055, eyePaint);
  }

  @override
  bool shouldRepaint(_WhalePainter oldDelegate) => oldDelegate.color != color;
}

class DshBrandHeader extends StatelessWidget {
  const DshBrandHeader({super.key});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const DshBrandMark(size: 24, color: DshColors.textPrimary),
        const SizedBox(width: 8),
        const Text(
          'deepseek',
          style: TextStyle(
            color: DshColors.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(width: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: DshColors.textPrimary,
            borderRadius: BorderRadius.circular(5),
          ),
          child: const Text(
            'HARNESS',
            style: TextStyle(
              color: Colors.white,
              fontSize: 9,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
            ),
          ),
        ),
      ],
    );
  }
}

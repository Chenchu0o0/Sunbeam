import 'package:flutter/material.dart';
import '../../theme/dsh_colors.dart';

class DshBrandMark extends StatelessWidget {
  final double size;
  final Color? color;
  final Color? eyeColor;

  const DshBrandMark({
    super.key,
    this.size = 24,
    this.color,
    this.eyeColor,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.dsh;
    return CustomPaint(
      size: Size.square(size),
      painter: _WhalePainter(
        color: color ?? p.textPrimary,
        eyeColor: eyeColor ?? p.bgBase,
      ),
    );
  }
}

class _WhalePainter extends CustomPainter {
  final Color color;
  final Color eyeColor;

  const _WhalePainter({required this.color, required this.eyeColor});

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
      ..color = eyeColor
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    canvas.drawCircle(Offset(w * 0.30, h * 0.48), w * 0.055, eyePaint);
  }

  @override
  bool shouldRepaint(_WhalePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.eyeColor != eyeColor;
}

class DshBrandHeader extends StatelessWidget {
  const DshBrandHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.dsh;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        DshBrandMark(size: 24, color: p.textPrimary, eyeColor: p.bgSidebar),
        const SizedBox(width: 8),
        Text(
          'deepseek',
          style: TextStyle(
            color: p.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(width: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: p.textPrimary,
            borderRadius: BorderRadius.circular(5),
          ),
          child: Text(
            'HARNESS',
            style: TextStyle(
              color: p.bgBase,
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

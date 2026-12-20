import 'package:flutter/material.dart';
import '../../theme/sunbeam_colors.dart';

class SunbeamBrandMark extends StatelessWidget {
  final double size;

  const SunbeamBrandMark({super.key, this.size = 28});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: const _SunbeamPainter(),
    );
  }
}

class _SunbeamPainter extends CustomPainter {
  const _SunbeamPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final bgRect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(w * 0.24),
    );
    canvas.drawRRect(
      bgRect,
      Paint()..color = const Color(0xFF141821),
    );

    // 右下视窗轮廓
    final windowRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.40, h * 0.42, w * 0.42, h * 0.36),
      Radius.circular(w * 0.08),
    );
    canvas.drawRRect(
      windowRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.06
        ..color = SunbeamColors.orange,
    );

    // 聚焦光束
    final beam = Path()
      ..moveTo(w * 0.22, h * 0.22)
      ..lineTo(w * 0.70, h * 0.46)
      ..lineTo(w * 0.46, h * 0.70)
      ..close();
    canvas.drawPath(
      beam,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFFFBEB), SunbeamColors.gold, SunbeamColors.orange],
        ).createShader(Offset.zero & size),
    );

    // 信标原点
    canvas.drawCircle(
      Offset(w * 0.23, h * 0.23),
      w * 0.085,
      Paint()..color = const Color(0xFFFFFBEB),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class SunbeamBrandHeader extends StatelessWidget {
  const SunbeamBrandHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.sb;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SunbeamBrandMark(size: 26),
        const SizedBox(width: 8),
        Text(
          'Sunbeam',
          style: TextStyle(
            color: p.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
          ),
        ),
        const SizedBox(width: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: p.accentSoft,
            borderRadius: BorderRadius.circular(5),
          ),
          child: Text(
            '晴束',
            style: TextStyle(
              color: p.accent,
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

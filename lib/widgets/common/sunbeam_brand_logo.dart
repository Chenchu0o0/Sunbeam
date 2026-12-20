import 'package:flutter/material.dart';
import '../../theme/sunbeam_colors.dart';

/// 图标 A：白底黑「几何晴束」（黑白简约 iOS 原生风）
class SunbeamBrandMark extends StatelessWidget {
  final double size;

  const SunbeamBrandMark({super.key, this.size = 28});

  @override
  Widget build(BuildContext context) {
    final p = context.sb;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(size * 0.24),
        border: Border.all(
          color: p.isDark ? const Color(0xFF38383A) : const Color(0xFFE5E5EA),
          width: 0.6,
        ),
      ),
      child: CustomPaint(
        size: Size.square(size),
        painter: const _SunbeamMonoPainter(),
      ),
    );
  }
}

class _SunbeamMonoPainter extends CustomPainter {
  const _SunbeamMonoPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    const ink = Color(0xFF0D0D0F);

    // 右下极简圆角窗口线框
    final windowRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.39, h * 0.41, w * 0.41, h * 0.35),
      Radius.circular(w * 0.085),
    );
    canvas.drawRRect(
      windowRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.068
        ..color = ink,
    );

    // 左上角向窗口内切出的利落几何光束（纯黑→冷灰渐变）
    final beam = Path()
      ..moveTo(w * 0.24, h * 0.24)
      ..lineTo(w * 0.69, h * 0.47)
      ..lineTo(w * 0.47, h * 0.69)
      ..close();
    canvas.drawPath(
      beam,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF0D0D0F),
            Color(0xFF2C2C2E),
            Color(0xFF8E8E93),
          ],
        ).createShader(Offset.zero & size),
    );

    // 左上角信标原点
    canvas.drawCircle(
      Offset(w * 0.24, h * 0.24),
      w * 0.082,
      Paint()..color = ink,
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
        const SizedBox(width: 9),
        Text(
          'Sunbeam',
          style: TextStyle(
            color: p.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.45,
          ),
        ),
      ],
    );
  }
}

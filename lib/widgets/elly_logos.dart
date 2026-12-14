import 'package:flutter/material.dart';

class ElectraLogo extends StatelessWidget {
  final double size;

  const ElectraLogo({super.key, this.size = 40});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _ElectraLogoPainter()),
    );
  }
}

class _ElectraLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 100.0;
    final bgRect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(20 * s),
    );
    canvas.save();
    canvas.clipRRect(bgRect);
    canvas.drawColor(Colors.black, BlendMode.srcOver);

    final center = Offset(50 * s, 50 * s);
    final rings = <(double, Color)>[
      (45 * s, const Color(0xFF7C3AED)),
      (35 * s, const Color(0xFF8B5CF6)),
      (25 * s, const Color(0xFFA78BFA)),
      (15 * s, const Color(0xFFC4B5FD)),
    ];
    for (final (r, color) in rings) {
      canvas.drawCircle(center, r, Paint()..color = color);
    }

    final whiteFill = Paint()..color = Colors.white;
    final tower = Path()
      ..moveTo(50 * s, 45 * s)
      ..lineTo(35 * s, 90 * s)
      ..lineTo(45 * s, 90 * s)
      ..lineTo(50 * s, 65 * s)
      ..lineTo(55 * s, 90 * s)
      ..lineTo(65 * s, 90 * s)
      ..close();
    canvas.drawPath(tower, whiteFill);

    final stroke = Paint()
      ..color = Colors.white
      ..strokeWidth = 3 * s
      ..style = PaintingStyle.stroke;
    canvas.drawLine(Offset(38 * s, 80 * s), Offset(62 * s, 80 * s), stroke);
    canvas.drawLine(Offset(43 * s, 65 * s), Offset(57 * s, 65 * s), stroke);
    canvas.drawLine(Offset(49 * s, 45 * s), Offset(49 * s, 90 * s), stroke);
    canvas.drawCircle(Offset(50 * s, 42 * s), 4 * s, whiteFill);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class EllyMark extends StatelessWidget {
  final double size;

  const EllyMark({super.key, this.size = 44});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _EllyMarkPainter()),
    );
  }
}

class _EllyMarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 200.0;
    final center = Offset(100 * s, 100 * s);
    final ringCenter = Offset(100 * s, 92 * s);

    canvas.save();
    canvas.clipPath(
      Path()..addOval(Rect.fromCircle(center: center, radius: 96 * s)),
    );
    canvas.drawCircle(center, 96 * s, Paint()..color = Colors.black);

    const rings = [
      (88.0, Color(0xFF6D28D9)),
      (72.0, Color(0xFF7C3AED)),
      (56.0, Color(0xFF8B5CF6)),
      (40.0, Color(0xFFA78BFA)),
      (24.0, Color(0xFFC4B5FD)),
    ];
    for (final (r, c) in rings) {
      canvas.drawCircle(ringCenter, r * s, Paint()..color = c);
    }

    final white = Paint()..color = Colors.white;
    canvas.drawCircle(ringCenter, 9 * s, white);

    final mast = Path()
      ..moveTo(97 * s, 100 * s)
      ..lineTo(78 * s, 196 * s)
      ..lineTo(84 * s, 196 * s)
      ..lineTo(100 * s, 118 * s)
      ..lineTo(116 * s, 196 * s)
      ..lineTo(122 * s, 196 * s)
      ..lineTo(103 * s, 100 * s)
      ..close();
    canvas.drawPath(mast, white);

    for (final (y1, y2, xL, xR) in [
      (134.0, 140.0, 90.0, 110.0),
      (156.0, 162.0, 86.0, 114.0),
      (178.0, 184.0, 82.0, 118.0),
    ]) {
      canvas.drawRect(
        Rect.fromLTRB(xL * s, y1 * s, xR * s, y2 * s),
        white,
      );
    }
    canvas.restore();

    canvas.drawCircle(
      center,
      96 * s,
      Paint()
        ..color = Colors.black
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4 * s,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

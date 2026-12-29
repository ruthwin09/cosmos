import 'dart:math' as math;

import 'package:flutter/material.dart';

class RiderRoute extends StatefulWidget {
  const RiderRoute({super.key, required this.status});
  final String status;
  static const positions = <String, double>{
    'Placed': 0,
    'Accepted': .06,
    'Packed': .12,
    'Assigned': .18,
    'On the way': .56,
    'Arriving soon': .87,
    'Delivered': 1,
  };
  @override
  State<RiderRoute> createState() => _RouteState();
}

class _RouteState extends State<RiderRoute>
    with SingleTickerProviderStateMixin {
  late final motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );
  bool reduce = false;
  void syncMotion() {
    final riding =
        widget.status == 'On the way' || widget.status == 'Arriving soon';
    if (riding && !reduce) {
      if (!motion.isAnimating) motion.repeat();
    } else {
      motion.stop();
      motion.value = 0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    reduce = MediaQuery.disableAnimationsOf(context);
    syncMotion();
  }

  @override
  void didUpdateWidget(RiderRoute old) {
    super.didUpdateWidget(old);
    if (old.status != widget.status) syncMotion();
  }

  @override
  void dispose() {
    motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final end = RiderRoute.positions[widget.status] ?? 0;
    return Semantics(
      label: 'Delivery progress: ${widget.status}',
      child: ExcludeSemantics(
        child: Column(
          children: [
            RepaintBoundary(
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: reduce ? end : 0.0, end: end),
                duration: reduce
                    ? Duration.zero
                    : const Duration(milliseconds: 1100),
                curve: Curves.easeInOutCubic,
                builder: (_, v, child) => CustomPaint(
                  painter: _Ride(v, motion),
                  child: const SizedBox(width: double.infinity, height: 83),
                ),
              ),
            ),
            const Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Store',
                  style: TextStyle(color: Colors.white, fontSize: 12),
                ),
                Text(
                  'Your address',
                  style: TextStyle(color: Colors.white, fontSize: 12),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Ride extends CustomPainter {
  _Ride(this.progress, this.motion) : super(repaint: motion);
  final double progress;
  final Animation<double> motion;
  @override
  void paint(Canvas c, Size size) {
    final w = size.width;
    final f = motion.value;
    final x = 36 + (w - 72) * progress;
    const white = Color(0xfffff8ef),
        pink = Color(0xffff8aad),
        gold = Color(0xffffca83),
        ink = Color(0xff301729);
    final paint = Paint()..strokeCap = StrokeCap.round;
    void box(
      double a,
      double b,
      double width,
      double height,
      Color color, [
      double radius = 3,
    ]) {
      c.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(a, b, width, height),
          Radius.circular(radius),
        ),
        paint..color = color,
      );
    }

    void line(
      double a,
      double b,
      double d,
      double e,
      double thickness,
      Color color,
    ) {
      c.drawLine(
        Offset(a, b),
        Offset(d, e),
        paint
          ..color = color
          ..strokeWidth = thickness,
      );
    }

    void dot(double a, double b, double radius, Color color) =>
        c.drawCircle(Offset(a, b), radius, paint..color = color);
    c.save();
    c.clipRect(Offset.zero & size);
    for (double a = 0; a < w; a += 24) {
      final h = 12 + ((a / 24).round() * 13 % 29).toDouble();
      box(a, 67 - h, 21, h, Colors.white10);
      for (double b = 72 - h; b < 60; b += 9) {
        box(a + 4, b, 4, 4, Colors.white24, 1);
        box(a + 12, b, 4, 4, Colors.white24, 1);
      }
    }
    // Storefront and destination.
    box(3, 45, 24, 22, white);
    box(11, 53, 8, 14, ink);
    for (int i = 0; i < 5; i++) {
      box(5.0 * i + 2, 40, 5.3, 10, i.isEven ? pink : white, 1.5);
    }
    box(w - 27, 48, 23, 19, white);
    box(w - 19, 54, 7, 13, ink);
    line(w - 29, 49, w - 16, 37, 5, gold);
    line(w - 16, 37, w - 2, 49, 5, gold);
    box(0, 67, w, 12, ink, 6);
    for (double a = 6; a < w - 6; a += 16) {
      line(a, 73, a + 5, 73, 1.6, Colors.white38);
    }
    line(5, 67, 5 + (w - 10) * progress, 67, 3, gold);
    dot(5, 67, 3, white);
    dot(w - 5, 67, 3, white);
    c.translate(x, 58);
    if (f != 0) {
      for (int i = 0; i < 3; i++) {
        final phase = (f + i / 3) % 1;
        line(
          -33 - 12 * phase,
          -15.0 + i * 5,
          -27 - 12 * phase,
          -15.0 + i * 5,
          1.5,
          white.withValues(alpha: 1 - phase),
        );
      }
    }
    for (final wheel in [-17.0, 17.0]) {
      dot(wheel, 0, 9, ink);
      dot(wheel, 0, 5.5, white);
      for (int i = 0; i < 3; i++) {
        final t = (f * 2 + i / 3) * math.pi * 2;
        line(wheel, 0, wheel + 4 * math.cos(t), 4 * math.sin(t), 1.6, ink);
      }
      dot(wheel, 0, 2, gold);
    }
    c.translate(0, math.sin(f * 4 * math.pi) * 1.2);
    // Step-through scooter, rear parcel box and helmeted courier.
    box(-27, -13, 25, 10, pink, 5);
    line(-7, -4, 11, -4, 5, pink);
    line(11, -4, 16, -15, 6, pink);
    line(16, -15, 13, -23, 3, white);
    dot(18, -17, 3, gold);
    box(-24, -17, 22, 5, ink);
    box(-31, -32, 17, 17, gold);
    box(-25, -32, 4, 9, white, 0);
    line(-6, -18, 6, -14, 6, ink);
    line(6, -14, 5, -7, 5, ink);
    line(4, -7, 9, -7, 3, white);
    line(-6, -21, -2, -32, 11, white);
    line(-2, -32, 5, -24, 4, pink);
    line(5, -24, 13, -23, 4, white);
    dot(1, -42, 8, gold);
    dot(-1, -45, 8, pink);
    line(1, -46, 9, -46, 3, ink);
    dot(6, -42, 1, ink);
    line(-8, -34, -17, -38, 3, pink);
    c.restore();
  }

  @override
  bool shouldRepaint(_Ride old) =>
      old.progress != progress || old.motion != motion;
}

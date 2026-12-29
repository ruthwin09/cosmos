import 'dart:math' as math;
import 'package:flutter/material.dart';

class BoutiqueLaunch extends StatelessWidget {
  const BoutiqueLaunch({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      child,
      if (!MediaQuery.disableAnimationsOf(context))
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 1250),
          builder: (context, t, _) {
            if (t >= 1) return const SizedBox.shrink();
            final bloom = Curves.easeOutCubic.transform((t / .68).clamp(0, 1));
            final reveal = Curves.easeOut.transform(
              ((t - .16) / .44).clamp(0, 1),
            );
            return AbsorbPointer(
              child: Opacity(
                opacity:
                    1 -
                    Curves.easeInOut.transform(((t - .72) / .28).clamp(0, 1)),
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment(0, -.15),
                      radius: .9,
                      colors: [Color(0xff953453), Color(0xff480f26)],
                    ),
                  ),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Transform.rotate(
                          angle: (bloom - 1) * .6,
                          child: CustomPaint(
                            size: const Size.square(92),
                            painter: _Bloom(bloom),
                          ),
                        ),
                        const SizedBox(height: 24),
                        Opacity(
                          opacity: reveal,
                          child: Transform.translate(
                            offset: Offset(0, 14 * (1 - reveal)),
                            child: const FittedBox(
                              child: Text(
                                'COSMOS',
                                style: TextStyle(
                                  fontFamily: 'serif',
                                  fontWeight: FontWeight.w400,
                                  fontSize: 33,
                                  letterSpacing: 8,
                                  color: Color(0xfffff0e2),
                                  decoration: TextDecoration.none,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
    ],
  );
}

class _Bloom extends CustomPainter {
  const _Bloom(this.progress);
  final double progress;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(size.width / 2, size.height / 2);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = const Color(0xffffd9b9);
    for (int i = 0; i < 8; i++) {
      final h = 40.0 * ((progress * 1.35 - i * .05).clamp(0, 1));
      canvas.drawPath(
        Path()
          ..moveTo(0, -3)
          ..quadraticBezierTo(-.52 * h, -.65 * h, 0, -h)
          ..quadraticBezierTo(.52 * h, -.65 * h, 0, -3),
        line,
      );
      canvas.rotate(math.pi / 4);
    }
    canvas.drawCircle(Offset.zero, 4, Paint()..color = line.color);
  }

  @override
  bool shouldRepaint(_Bloom old) => old.progress != progress;
}

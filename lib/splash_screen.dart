import 'dart:async';

import 'package:flutter/material.dart';

import 'game_icons.dart';

/// Change this to the name of your game.
const String kGameTitle = 'KINGDOM WARS';
const String kGameSubtitle = 'Build. Defend. Conquer.';

/// Loading picture shown when the game opens (like the Clash of Clans one):
/// sky, hills, big title, the king and soldiers, and a loading bar.
/// After [seconds] it goes on to [next] (start screen or the saved game).
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.next, this.seconds = 3});
  final Widget next;
  final int seconds;
  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController load = AnimationController(
    vsync: this,
    duration: Duration(seconds: widget.seconds),
  );
  Timer? _go;

  @override
  void initState() {
    super.initState();
    load.forward();
    _go = Timer(Duration(seconds: widget.seconds), () {
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        PageRouteBuilder(
          transitionDuration: const Duration(milliseconds: 500),
          pageBuilder: (_, __, ___) => widget.next,
          transitionsBuilder: (_, a, __, child) =>
              FadeTransition(opacity: a, child: child),
        ),
      );
    });
  }

  @override
  void dispose() {
    _go?.cancel();
    load.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          // sky
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF4FC3F7), Color(0xFFB3E5FC), Color(0xFFFFF3C4)],
                stops: [0.0, 0.6, 1.0],
              ),
            ),
          ),
          // hills and ground
          const CustomPaint(painter: _HillsPainter()),
          // title + heroes + loading bar
          SafeArea(
            child: Column(
              children: [
                const Spacer(flex: 2),
                Stack(
                  children: [
                    Text(
                      kGameTitle,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 54,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 3,
                        foreground: Paint()
                          ..style = PaintingStyle.stroke
                          ..strokeWidth = 9
                          ..color = const Color(0xFF3E2723),
                      ),
                    ),
                    const Text(
                      kGameTitle,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 54,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 3,
                        color: Color(0xFFFFC107),
                        shadows: [
                          Shadow(color: Colors.black54, blurRadius: 8, offset: Offset(0, 4)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                const Text(
                  kGameSubtitle,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF3E2723),
                  ),
                ),
                const Spacer(flex: 1),
                const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    AnimatedUnit(GIcon.soldier, size: 70),
                    SizedBox(width: 10),
                    AnimatedUnit(GIcon.king, size: 110),
                    SizedBox(width: 10),
                    AnimatedUnit(GIcon.soldier, size: 70),
                  ],
                ),
                const Spacer(flex: 1),
                // loading bar
                AnimatedBuilder(
                  animation: load,
                  builder: (_, __) => Container(
                    width: 280,
                    height: 18,
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: const Color(0xFF3E2723),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFFFC107), width: 2),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: load.value.clamp(0.02, 1.0),
                        child: const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [Color(0xFF9CCC65), Color(0xFF558B2F)],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Loading...',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF3E2723),
                  ),
                ),
                const SizedBox(height: 10),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HillsPainter extends CustomPainter {
  const _HillsPainter();
  @override
  void paint(Canvas c, Size s) {
    // sun
    c.drawCircle(
      Offset(s.width * 0.82, s.height * 0.2),
      s.height * 0.09,
      Paint()..color = const Color(0xFFFFEB3B),
    );
    // far hills
    final far = Path()
      ..moveTo(0, s.height * 0.72)
      ..quadraticBezierTo(s.width * 0.2, s.height * 0.5, s.width * 0.45, s.height * 0.7)
      ..quadraticBezierTo(s.width * 0.7, s.height * 0.52, s.width, s.height * 0.68)
      ..lineTo(s.width, s.height)
      ..lineTo(0, s.height)
      ..close();
    c.drawPath(far, Paint()..color = const Color(0xFF7CB342));
    // near hills
    final near = Path()
      ..moveTo(0, s.height * 0.84)
      ..quadraticBezierTo(s.width * 0.3, s.height * 0.7, s.width * 0.6, s.height * 0.84)
      ..quadraticBezierTo(s.width * 0.85, s.height * 0.74, s.width, s.height * 0.82)
      ..lineTo(s.width, s.height)
      ..lineTo(0, s.height)
      ..close();
    c.drawPath(near, Paint()..color = const Color(0xFF558B2F));
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

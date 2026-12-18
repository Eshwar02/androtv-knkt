import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

void main() => runApp(const MyApp());

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark(useMaterial3: true),
        home: const SplashScreen(),
      );
}

/// Replace with your real first screen.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: Text('Home')));
}

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  /// How far (px) the user must drag up for the sweep to reach the top.
  static const _dragDistance = 280.0;

  /// 0 → 1: drag progress, drives the gradient sweep along the remote.
  late final AnimationController _progress = AnimationController(vsync: this);

  /// 0 → 1: red + green LEDs turning on.
  late final AnimationController _led = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );

  /// Looping "swipe up" hint while idle.
  late final AnimationController _hint = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();

  bool _busy = false;

  @override
  void dispose() {
    _progress.dispose();
    _led.dispose();
    _hint.dispose();
    super.dispose();
  }

  void _onDragUpdate(DragUpdateDetails d) {
    if (_busy) return;
    _progress.value =
        (_progress.value - d.delta.dy / _dragDistance).clamp(0.0, 1.0);
    if (_progress.value >= 1) _powerOn();
  }

  void _onDragEnd(DragEndDetails d) {
    if (_busy) return;
    final v = d.primaryVelocity ?? 0;
    if (_progress.value > 0.4 || v < -900) {
      _powerOn();
    } else {
      _progress.animateBack(
        0,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _powerOn() async {
    _busy = true;
    _hint.stop();
    await _progress.animateTo(
      1,
      duration: Duration(milliseconds: (250 + 450 * (1 - _progress.value)).round()),
      curve: Curves.easeOut,
    );
    HapticFeedback.mediumImpact();
    await _led.forward();
    await Future.delayed(const Duration(milliseconds: 500));
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 500),
        pageBuilder: (_, __, ___) => const HomeScreen(),
        transitionsBuilder: (_, anim, __, child) =>
            FadeTransition(opacity: anim, child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragUpdate: _onDragUpdate,
        onVerticalDragEnd: _onDragEnd,
        child: SizedBox.expand(
          child: Stack(
            alignment: Alignment.center,
            children: [
              AnimatedBuilder(
                animation: Listenable.merge([_progress, _led]),
                builder: (_, __) {
                  final p = _progress.value;
                  return Transform.translate(
                    offset: Offset(0, -p * 36),
                    child: Transform.scale(
                      scale: 1 + 0.05 * p,
                      child: CustomPaint(
                        size: const Size(120, 300),
                        painter: RemotePainter(p, _led.value),
                      ),
                    ),
                  );
                },
              ),
              Positioned(
                bottom: 56,
                child: AnimatedBuilder(
                  animation: Listenable.merge([_hint, _progress]),
                  builder: (_, __) {
                    final t = _hint.value;
                    final wave = 1 - (2 * t - 1).abs();
                    final fade = (1 - _progress.value * 3).clamp(0.0, 1.0);
                    return Opacity(
                      opacity: 0.55 * fade,
                      child: Transform.translate(
                        offset: Offset(0, -10 * wave),
                        child: const Column(
                          children: [
                            Icon(Icons.keyboard_arrow_up, color: Colors.white),
                            Text('Swipe up',
                                style: TextStyle(color: Colors.white)),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class RemotePainter extends CustomPainter {
  RemotePainter(this.progress, this.led);

  final double progress; // gradient sweep position, 0 → 1
  final double led; // LED power-on, 0 → 1

  static const _red = Color(0xFFFF2D2D);
  static const _green = Color(0xFF22E06B);
  static const _ledOff = Color(0xFF2A2A2A);

  @override
  void paint(Canvas c, Size s) {
    final body = RRect.fromRectAndRadius(
      Offset.zero & s,
      const Radius.circular(30),
    );

    // Body
    c.drawRRect(body, Paint()..color = const Color(0xFF161616));
    c.drawRRect(
      body.deflate(0.75),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = const Color(0xFF2E2E2E),
    );

    // LEDs (top)
    _drawLed(c, Offset(s.width / 2 - 16, 28), _red);
    _drawLed(c, Offset(s.width / 2 + 16, 28), _green);

    // D-pad
    final btn = Paint()..color = const Color(0xFF262626);
    c.drawCircle(Offset(s.width / 2, 112),
        36, Paint()..color = const Color(0xFF1F1F1F));
    c.drawCircle(Offset(s.width / 2, 112), 13, btn);

    // Small buttons
    for (var row = 0; row < 3; row++) {
      for (var col = 0; col < 3; col++) {
        c.drawCircle(
          Offset(s.width / 2 + (col - 1) * 30, 176 + row * 30),
          10,
          btn,
        );
      }
    }

    // Bottom bar
    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
            center: Offset(s.width / 2, 272), width: 50, height: 8),
        const Radius.circular(4),
      ),
      btn,
    );

    // Gradient sweep: bottom → top, clipped to the body
    if (progress > 0) {
      const bandH = 110.0;
      final top = s.height - progress * (s.height + bandH);
      final rect = Rect.fromLTWH(0, top, s.width, bandH);
      c.save();
      c.clipRRect(body);
      c.drawRect(
        rect,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0x00FF2D2D),
              Color(0x99FF2D2D),
              Color(0x9922E06B),
              Color(0x0022E06B),
            ],
          ).createShader(rect),
      );
      c.restore();
    }
  }

  void _drawLed(Canvas c, Offset o, Color on) {
    final k = Curves.easeOut.transform(led);
    final flicker = (led > 0 && led < 1) ? 0.75 + 0.25 * math.sin(led * 50) : 1.0;
    final i = k * flicker;
    if (i > 0) {
      c.drawCircle(
        o,
        5 + 14 * i,
        Paint()
          ..color = on.withValues(alpha: 0.45 * i)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
      );
    }
    c.drawCircle(o, 5, Paint()..color = Color.lerp(_ledOff, on, i)!);
  }

  @override
  bool shouldRepaint(RemotePainter old) =>
      old.progress != progress || old.led != led;
}

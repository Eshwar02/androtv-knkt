import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_settings.dart';
import 'remote_screen.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({required this.settings, super.key});

  final AppSettings settings;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  /// How far (logical px) the user must drag up for the sweep to reach the top.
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
  );

  bool _busy = false;
  bool _reduceMotion = false;
  bool _hintInitialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (_hintInitialized && reduceMotion == _reduceMotion) return;
    _hintInitialized = true;
    _reduceMotion = reduceMotion;
    _led.duration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 700);
    if (reduceMotion) {
      _hint.stop();
      _hint.value = 0.5;
    } else {
      _hint.value = 0;
      _hint.repeat();
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    _led.dispose();
    _hint.dispose();
    super.dispose();
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (_busy) return;
    _progress.value =
        (_progress.value - details.delta.dy / _dragDistance).clamp(0.0, 1.0);
    if (_progress.value >= 1) unawaited(_powerOn());
  }

  void _onDragEnd(DragEndDetails details) {
    if (_busy) return;
    final velocity = details.primaryVelocity ?? 0;
    if (_progress.value > 0.4 || velocity < -900) {
      unawaited(_powerOn());
      return;
    }
    if (_reduceMotion) {
      _progress.value = 0;
    } else {
      _progress.animateBack(
        0,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _powerOn() async {
    if (_busy) return;
    _busy = true;
    _hint.stop();
    if (_reduceMotion) {
      _progress.value = 1;
      _led.value = 1;
      HapticFeedback.selectionClick();
    } else {
      await _progress.animateTo(
        1,
        duration: Duration(
          milliseconds: (250 + 450 * (1 - _progress.value)).round(),
        ),
        curve: Curves.easeOut,
      );
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      await _led.forward();
    }
    if (!mounted) return;
    await Future<void>.delayed(
      _reduceMotion
          ? const Duration(milliseconds: 120)
          : const Duration(milliseconds: 500),
    );
    if (!mounted) return;
    final transition = _reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 500);
    Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        transitionDuration: transition,
        pageBuilder: (_, __, ___) => RemoteScreen(settings: widget.settings),
        transitionsBuilder: (_, animation, __, child) => _reduceMotion
            ? child
            : FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = _SplashPalette.of(
      context,
      highContrast: widget.settings.highContrast,
    );
    return Scaffold(
      backgroundColor: palette.background,
      body: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: AnimatedBuilder(
              animation: _progress,
              builder: (_, __) => CustomPaint(
                painter: _ScreenSweepPainter(_progress.value, palette),
              ),
            ),
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final height = constraints.maxHeight;
                final textScale = MediaQuery.textScalerOf(
                  context,
                ).scale(1.0).clamp(1.0, 2.0);
                final bottomArea =
                    ((height * 0.2).clamp(112.0, 148.0) * textScale).clamp(
                      108.0,
                      height * 0.45,
                    );
                final remoteHeight = math.min(
                  300.0,
                  math.max(96.0, height - bottomArea - 24.0),
                );
                final remoteWidth = remoteHeight * 0.4;
                final scale = remoteHeight / 300.0;

                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragUpdate: _onDragUpdate,
                  onVerticalDragEnd: _onDragEnd,
                  child: Column(
                    children: [
                      Expanded(
                        child: Center(
                          child: Semantics(
                            label: 'TV remote',
                            image: true,
                            child: ExcludeSemantics(
                              child: AnimatedBuilder(
                                animation: Listenable.merge([_progress, _led]),
                                builder: (_, __) {
                                  final progress = _progress.value;
                                  return Transform.translate(
                                    offset: Offset(
                                      0,
                                      -progress * 36 * scale,
                                    ),
                                    child: Transform.scale(
                                      scale: 1 + 0.05 * progress,
                                      child: SizedBox(
                                        width: remoteWidth,
                                        height: remoteHeight,
                                        child: CustomPaint(
                                          painter: _RemotePainter(
                                            _led.value,
                                            palette,
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(
                        height: bottomArea,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (_reduceMotion)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                                child: Text(
                                  'Swipe up or tap to open the remote',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: palette.foreground),
                                ),
                              )
                            else
                              AnimatedBuilder(
                                animation: Listenable.merge([
                                  _hint,
                                  _progress,
                                ]),
                                builder: (_, __) {
                                  final wave =
                                      1 - (2 * _hint.value - 1).abs();
                                  final fade =
                                      (1 - _progress.value * 3).clamp(
                                        0.0,
                                        1.0,
                                      );
                                  return Opacity(
                                    opacity: 0.85 * fade,
                                    child: Transform.translate(
                                      offset: Offset(0, -10 * wave),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.keyboard_arrow_up,
                                            color: palette.foreground,
                                          ),
                                          Text(
                                            'Swipe up',
                                            style: TextStyle(
                                              color: palette.foreground,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                            TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => unawaited(_powerOn()),
                              style: TextButton.styleFrom(
                                foregroundColor: theme.colorScheme.primary,
                              ),
                              child: const Text('Tap to open remote'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _SplashPalette {
  const _SplashPalette({
    required this.background,
    required this.body,
    required this.border,
    required this.button,
    required this.dpadOuter,
    required this.ledRed,
    required this.ledGreen,
    required this.ledOff,
    required this.sweepRed,
    required this.sweepGreen,
    required this.foreground,
    required this.highContrast,
  });

  factory _SplashPalette.of(
    BuildContext context, {
    required bool highContrast,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (!highContrast) {
      return _SplashPalette(
        background: scheme.surface,
        body: const Color(0xFF161616),
        border: const Color(0xFF2E2E2E),
        button: const Color(0xFF262626),
        dpadOuter: const Color(0xFF1F1F1F),
        ledRed: const Color(0xFFFF2D2D),
        ledGreen: const Color(0xFF22E06B),
        ledOff: const Color(0xFF2A2A2A),
        sweepRed: const Color(0xFFFF2D2D),
        sweepGreen: const Color(0xFF22E06B),
        foreground: scheme.onSurface,
        highContrast: false,
      );
    }
    final green = dark
        ? const Color(0xFF22E06B)
        : const Color(0xFF007A33);
    return _SplashPalette(
      background: scheme.surface,
      body: scheme.surface,
      border: scheme.onSurface,
      button: scheme.primary,
      dpadOuter: scheme.surface,
      ledRed: scheme.error,
      ledGreen: green,
      ledOff: scheme.outline,
      sweepRed: scheme.error,
      sweepGreen: green,
      foreground: scheme.onSurface,
      highContrast: true,
    );
  }

  final Color background;
  final Color body;
  final Color border;
  final Color button;
  final Color dpadOuter;
  final Color ledRed;
  final Color ledGreen;
  final Color ledOff;
  final Color sweepRed;
  final Color sweepGreen;
  final Color foreground;
  final bool highContrast;
}

/// Full-screen version of the remote splash gradient sweep.
///
/// Uses the exact same gradient stops, alpha values, band proportion and
/// bottom-to-top travel as the original remote-only sweep, scaled precisely
/// to the whole screen and clipped to its bounds.
class _ScreenSweepPainter extends CustomPainter {
  _ScreenSweepPainter(this.progress, this.palette);

  final double progress;
  final _SplashPalette palette;

  /// Same band-to-device ratio as the original 110 / 300 remote sweep.
  static const _bandRatio = 110.0 / 300.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0 || size.isEmpty) return;
    final p = progress.clamp(0.0, 1.0);
    final bandHeight = size.height * _bandRatio;
    final top = size.height - p * (size.height + bandHeight);
    final rect = Rect.fromLTWH(0, top, size.width, bandHeight);

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            palette.sweepRed.withValues(alpha: 0),
            palette.sweepRed.withValues(alpha: 0.6),
            palette.sweepGreen.withValues(alpha: 0.6),
            palette.sweepGreen.withValues(alpha: 0),
          ],
        ).createShader(rect),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ScreenSweepPainter old) =>
      old.progress != progress || old.palette != palette;
}

class _RemotePainter extends CustomPainter {
  _RemotePainter(this.led, this.palette);

  final double led; // LED power-on, 0 → 1
  final _SplashPalette palette;

  static const _width = 120.0;
  static const _height = 300.0;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / _width, size.height / _height);
    final c = canvas;
    const s = Size(_width, _height);

    final body = RRect.fromRectAndRadius(
      Offset.zero & s,
      const Radius.circular(30),
    );

    // Body
    c.drawRRect(body, Paint()..color = palette.body);
    c.drawRRect(
      body.deflate(0.75),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = palette.border,
    );

    // LEDs (top)
    _drawLed(c, const Offset(_width / 2 - 16, 28), palette.ledRed);
    _drawLed(c, const Offset(_width / 2 + 16, 28), palette.ledGreen);

    // D-pad
    final btn = Paint()..color = palette.button;
    c.drawCircle(
      const Offset(_width / 2, 112),
      36,
      Paint()..color = palette.dpadOuter,
    );
    if (palette.highContrast) {
      c.drawCircle(
        const Offset(_width / 2, 112),
        36,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = palette.border,
      );
    }
    c.drawCircle(const Offset(_width / 2, 112), 13, btn);

    // Small buttons
    for (var row = 0; row < 3; row++) {
      for (var col = 0; col < 3; col++) {
        c.drawCircle(
          Offset(_width / 2 + (col - 1) * 30, 176 + row * 30),
          10,
          btn,
        );
      }
    }

    // Bottom bar
    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: const Offset(_width / 2, 272),
          width: 50,
          height: 8,
        ),
        const Radius.circular(4),
      ),
      btn,
    );
    c.restore();
  }

  void _drawLed(Canvas c, Offset o, Color on) {
    final k = Curves.easeOut.transform(led);
    final flicker = (led > 0 && led < 1)
        ? 0.75 + 0.25 * math.sin(led * 50)
        : 1.0;
    final i = (k * flicker).clamp(0.0, 1.0);
    if (i > 0) {
      c.drawCircle(
        o,
        5 + 14 * i,
        Paint()
          ..color = on.withValues(alpha: 0.45 * i)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
      );
    }
    c.drawCircle(o, 5, Paint()..color = Color.lerp(palette.ledOff, on, i)!);
  }

  @override
  bool shouldRepaint(_RemotePainter old) =>
      old.led != led || old.palette != palette;
}

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_settings.dart';
import '../models/tv_device.dart';
import '../services/cast_media_picker.dart';
import '../services/tv_discovery.dart';
import '../ui/haptics.dart';
import 'remote_screen.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({
    required this.settings,
    this.discovery,
    this.sharedMedia,
    super.key,
  });

  final AppSettings settings;
  final TvDiscovery? discovery;
  final ValueNotifier<SharedCastMedia?>? sharedMedia;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  static const _pink = Color(0xFFE31E58);
  bool _searching = false;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    widget.sharedMedia?.addListener(_openSharedMedia);
    WidgetsBinding.instance.addPostFrameCallback((_) => _openSharedMedia());
  }

  @override
  void dispose() {
    widget.sharedMedia?.removeListener(_openSharedMedia);
    super.dispose();
  }

  void _openSharedMedia() {
    if (!mounted || widget.sharedMedia?.value == null) return;
    _openRemote();
  }

  Future<void> _getStarted() async {
    if (_searching) return;
    Haptics.tap();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    setState(() => _searching = true);

    final discovery = widget.discovery ?? TvDiscovery();
    final scan = Future.sync(
      () => discovery.discover(scanDuration: const Duration(seconds: 3)),
    );
    try {
      await scan;
    } catch (_) {
      // The remote consumes the same result and presents any discovery error.
    }
    if (!mounted) return;
    _openRemote(discovery: discovery, scan: scan, reduceMotion: reduceMotion);
  }

  void _openRemote({
    TvDiscovery? discovery,
    Future<List<TvDevice>>? scan,
    bool? reduceMotion,
  }) {
    if (_leaving) return;
    _leaving = true;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        transitionDuration:
            (reduceMotion ?? MediaQuery.disableAnimationsOf(context))
                ? Duration.zero
                : const Duration(milliseconds: 240),
        pageBuilder: (context, animation, secondaryAnimation) => RemoteScreen(
          settings: widget.settings,
          discovery: discovery ?? widget.discovery,
          initialDiscovery: scan,
          sharedMedia: widget.sharedMedia,
        ),
        transitionsBuilder: (context, animation, secondaryAnimation, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final highContrast = widget.settings.highContrast;
    final background = highContrast
        ? theme.colorScheme.surface
        : dark
            ? const Color(0xFF202127)
            : const Color(0xFFE5E5E8);
    final foreground = highContrast
        ? theme.colorScheme.onSurface
        : dark
            ? const Color(0xFFF5F5F7)
            : const Color(0xFF17171B);
    final accent = highContrast
        ? theme.colorScheme.primary
        : dark
            ? const Color(0xFFFF719A)
            : _pink;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
          .copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: background,
      ),
      child: Scaffold(
        backgroundColor: background,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final height = constraints.maxHeight;
                  final artworkSize = math
                      .min(
                        constraints.maxWidth - 40,
                        height * 0.39,
                      )
                      .clamp(0.0, 320.0)
                      .toDouble();
                  return AnimatedSwitcher(
                    duration: reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 220),
                    child: SingleChildScrollView(
                      key: ValueKey(_searching),
                      padding: EdgeInsets.fromLTRB(24, height * 0.19, 24, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Center(
                            child: SizedBox.square(
                              dimension: artworkSize,
                              child: RepaintBoundary(
                                child: CustomPaint(
                                  painter: _SplashArtwork(
                                    searching: _searching,
                                    foreground: foreground,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(height: height * 0.035),
                          Semantics(
                            header: true,
                            liveRegion: _searching,
                            child: Text(
                              _searching
                                  ? 'Searching your network for smart TVs…'
                                  : 'Control your smart TV with your phone',
                              style: theme.textTheme.headlineSmall?.copyWith(
                                color: foreground,
                                fontWeight: FontWeight.w700,
                                height: 1.2,
                                letterSpacing: -0.35,
                              ),
                            ),
                          ),
                          SizedBox(height: height * 0.10),
                          Center(
                            child: _searching
                                ? ExcludeSemantics(
                                    child: SizedBox.square(
                                      dimension: 40,
                                      child: CircularProgressIndicator(
                                        color: accent,
                                        strokeWidth: 2.5,
                                        strokeCap: StrokeCap.round,
                                        value: reduceMotion ? 0.75 : null,
                                      ),
                                    ),
                                  )
                                : OutlinedButton(
                                    onPressed: _getStarted,
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: foreground,
                                      side: BorderSide(color: accent),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(9),
                                      ),
                                      minimumSize: const Size(196, 48),
                                      textStyle: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    child: const Text('Get Started'),
                                  ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SplashArtwork extends CustomPainter {
  const _SplashArtwork({required this.searching, required this.foreground});

  final bool searching;
  final Color foreground;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.save();
    canvas.scale(size.width / 280, size.height / 280);
    const center = Offset(140, 140);
    final halo = Paint()..color = foreground.withValues(alpha: 0.035);
    for (final radius in searching ? [128.0, 96.0, 64.0] : [126.0]) {
      canvas.drawCircle(center, radius, halo);
    }
    if (searching) {
      _drawRemote(canvas, center, 0);
    } else {
      _drawTv(canvas);
      _drawRemote(canvas, const Offset(186, 183), 0.14);
    }
    canvas.restore();
  }

  void _drawTv(Canvas canvas) {
    const frame = Rect.fromLTWH(8, 45, 264, 151);
    final bezel = RRect.fromRectAndRadius(frame, const Radius.circular(7));
    canvas.drawShadow(Path()..addRRect(bezel), Colors.black, 9, true);
    canvas.drawRRect(bezel, Paint()..color = const Color(0xFF17171B));

    final screen = RRect.fromRectAndRadius(
      frame.deflate(5),
      const Radius.circular(3),
    );
    canvas.drawRRect(
      screen,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFF326C), Color(0xFF9E0C3E)],
        ).createShader(screen.outerRect),
    );

    final tile = Paint()..color = const Color(0x45FFFFFF);
    for (var row = 0; row < 3; row++) {
      for (var column = 0; column < 6; column++) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(41 + column * 35, 82 + row * 29, 24, 20),
            const Radius.circular(5),
          ),
          tile,
        );
      }
    }
  }

  void _drawRemote(Canvas canvas, Offset center, double tilt) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(tilt);
    const rect = Rect.fromLTWH(-25, -45, 50, 90);
    final body = RRect.fromRectAndRadius(rect, const Radius.circular(11));
    canvas.drawShadow(Path()..addRRect(body), Colors.black, 8, true);
    canvas.drawRRect(
      body,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF32353D), Color(0xFF181A20)],
        ).createShader(rect),
    );
    final button = Paint()..color = const Color(0xFFB6BAC6);
    canvas.drawCircle(
        Offset.zero, 13, Paint()..color = const Color(0xFF1B1D23));
    canvas.drawCircle(Offset.zero, 2, button);
    for (final point in const [
      Offset(0, -9),
      Offset(0, 9),
      Offset(-9, 0),
      Offset(9, 0),
    ]) {
      canvas.drawCircle(point, 1.1, button);
    }
    canvas.drawCircle(
        const Offset(0, -27), 2, Paint()..color = const Color(0xFFED4677));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SplashArtwork oldDelegate) =>
      searching != oldDelegate.searching ||
      foreground != oldDelegate.foreground;
}

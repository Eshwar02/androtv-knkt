import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/google_tv_protocol.dart';
import '../ui/liquid_glass.dart';
import 'flick_detector.dart';
import 'gyro_pointer.dart';

/// Gesture surface for presentations: swipe left for next slide, swipe right
/// for previous, tap to advance. Optionally detects gyroscope flicks.
class PresenterPad extends StatefulWidget {
  const PresenterPad({
    required this.onKey,
    this.gyroscope,
    super.key,
  });

  final ValueChanged<RemoteKey> onKey;
  final Stream<GyroSample>? gyroscope;

  @override
  State<PresenterPad> createState() => _PresenterPadState();
}

class _PresenterPadState extends State<PresenterPad> {
  final _flickDetector = FlickDetector();
  final _clock = Stopwatch()..start();
  StreamSubscription<GyroSample>? _gyroSubscription;

  int? _pointer;
  double _dx = 0;
  double _dy = 0;
  Duration _downAt = Duration.zero;
  bool _handled = false;

  @override
  void initState() {
    super.initState();
    _subscribeGyro();
  }

  @override
  void didUpdateWidget(covariant PresenterPad oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.gyroscope != widget.gyroscope) {
      _gyroSubscription?.cancel();
      _gyroSubscription = null;
      _flickDetector.reset();
      _subscribeGyro();
    }
  }

  void _subscribeGyro() {
    final stream = widget.gyroscope;
    if (stream == null) return;
    _gyroSubscription = stream.listen(
      (sample) {
        final key = _flickDetector.addSample(sample.z, _clock.elapsed);
        if (key != null) _emit(key);
      },
      onError: (_) {},
    );
  }

  void _emit(RemoteKey key) {
    widget.onKey(key);
    HapticFeedback.selectionClick();
  }

  void _onPointerDown(PointerDownEvent event) {
    if (_pointer != null) return;
    _pointer = event.pointer;
    _dx = 0;
    _dy = 0;
    _downAt = _clock.elapsed;
    _handled = false;
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (event.pointer != _pointer || _handled) return;
    _dx += event.delta.dx;
    _dy += event.delta.dy;
    if (_dx.abs() >= 56 && _dx.abs() > _dy.abs()) {
      _emit(_dx < 0 ? RemoteKey.pageDown : RemoteKey.pageUp);
      _handled = true;
    }
  }

  void _onPointerUp(PointerUpEvent event) {
    if (event.pointer != _pointer) return;
    final quickTap = !_handled &&
        _dx.abs() < 14 &&
        _dy.abs() < 14 &&
        _clock.elapsed - _downAt < const Duration(milliseconds: 300);
    _pointer = null;
    if (quickTap) _emit(RemoteKey.pageDown);
  }

  void _onPointerCancel(PointerCancelEvent event) {
    if (event.pointer == _pointer) _pointer = null;
  }

  @override
  void dispose() {
    _gyroSubscription?.cancel();
    _flickDetector.reset();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = LiquidGlassPalette.of(context);
    final textTheme = Theme.of(context).textTheme;
    final airFlickActive = widget.gyroscope != null;
    return Semantics(
      label:
          'Presenter pad. Swipe left for next slide, right for previous, tap to advance.',
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: _onPointerDown,
        onPointerMove: _onPointerMove,
        onPointerUp: _onPointerUp,
        onPointerCancel: _onPointerCancel,
        child: GlassSurface(
          borderRadius: BorderRadius.circular(24),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final maxWidth =
                  constraints.maxWidth > 32 ? constraints.maxWidth - 32 : 0.0;
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: maxWidth),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            airFlickActive
                                ? Icons.screen_rotation
                                : Icons.swap_horiz,
                            size: 44,
                            color: palette.purple,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Swipe to change slides',
                            maxLines: 2,
                            textAlign: TextAlign.center,
                            style: textTheme.titleMedium?.copyWith(
                              color: palette.text,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            airFlickActive
                                ? 'Air flick · tap to advance'
                                : 'Left next · Right previous · Tap advance',
                            maxLines: 2,
                            textAlign: TextAlign.center,
                            style: textTheme.bodySmall?.copyWith(
                              color: palette.mutedText,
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
        ),
      ),
    );
  }
}

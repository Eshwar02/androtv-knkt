import 'dart:async';

import 'package:flutter/material.dart';

import '../services/google_tv_protocol.dart';
import '../ui/haptics.dart';
import '../ui/remote_glass.dart';
import 'gyro_pointer.dart';
import 'motion_mapper.dart';

/// Touch surface that turns swipes into D-pad keys, taps into Select and
/// two-finger drags into page scrolling. Optionally consumes a gyroscope
/// stream for air-mouse navigation.
class InputPad extends StatefulWidget {
  const InputPad({
    required this.onKey,
    this.gyroscope,
    super.key,
  });

  final ValueChanged<RemoteKey> onKey;
  final Stream<GyroSample>? gyroscope;

  @override
  State<InputPad> createState() => _InputPadState();
}

class _InputPadState extends State<InputPad> {
  final _touchMapper = MotionMapper();
  final _gyroMapper = MotionMapper(directionLock: false);
  final _scrollMapper = PageMapper();
  final _clock = Stopwatch()..start();
  final _pointers = <int>{};
  StreamSubscription<GyroSample>? _gyroSubscription;

  Offset _travel = Offset.zero;
  Duration _downAt = Duration.zero;
  bool _singleTapCandidate = false;

  @override
  void initState() {
    super.initState();
    _subscribeGyro();
  }

  @override
  void didUpdateWidget(covariant InputPad oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.gyroscope != widget.gyroscope) {
      _gyroSubscription?.cancel();
      _gyroSubscription = null;
      _gyroMapper.reset();
      _subscribeGyro();
    }
  }

  void _subscribeGyro() {
    final stream = widget.gyroscope;
    if (stream == null) return;
    _gyroSubscription = stream.listen(
      (sample) {
        final delta = GyroPointer.delta(sample);
        if (delta == null) return;
        final key = _gyroMapper.addDelta(
          delta.dx,
          delta.dy,
          _clock.elapsed,
        );
        if (key != null) _emit(key);
      },
      onError: (_) {},
    );
  }

  void _emit(RemoteKey key) {
    widget.onKey(key);
    Haptics.tap();
  }

  void _onPointerDown(PointerDownEvent event) {
    if (_pointers.isEmpty) {
      _travel = Offset.zero;
      _downAt = _clock.elapsed;
      _singleTapCandidate = true;
      _touchMapper.endGesture();
    } else {
      _singleTapCandidate = false;
      _touchMapper.endGesture();
      _scrollMapper.endGesture();
    }
    _pointers.add(event.pointer);
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (_pointers.length == 1) {
      _travel += event.delta;
      final key = _touchMapper.addDelta(
        event.delta.dx,
        event.delta.dy,
        _clock.elapsed,
      );
      if (key != null) _emit(key);
    } else if (_pointers.length == 2) {
      final key = _scrollMapper.addDelta(
        event.delta.dy * 0.5,
        _clock.elapsed,
      );
      if (key != null) _emit(key);
    }
  }

  void _onPointerUp(PointerUpEvent event) {
    final wasSingle = _pointers.length == 1;
    _pointers.remove(event.pointer);
    if (wasSingle &&
        _singleTapCandidate &&
        _travel.distance < 14 &&
        _clock.elapsed - _downAt < const Duration(milliseconds: 300)) {
      _emit(RemoteKey.dpadCenter);
    }
    if (_pointers.isEmpty) _finishGesture();
  }

  void _onPointerCancel(PointerCancelEvent event) {
    _pointers.remove(event.pointer);
    _singleTapCandidate = false;
    if (_pointers.isEmpty) _finishGesture();
  }

  void _finishGesture() {
    _touchMapper.endGesture();
    _scrollMapper.endGesture();
    _singleTapCandidate = false;
  }

  @override
  void dispose() {
    _gyroSubscription?.cancel();
    _touchMapper.reset();
    _gyroMapper.reset();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final airMouseActive = widget.gyroscope != null;
    return Semantics(
      label:
          'Trackpad. Swipe to move, tap to select, two fingers to scroll pages.',
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: _onPointerDown,
        onPointerMove: _onPointerMove,
        onPointerUp: _onPointerUp,
        onPointerCancel: _onPointerCancel,
        child: RemoteGlassSurface(
          radius: 26,
          child: CustomPaint(
            painter:
                _TrackpadDots(colorScheme.onSurface.withValues(alpha: 0.10)),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      airMouseActive ? Icons.screen_rotation : Icons.touch_app,
                      size: 40,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(height: 12),
                    Text('Swipe to navigate', style: textTheme.titleMedium),
                    const SizedBox(height: 4),
                    Text(
                      airMouseActive
                          ? 'Air mouse active · tap to select'
                          : 'Tap to select · two fingers to scroll pages',
                      textAlign: TextAlign.center,
                      style: textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TrackpadDots extends CustomPainter {
  const _TrackpadDots(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (var x = 18.0; x < size.width - 8; x += 23) {
      for (var y = 18.0; y < size.height - 8; y += 23) {
        canvas.drawCircle(Offset(x, y), 1.65, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_TrackpadDots oldDelegate) => color != oldDelegate.color;
}

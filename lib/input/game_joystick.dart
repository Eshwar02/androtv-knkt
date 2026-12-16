import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/google_tv_protocol.dart';

/// Virtual gamepad joystick that translates drag direction into held D-pad
/// game keys (including diagonals). Works without any phone sensors.
class GameJoystick extends StatefulWidget {
  const GameJoystick({
    required this.onDirectionChanged,
    this.size = 200,
    super.key,
  });

  final ValueChanged<RemoteKey?> onDirectionChanged;
  final double size;

  @override
  State<GameJoystick> createState() => _GameJoystickState();
}

class _GameJoystickState extends State<GameJoystick> {
  Offset _drag = Offset.zero;
  RemoteKey? _direction;

  double _maxRadiusFor(double side) =>
      math.max(1, side / 2 - math.min(36.0, side * 0.18) - 4);

  void _updateDrag(Offset localPosition, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final side = math.min(size.width, size.height);
    final maxRadius = _maxRadiusFor(side);
    var vector = localPosition - center;
    final distance = vector.distance;
    if (distance > maxRadius) {
      vector = vector / distance * maxRadius;
    }
    RemoteKey? next;
    if (distance >= maxRadius * 0.32) {
      final degrees = math.atan2(vector.dy, vector.dx) * 180 / math.pi;
      final sector = (((degrees + 382.5) % 360) / 45).floor() % 8;
      next = switch (sector) {
        0 => RemoteKey.dpadRight,
        1 => RemoteKey.dpadDownRight,
        2 => RemoteKey.dpadDown,
        3 => RemoteKey.dpadDownLeft,
        4 => RemoteKey.dpadLeft,
        5 => RemoteKey.dpadUpLeft,
        6 => RemoteKey.dpadUp,
        _ => RemoteKey.dpadUpRight,
      };
    }
    setState(() => _drag = vector);
    if (next != _direction) {
      _direction = next;
      widget.onDirectionChanged(next);
    }
  }

  void _release() {
    if (_direction != null) {
      _direction = null;
      widget.onDirectionChanged(null);
    }
    if (_drag != Offset.zero && mounted) {
      setState(() => _drag = Offset.zero);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final thumbSize = math.min(72.0, widget.size * 0.36);
    final arrowColor = colorScheme.onSurfaceVariant.withValues(alpha: 0.55);
    final active = _direction != null;
    return Semantics(
      label: 'Game joystick. Drag to move up, down, left, right or diagonal.',
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = constraints.biggest;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (details) => _updateDrag(details.localPosition, size),
              onPanUpdate: (details) =>
                  _updateDrag(details.localPosition, size),
              onPanEnd: (_) => _release(),
              onPanCancel: _release,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: colorScheme.surfaceContainerHighest,
                      border: Border.all(
                        color: active
                            ? colorScheme.primary
                            : colorScheme.outlineVariant,
                        width: active ? 2.5 : 1.5,
                      ),
                    ),
                  ),
                  Align(
                    alignment: const Alignment(0, -0.72),
                    child: Icon(Icons.keyboard_arrow_up, color: arrowColor),
                  ),
                  Align(
                    alignment: const Alignment(0, 0.72),
                    child: Icon(Icons.keyboard_arrow_down, color: arrowColor),
                  ),
                  Align(
                    alignment: const Alignment(-0.72, 0),
                    child: Icon(Icons.keyboard_arrow_left, color: arrowColor),
                  ),
                  Align(
                    alignment: const Alignment(0.72, 0),
                    child: Icon(Icons.keyboard_arrow_right, color: arrowColor),
                  ),
                  Transform.translate(
                    offset: _drag,
                    child: Container(
                      width: thumbSize,
                      height: thumbSize,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: active
                            ? colorScheme.primary
                            : colorScheme.primaryContainer,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.22),
                            blurRadius: 8,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Icon(
                        Icons.drag_indicator,
                        color: active
                            ? colorScheme.onPrimary
                            : colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

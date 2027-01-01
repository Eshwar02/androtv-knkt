import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import 'liquid_glass.dart';

/// A single sliding selection painted behind equally spaced dock buttons.
class DockSelectionTrack extends StatefulWidget {
  const DockSelectionTrack({
    required this.index,
    required this.slots,
    required this.child,
    super.key,
  }) : assert(index >= 0 && index < slots);

  final int index;
  final int slots;
  final Widget child;

  @override
  State<DockSelectionTrack> createState() => _DockSelectionTrackState();
}

class _DockSelectionTrackState extends State<DockSelectionTrack>
    with SingleTickerProviderStateMixin {
  late final _position = AnimationController.unbounded(
    vsync: this,
    value: widget.index.toDouble(),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _position.value = widget.index.toDouble();
    }
  }

  @override
  void didUpdateWidget(DockSelectionTrack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index == oldWidget.index) return;
    final target = widget.index.toDouble();
    if (MediaQuery.disableAnimationsOf(context)) {
      _position.value = target;
    } else {
      _position.animateWith(SpringSimulation(
        const SpringDescription(mass: 1, stiffness: 520, damping: 42),
        _position.value,
        target,
        _position.velocity,
      ));
    }
  }

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _DockLensPainter(
                  position: _position,
                  slots: widget.slots,
                  rtl: Directionality.of(context) == TextDirection.rtl,
                  dark: theme.brightness == Brightness.dark,
                  contrast: LiquidGlassTheme.isHighContrast(context),
                  accent: theme.colorScheme.primary,
                  surface: theme.colorScheme.primaryContainer,
                ),
              ),
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}

class _DockLensPainter extends CustomPainter {
  _DockLensPainter({
    required this.position,
    required this.slots,
    required this.rtl,
    required this.dark,
    required this.contrast,
    required this.accent,
    required this.surface,
  }) : super(repaint: position);

  final AnimationController position;
  final int slots;
  final bool rtl;
  final bool dark;
  final bool contrast;
  final Color accent;
  final Color surface;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= slots * 4 || size.height <= 8) return;
    final cell = size.width / slots;
    final index = position.value.clamp(0.0, slots - 1.0);
    final center = ((rtl ? slots - 1 - index : index) + 0.5) * cell;
    final stretch = (position.velocity.abs() * 0.0035).clamp(0.0, 0.12);
    final halfWidth = math.min(
      (cell - 4) * (1 + stretch) / 2,
      math.min(center, size.width - center) - 1,
    );
    final rect = Rect.fromCenter(
      center: Offset(center, size.height / 2),
      width: halfWidth * 2,
      height: size.height - 2,
    );
    final pill =
        RRect.fromRectAndRadius(rect, Radius.circular(rect.height / 2));
    final paint = Paint()..color = surface;
    canvas.drawRRect(pill, paint);
    canvas.drawRRect(
      pill.deflate(0.65),
      paint
        ..color =
            contrast ? accent : accent.withValues(alpha: dark ? 0.62 : 0.37)
        ..style = PaintingStyle.stroke
        ..strokeWidth = contrast ? 1.6 : 1,
    );
  }

  @override
  bool shouldRepaint(_DockLensPainter old) =>
      old.position != position ||
      old.slots != slots ||
      old.rtl != rtl ||
      old.dark != dark ||
      old.contrast != contrast ||
      old.accent != accent ||
      old.surface != surface;
}

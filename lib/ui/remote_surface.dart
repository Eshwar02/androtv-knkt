import 'package:flutter/material.dart';

import 'liquid_glass.dart';

/// An opaque panel for groups of remote controls and pickers.
class RemoteSurface extends StatelessWidget {
  const RemoteSurface({
    required this.child,
    this.radius = 22,
    this.padding = EdgeInsets.zero,
    super.key,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final contrast = LiquidGlassTheme.isHighContrast(context);
    return Material(
      color: contrast ? colors.surface : colors.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
        side: BorderSide(
            color: contrast ? colors.outline : colors.outlineVariant),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:glass_kit/glass_kit.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart' as renderer;

import 'liquid_glass.dart';

/// A single clipped blur for glass panels and the floating navigation dock.
class RemoteGlassSurface extends StatelessWidget {
  const RemoteGlassSurface({
    required this.child,
    this.radius = 26,
    this.padding = EdgeInsets.zero,
    this.blur = false,
    this.refract = false,
    super.key,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final bool blur;
  final bool refract;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final contrast = LiquidGlassTheme.isHighContrast(context);
    final scheme = theme.colorScheme;
    final rim = BorderRadius.circular(radius);
    if (!contrast && refract && ui.ImageFilter.isShaderFilterSupported) {
      return renderer.LiquidGlass.withOwnLayer(
        shape: renderer.LiquidRoundedRectangle(borderRadius: radius),
        settings: renderer.LiquidGlassSettings(
          glassColor: dark ? const Color(0x80222630) : const Color(0xA8FFFFFF),
          blur: 8,
          thickness: 9,
          lightIntensity: 0.34,
          chromaticAberration: 0,
          saturation: 1.15,
        ),
        child: Padding(padding: padding, child: child),
      );
    }
    if (!contrast && blur) {
      return GlassContainer.frostedGlass(
        borderRadius: rim,
        borderColor: Colors.white.withValues(alpha: dark ? 0.25 : 0.82),
        color: dark ? const Color(0xD0232630) : const Color(0xDCEEF1F7),
        blur: 14,
        frostedOpacity: 0.018,
        padding: padding,
        child: child,
      );
    }
    final glass = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: rim,
        color: contrast ? scheme.surface : null,
        border: Border.all(
          color: contrast
              ? scheme.outline
              : Colors.white.withValues(alpha: dark ? 0.19 : 0.86),
        ),
        gradient: contrast
            ? null
            : LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: dark
                    ? const [
                        Color(0xB82D3037),
                        Color(0xDC111217),
                        Color(0xEE1C2027)
                      ]
                    : const [
                        Color(0xE9FFFFFF),
                        Color(0xAFE4E9F1),
                        Color(0xE8FFFFFF)
                      ],
              ),
      ),
      child: Padding(padding: padding, child: child),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: rim,
        boxShadow: [
          if (!contrast)
            BoxShadow(
              blurRadius: 15,
              offset: const Offset(0, 5),
              color: Colors.black.withValues(alpha: dark ? 0.46 : 0.12),
            ),
        ],
      ),
      child: glass,
    );
  }
}

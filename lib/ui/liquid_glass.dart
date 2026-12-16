import 'package:flutter/material.dart';

/// Marks the app's high-contrast mode and lets glass surfaces fall back to
/// crisp, solid, strongly bordered controls for accessibility.
@immutable
class LiquidGlassTheme extends ThemeExtension<LiquidGlassTheme> {
  const LiquidGlassTheme({this.highContrast = false});

  final bool highContrast;

  static bool isHighContrast(BuildContext context) =>
      Theme.of(context).extension<LiquidGlassTheme>()?.highContrast ?? false;

  @override
  LiquidGlassTheme copyWith({bool? highContrast}) =>
      LiquidGlassTheme(highContrast: highContrast ?? this.highContrast);

  @override
  LiquidGlassTheme lerp(LiquidGlassTheme? other, double t) {
    if (other == null) return this;
    return LiquidGlassTheme(
      highContrast: t < 0.5 ? highContrast : other.highContrast,
    );
  }
}

enum GlassTone { neutral, purple, orange }

/// Colour palette and helpers for the liquid-glass controls.
class LiquidGlassPalette {
  const LiquidGlassPalette({
    required this.dark,
    required this.highContrast,
    required this.text,
    required this.mutedText,
    required this.purple,
    required this.purpleDeep,
    required this.purpleGlow,
    required this.orange,
    required this.orangeDeep,
    required this.orangeGlow,
    required this.glassTop,
    required this.glassBottom,
    required this.border,
    required this.borderSoft,
    required this.shadow,
    required this.hcNeutralFill,
    required this.hcAccentFill,
    required this.hcBorder,
    required this.hcNeutralInk,
    required this.hcAccentInk,
  });

  final bool dark;
  final bool highContrast;
  final Color text;
  final Color mutedText;
  final Color purple;
  final Color purpleDeep;
  final Color purpleGlow;
  final Color orange;
  final Color orangeDeep;
  final Color orangeGlow;
  final Color glassTop;
  final Color glassBottom;
  final Color border;
  final Color borderSoft;
  final Color shadow;
  final Color hcNeutralFill;
  final Color hcAccentFill;
  final Color hcBorder;
  final Color hcNeutralInk;
  final Color hcAccentInk;

  factory LiquidGlassPalette.of(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final highContrast = LiquidGlassTheme.isHighContrast(context);

    if (highContrast) {
      return LiquidGlassPalette(
        dark: dark,
        highContrast: true,
        text: scheme.onSurface,
        mutedText: scheme.onSurface,
        purple: scheme.primary,
        purpleDeep: scheme.primary,
        purpleGlow: scheme.primary,
        orange: scheme.primary,
        orangeDeep: scheme.primary,
        orangeGlow: scheme.primary,
        glassTop: scheme.surface,
        glassBottom: scheme.surface,
        border: scheme.outline,
        borderSoft: scheme.outline,
        shadow: Colors.transparent,
        hcNeutralFill: scheme.surface,
        hcAccentFill: scheme.primary,
        hcBorder: scheme.onSurface,
        hcNeutralInk: scheme.onSurface,
        hcAccentInk: scheme.onPrimary,
      );
    }

    if (dark) {
      return const LiquidGlassPalette(
        dark: true,
        highContrast: false,
        text: Color(0xFFFAF5FF),
        mutedText: Color(0xFFD8C7F0),
        purple: Color(0xFFB06CFF),
        purpleDeep: Color(0xFF6D28D9),
        purpleGlow: Color(0xFFA855F7),
        orange: Color(0xFFFF9B4D),
        orangeDeep: Color(0xFFEA580C),
        orangeGlow: Color(0xFFFF7A2F),
        glassTop: Color(0x38FFFFFF),
        glassBottom: Color(0x8A3B1C6B),
        border: Color(0x59FFFFFF),
        borderSoft: Color(0x40C4A3FF),
        shadow: Color(0xA605010F),
        hcNeutralFill: Colors.black,
        hcAccentFill: Colors.yellow,
        hcBorder: Colors.white,
        hcNeutralInk: Colors.white,
        hcAccentInk: Colors.black,
      );
    }

    return const LiquidGlassPalette(
      dark: false,
      highContrast: false,
      text: Color(0xFF2A1248),
      mutedText: Color(0xFF6B4A8E),
      purple: Color(0xFF9B5CF6),
      purpleDeep: Color(0xFF6D28D9),
      purpleGlow: Color(0xFF8B5CF6),
      orange: Color(0xFFFF9A4A),
      orangeDeep: Color(0xFFEA580C),
      orangeGlow: Color(0xFFFF8A3D),
      glassTop: Color(0xCCFFFFFF),
      glassBottom: Color(0x99EADDFF),
      border: Color(0xE6FFFFFF),
      borderSoft: Color(0x387C3AED),
      shadow: Color(0x335B21B6),
      hcNeutralFill: Colors.white,
      hcAccentFill: Colors.black,
      hcBorder: Colors.black,
      hcNeutralInk: Colors.black,
      hcAccentInk: Colors.white,
    );
  }

  Color foregroundFor({GlassTone tone = GlassTone.neutral, Color? accent}) {
    if (highContrast) {
      return tone != GlassTone.neutral || accent != null
          ? hcAccentInk
          : hcNeutralInk;
    }
    return tone != GlassTone.neutral || accent != null ? Colors.white : text;
  }
}

/// Static low-cost background: deep purple + warm orange glows with no runtime
/// blur filters, so it stays smooth on low-end phones.
class LiquidGlassBackground extends StatelessWidget {
  const LiquidGlassBackground({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidGlassPalette.of(context);
    final scheme = Theme.of(context).colorScheme;
    if (palette.highContrast) {
      return ColoredBox(color: scheme.surface, child: child);
    }
    final colors = palette.dark
        ? const [Color(0xFF120822), Color(0xFF241046), Color(0xFF3A1437)]
        : const [Color(0xFFF8F3FF), Color(0xFFF1E4FF), Color(0xFFFFF0E4)];
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: Stack(
            fit: StackFit.expand,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: colors,
                    stops: const [0, 0.55, 1],
                  ),
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(-1.05, -1.0),
                    radius: 1.25,
                    colors: [
                      palette.purpleGlow.withValues(
                        alpha: palette.dark ? 0.30 : 0.16,
                      ),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(1.05, 0.95),
                    radius: 1.2,
                    colors: [
                      palette.orangeGlow.withValues(
                        alpha: palette.dark ? 0.22 : 0.14,
                      ),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        child,
      ],
    );
  }
}

/// Frosted glass surface with glossy highlights, soft edges and subtle glow.
/// Uses layered gradients instead of a `BackdropFilter` for smooth rendering.
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(24)),
    this.tone = GlassTone.neutral,
    this.pressed = false,
    this.customAccent,
    this.padding = EdgeInsets.zero,
    super.key,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final GlassTone tone;
  final bool pressed;
  final Color? customAccent;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidGlassPalette.of(context);
    final scheme = Theme.of(context).colorScheme;

    if (palette.highContrast) {
      final hasAccent = tone != GlassTone.neutral || customAccent != null;
      final fill = hasAccent ? palette.hcAccentFill : palette.hcNeutralFill;
      return DecoratedBox(
        decoration: BoxDecoration(
          color: pressed ? scheme.primary.withValues(alpha: 0.85) : fill,
          borderRadius: borderRadius,
          border: Border.all(color: palette.hcBorder, width: 2.2),
        ),
        child: Padding(padding: padding, child: child),
      );
    }

    final Color? accent = customAccent ??
        switch (tone) {
          GlassTone.purple => palette.purple,
          GlassTone.orange => palette.orange,
          GlassTone.neutral => null,
        };
    final Color top;
    final Color bottom;
    final Color border;
    final Color glow;
    if (accent != null) {
      final deep = switch (tone) {
        GlassTone.orange => palette.orangeDeep,
        _ => palette.purpleDeep,
      };
      top = Color.lerp(accent, Colors.white, pressed ? 0.18 : 0.10)!;
      bottom = Color.lerp(accent, deep, 0.82)!;
      border = Colors.white.withValues(alpha: 0.46);
      glow = customAccent ??
          switch (tone) {
            GlassTone.orange => palette.orangeGlow,
            _ => palette.purpleGlow,
          };
    } else {
      top = pressed
          ? Color.lerp(palette.glassTop, Colors.white, 0.12)!
          : palette.glassTop;
      bottom = pressed
          ? Color.lerp(palette.glassBottom, palette.purpleDeep, 0.16)!
          : palette.glassBottom;
      border = palette.border;
      glow = palette.purpleGlow;
    }

    final shadows = <BoxShadow>[
      if (!pressed)
        BoxShadow(
          color: palette.shadow,
          blurRadius: 16,
          offset: const Offset(0, 8),
          spreadRadius: -6,
        ),
      if (!pressed)
        BoxShadow(
          color: glow.withValues(alpha: palette.dark ? 0.26 : 0.18),
          blurRadius: 20,
          spreadRadius: -7,
          offset: const Offset(0, 4),
        ),
      if (pressed)
        BoxShadow(
          color: glow.withValues(alpha: 0.18),
          blurRadius: 10,
          spreadRadius: -4,
        ),
    ];

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [top, bottom],
        ),
        border: Border.all(color: border, width: 1.2),
        boxShadow: shadows,
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.white.withValues(alpha: pressed ? 0.24 : 0.34),
                        Colors.white.withValues(alpha: 0),
                        Colors.white.withValues(alpha: 0.04),
                      ],
                      stops: const [0, 0.48, 1],
                    ),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(-0.65, -0.9),
                      radius: 1.15,
                      colors: [
                        Colors.white.withValues(alpha: pressed ? 0.2 : 0.3),
                        Colors.transparent,
                      ],
                      stops: const [0, 0.6],
                    ),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: borderRadius,
                    border: Border.all(
                      color: Colors.white.withValues(
                        alpha: palette.dark ? 0.16 : 0.55,
                      ),
                      width: 1,
                    ),
                  ),
                ),
              ),
            ),
            Padding(padding: padding, child: child),
          ],
        ),
      ),
    );
  }
}

/// Tappable glass button with a subtle press scale and accessible tooltip.
class GlassButton extends StatefulWidget {
  const GlassButton({
    required this.onPressed,
    required this.child,
    this.semanticLabel,
    this.tooltip,
    this.borderRadius = const BorderRadius.all(Radius.circular(24)),
    this.tone = GlassTone.neutral,
    this.padding = EdgeInsets.zero,
    this.constraints,
    this.customAccent,
    super.key,
  });

  final VoidCallback? onPressed;
  final Widget child;
  final String? semanticLabel;
  final String? tooltip;
  final BorderRadius borderRadius;
  final GlassTone tone;
  final EdgeInsetsGeometry padding;
  final BoxConstraints? constraints;
  final Color? customAccent;

  @override
  State<GlassButton> createState() => _GlassButtonState();
}

class _GlassButtonState extends State<GlassButton> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value || !mounted) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final button = AnimatedScale(
      scale: _pressed ? 0.955 : 1,
      duration: const Duration(milliseconds: 90),
      curve: Curves.easeOut,
      child: GlassSurface(
        borderRadius: widget.borderRadius,
        tone: widget.tone,
        pressed: _pressed,
        customAccent: widget.customAccent,
        padding: widget.padding,
        child: ConstrainedBox(
          constraints: widget.constraints ??
              const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Opacity(opacity: enabled ? 1 : 0.45, child: widget.child),
        ),
      ),
    );

    final tooltip = widget.tooltip;
    final content = tooltip == null || tooltip.isEmpty
        ? button
        : Tooltip(message: tooltip, child: button);

    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.semanticLabel ?? tooltip,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? widget.onPressed : null,
        onTapDown: enabled ? (_) => _setPressed(true) : null,
        onTapUp: enabled ? (_) => _setPressed(false) : null,
        onTapCancel: enabled ? () => _setPressed(false) : null,
        child: content,
      ),
    );
  }
}

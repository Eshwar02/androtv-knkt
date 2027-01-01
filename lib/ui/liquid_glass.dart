import 'package:flutter/material.dart';

import 'haptics.dart';

/// Marks the app's high-contrast mode and lets controls fall back to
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

/// Colour palette and helpers for remote controls.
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
        glassTop: Color(0xFF353538),
        glassBottom: Color(0xFF252527),
        border: Color(0x1AFFFFFF),
        borderSoft: Color(0x26FFFFFF),
        shadow: Color(0xA6000000),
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
      glassTop: Color(0xFFFFFFFF),
      glassBottom: Color(0xFFF2F2F5),
      border: Color(0x12000000),
      borderSoft: Color(0x1A000000),
      shadow: Color(0x26000000),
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

/// Solid, battery-friendly background: pure black in dark mode and pure white
/// in light mode, with no runtime blur filters or gradients.
class LiquidGlassBackground extends StatelessWidget {
  const LiquidGlassBackground({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ColoredBox(
      color: dark ? Colors.black : Colors.white,
      child: child,
    );
  }
}

/// Solid surfaces for presenter, games and Cast controls.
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

    final accent = customAccent ??
        switch (tone) {
          GlassTone.purple => palette.purpleDeep,
          GlassTone.orange => palette.orangeDeep,
          GlassTone.neutral => null,
        };
    final surface = accent ?? scheme.surfaceContainerHigh;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: pressed ? Color.lerp(surface, scheme.onSurface, 0.12) : surface,
        borderRadius: borderRadius,
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

/// Tappable remote control with a subtle press scale and accessible tooltip.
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

  void _handleTap() {
    final callback = widget.onPressed;
    if (callback == null) return;
    Haptics.tap();
    callback();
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
        onTap: enabled ? _handleTap : null,
        onTapDown: enabled ? (_) => _setPressed(true) : null,
        onTapUp: enabled ? (_) => _setPressed(false) : null,
        onTapCancel: enabled ? () => _setPressed(false) : null,
        child: content,
      ),
    );
  }
}

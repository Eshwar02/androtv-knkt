import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../services/google_tv_protocol.dart';
import 'haptics.dart';
import 'liquid_glass.dart';

enum SoftTone { neutral, selected, danger }

/// Monochrome soft-remote colours for both light and dark themes.
class SoftControlPalette {
  const SoftControlPalette({
    required this.dark,
    required this.highContrast,
    required this.surfaceTop,
    required this.surfaceBottom,
    required this.pressedTop,
    required this.pressedBottom,
    required this.border,
    required this.shadow,
    required this.icon,
    required this.mutedIcon,
    required this.dangerTop,
    required this.dangerBottom,
    required this.dangerInk,
    required this.warning,
    required this.selectedTop,
    required this.selectedBottom,
    required this.selectedInk,
    required this.dialTop,
    required this.dialBottom,
    required this.dialBorder,
    required this.okTop,
    required this.okBottom,
    required this.okInk,
    required this.hcFill,
    required this.hcAccent,
    required this.hcInk,
    required this.hcAccentInk,
    required this.hcOutline,
  });

  final bool dark;
  final bool highContrast;
  final Color surfaceTop;
  final Color surfaceBottom;
  final Color pressedTop;
  final Color pressedBottom;
  final Color border;
  final Color shadow;
  final Color icon;
  final Color mutedIcon;
  final Color dangerTop;
  final Color dangerBottom;
  final Color dangerInk;
  final Color warning;
  final Color selectedTop;
  final Color selectedBottom;
  final Color selectedInk;
  final Color dialTop;
  final Color dialBottom;
  final Color dialBorder;
  final Color okTop;
  final Color okBottom;
  final Color okInk;
  final Color hcFill;
  final Color hcAccent;
  final Color hcInk;
  final Color hcAccentInk;
  final Color hcOutline;

  factory SoftControlPalette.of(BuildContext context) {
    final glass = LiquidGlassPalette.of(context);
    final scheme = Theme.of(context).colorScheme;
    if (glass.highContrast) {
      return SoftControlPalette(
        dark: glass.dark,
        highContrast: true,
        surfaceTop: scheme.surface,
        surfaceBottom: scheme.surface,
        pressedTop: scheme.primary.withValues(alpha: 0.85),
        pressedBottom: scheme.primary.withValues(alpha: 0.85),
        border: scheme.outline,
        shadow: Colors.transparent,
        icon: scheme.onSurface,
        mutedIcon: scheme.onSurface,
        dangerTop: scheme.primary,
        dangerBottom: scheme.primary,
        dangerInk: scheme.onPrimary,
        warning: scheme.primary,
        selectedTop: scheme.primary,
        selectedBottom: scheme.primary,
        selectedInk: scheme.onPrimary,
        dialTop: scheme.surface,
        dialBottom: scheme.surface,
        dialBorder: scheme.outline,
        okTop: scheme.surface,
        okBottom: scheme.surface,
        okInk: scheme.onSurface,
        hcFill: scheme.surface,
        hcAccent: scheme.primary,
        hcInk: scheme.onSurface,
        hcAccentInk: scheme.onPrimary,
        hcOutline: scheme.onSurface,
      );
    }

    if (glass.dark) {
      return const SoftControlPalette(
        dark: true,
        highContrast: false,
        surfaceTop: Color(0xFF353538),
        surfaceBottom: Color(0xFF252527),
        pressedTop: Color(0xFF424246),
        pressedBottom: Color(0xFF2D2D30),
        border: Color(0x1AFFFFFF),
        shadow: Color(0xA6000000),
        icon: Color(0xFFF5F5F7),
        mutedIcon: Color(0xFFC7C7CC),
        dangerTop: Color(0xFFFF5B4F),
        dangerBottom: Color(0xFFE0342B),
        dangerInk: Colors.white,
        warning: Color(0xFFFF9F0A),
        selectedTop: Color(0xFFF5F5F7),
        selectedBottom: Color(0xFFE5E5EA),
        selectedInk: Color(0xFF1C1C1E),
        dialTop: Color(0xFF303033),
        dialBottom: Color(0xFF222224),
        dialBorder: Color(0x1AFFFFFF),
        okTop: Color(0xFF3E3E42),
        okBottom: Color(0xFF2E2E31),
        okInk: Color(0xFFF5F5F7),
        hcFill: Colors.black,
        hcAccent: Colors.yellow,
        hcInk: Colors.white,
        hcAccentInk: Colors.black,
        hcOutline: Colors.white,
      );
    }

    return const SoftControlPalette(
      dark: false,
      highContrast: false,
      surfaceTop: Colors.white,
      surfaceBottom: Color(0xFFF2F2F5),
      pressedTop: Color(0xFFE8E8EC),
      pressedBottom: Color(0xFFDEDEE3),
      border: Color(0x12000000),
      shadow: Color(0x26000000),
      icon: Color(0xFF1C1C1E),
      mutedIcon: Color(0xFF636366),
      dangerTop: Color(0xFFFF5A4F),
      dangerBottom: Color(0xFFE03027),
      dangerInk: Colors.white,
      warning: Color(0xFFFF9500),
      selectedTop: Color(0xFF2C2C2E),
      selectedBottom: Color(0xFF1C1C1E),
      selectedInk: Colors.white,
      dialTop: Colors.white,
      dialBottom: Color(0xFFF1F1F4),
      dialBorder: Color(0x12000000),
      okTop: Colors.white,
      okBottom: Color(0xFFEDEDF0),
      okInk: Color(0xFF1C1C1E),
      hcFill: Colors.white,
      hcAccent: Colors.black,
      hcInk: Colors.black,
      hcAccentInk: Colors.white,
      hcOutline: Colors.black,
    );
  }

  Color foregroundFor(SoftTone tone) {
    if (highContrast) {
      return tone == SoftTone.neutral ? hcInk : hcAccentInk;
    }
    return switch (tone) {
      SoftTone.neutral => icon,
      SoftTone.selected => selectedInk,
      SoftTone.danger => dangerInk,
    };
  }
}

/// Soft matte surface used by the remote buttons.
class SoftSurface extends StatelessWidget {
  const SoftSurface({
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(24)),
    this.tone = SoftTone.neutral,
    this.pressed = false,
    this.padding = EdgeInsets.zero,
    this.width,
    this.height,
    super.key,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final SoftTone tone;
  final bool pressed;
  final EdgeInsetsGeometry padding;
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final palette = SoftControlPalette.of(context);
    final scheme = Theme.of(context).colorScheme;
    if (palette.highContrast) {
      final fill = switch (tone) {
        SoftTone.neutral =>
          pressed ? scheme.primary.withValues(alpha: 0.85) : palette.hcFill,
        SoftTone.selected => palette.hcAccent,
        SoftTone.danger => palette.hcAccent,
      };
      return DecoratedBox(
        decoration: BoxDecoration(
          color: fill,
          borderRadius: borderRadius,
          border: Border.all(color: palette.hcOutline, width: 2.2),
        ),
        child: Padding(padding: padding, child: child),
      );
    }

    final colors = switch (tone) {
      SoftTone.neutral => pressed
          ? [palette.pressedTop, palette.pressedBottom]
          : [palette.surfaceTop, palette.surfaceBottom],
      SoftTone.selected => [
          palette.selectedTop,
          palette.selectedBottom,
        ],
      SoftTone.danger => [palette.dangerTop, palette.dangerBottom],
    };
    final borderColor = switch (tone) {
      SoftTone.neutral => palette.border,
      SoftTone.selected => Colors.white.withValues(alpha: 0.16),
      SoftTone.danger => Colors.white.withValues(alpha: 0.24),
    };

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: colors,
        ),
        border: Border.all(color: borderColor, width: 1),
        boxShadow: [
          if (!pressed)
            BoxShadow(
              color: palette.shadow,
              blurRadius: 18,
              offset: const Offset(0, 7),
              spreadRadius: -4,
            ),
          if (!pressed)
            BoxShadow(
              color: Colors.white.withValues(
                alpha: palette.dark ? 0.045 : 0.72,
              ),
              blurRadius: 2,
              offset: const Offset(0, -1),
            ),
          if (pressed)
            BoxShadow(
              color: palette.shadow.withValues(alpha: 0.38),
              blurRadius: 8,
              offset: const Offset(0, 2),
              spreadRadius: -3,
            ),
        ],
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// Tappable soft button with press scale, tooltip, semantics and haptic click.
class SoftButton extends StatefulWidget {
  const SoftButton({
    required this.onPressed,
    required this.child,
    this.tooltip,
    this.semanticLabel,
    this.borderRadius = const BorderRadius.all(Radius.circular(999)),
    this.tone = SoftTone.neutral,
    this.padding = EdgeInsets.zero,
    this.constraints,
    super.key,
  });

  final VoidCallback? onPressed;
  final Widget child;
  final String? tooltip;
  final String? semanticLabel;
  final BorderRadius borderRadius;
  final SoftTone tone;
  final EdgeInsetsGeometry padding;
  final BoxConstraints? constraints;

  @override
  State<SoftButton> createState() => _SoftButtonState();
}

class _SoftButtonState extends State<SoftButton> {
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
      child: SoftSurface(
        borderRadius: widget.borderRadius,
        tone: widget.tone,
        pressed: _pressed,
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

/// Flat pressable area for segments embedded inside a soft pill surface.
class SoftTap extends StatefulWidget {
  const SoftTap({
    required this.onTap,
    required this.child,
    this.tooltip,
    this.semanticLabel,
    this.borderRadius = const BorderRadius.all(Radius.circular(999)),
    this.constraints,
    super.key,
  });

  final VoidCallback? onTap;
  final Widget child;
  final String? tooltip;
  final String? semanticLabel;
  final BorderRadius borderRadius;
  final BoxConstraints? constraints;

  @override
  State<SoftTap> createState() => _SoftTapState();
}

class _SoftTapState extends State<SoftTap> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value || !mounted) return;
    setState(() => _pressed = value);
  }

  void _handleTap() {
    final callback = widget.onTap;
    if (callback == null) return;
    Haptics.tap();
    callback();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    final content = AnimatedScale(
      scale: _pressed ? 0.92 : 1,
      duration: const Duration(milliseconds: 80),
      curve: Curves.easeOut,
      child: AnimatedOpacity(
        opacity: !enabled ? 0.4 : (_pressed ? 0.72 : 1),
        duration: const Duration(milliseconds: 80),
        child: ConstrainedBox(
          constraints: widget.constraints ??
              const BoxConstraints(minWidth: 44, minHeight: 44),
          child: Center(child: widget.child),
        ),
      ),
    );
    final tooltip = widget.tooltip;
    final withTooltip = tooltip == null || tooltip.isEmpty
        ? content
        : Tooltip(message: tooltip, child: content);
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
        child: withTooltip,
      ),
    );
  }
}

/// Cross-shaped soft D-pad matching the reference remote layout.
class SoftDpad extends StatelessWidget {
  const SoftDpad({
    required this.size,
    required this.onKey,
    super.key,
  });

  final double size;
  final ValueChanged<RemoteKey> onKey;

  @override
  Widget build(BuildContext context) {
    final palette = SoftControlPalette.of(context);
    final scheme = Theme.of(context).colorScheme;
    final iconColor = palette.icon;
    final arrowSize = size * 0.19;
    final centerSize = size * 0.30;
    final arm = size * 0.40;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: palette.highContrast
                  ? _SolidPlusPainter(
                      fill: scheme.surface,
                      stroke: scheme.onSurface,
                    )
                  : _SoftPlusPainter(
                      top: palette.dialTop,
                      bottom: palette.dialBottom,
                      border: palette.dialBorder,
                      shadow: palette.shadow,
                    ),
            ),
          ),
          _DpadZone(
            key: const Key('dpad-up'),
            label: 'Up',
            tooltip: 'Up',
            onTap: () => onKey(RemoteKey.dpadUp),
            left: (size - arm) / 2,
            top: size * 0.07,
            width: arm,
            height: size * 0.25,
            child: Icon(
              Icons.keyboard_arrow_up_rounded,
              color: iconColor,
              size: arrowSize * 1.15,
            ),
          ),
          _DpadZone(
            key: const Key('dpad-down'),
            label: 'Down',
            tooltip: 'Down',
            onTap: () => onKey(RemoteKey.dpadDown),
            left: (size - arm) / 2,
            top: size * 0.68,
            width: arm,
            height: size * 0.25,
            child: Icon(
              Icons.keyboard_arrow_down_rounded,
              color: iconColor,
              size: arrowSize * 1.15,
            ),
          ),
          _DpadZone(
            key: const Key('dpad-left'),
            label: 'Left',
            tooltip: 'Left',
            onTap: () => onKey(RemoteKey.dpadLeft),
            left: size * 0.07,
            top: (size - arm) / 2,
            width: size * 0.25,
            height: arm,
            child: Icon(
              Icons.keyboard_arrow_left_rounded,
              color: iconColor,
              size: arrowSize * 1.15,
            ),
          ),
          _DpadZone(
            key: const Key('dpad-right'),
            label: 'Right',
            tooltip: 'Right',
            onTap: () => onKey(RemoteKey.dpadRight),
            left: size * 0.68,
            top: (size - arm) / 2,
            width: size * 0.25,
            height: arm,
            child: Icon(
              Icons.keyboard_arrow_right_rounded,
              color: iconColor,
              size: arrowSize * 1.15,
            ),
          ),
          Positioned(
            left: (size - centerSize) / 2,
            top: (size - centerSize) / 2,
            width: centerSize,
            height: centerSize,
            child: SoftButton(
              key: const Key('dpad-ok'),
              tooltip: 'Select',
              semanticLabel: 'OK',
              borderRadius: BorderRadius.circular(999),
              tone: SoftTone.neutral,
              constraints: BoxConstraints.tightFor(
                width: centerSize,
                height: centerSize,
              ),
              onPressed: () => onKey(RemoteKey.dpadCenter),
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'OK',
                    maxLines: 1,
                    softWrap: false,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: palette.highContrast
                              ? palette.hcInk
                              : palette.okInk,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.4,
                        ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DpadZone extends StatefulWidget {
  const _DpadZone({
    required this.label,
    required this.tooltip,
    required this.onTap,
    required this.child,
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    super.key,
  });

  final String label;
  final String tooltip;
  final VoidCallback onTap;
  final Widget child;
  final double left;
  final double top;
  final double width;
  final double height;

  @override
  State<_DpadZone> createState() => _DpadZoneState();
}

class _DpadZoneState extends State<_DpadZone> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value || !mounted) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: widget.left,
      top: widget.top,
      width: widget.width,
      height: widget.height,
      child: Semantics(
        button: true,
        label: widget.label,
        child: Tooltip(
          message: widget.tooltip,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => _setPressed(true),
            onTapUp: (_) => _setPressed(false),
            onTapCancel: () => _setPressed(false),
            onTap: () {
              Haptics.tap();
              widget.onTap();
            },
            child: AnimatedScale(
              scale: _pressed ? 0.88 : 1,
              duration: const Duration(milliseconds: 80),
              curve: Curves.easeOut,
              child: Center(child: widget.child),
            ),
          ),
        ),
      ),
    );
  }
}

class _SoftPlusPainter extends CustomPainter {
  const _SoftPlusPainter({
    required this.top,
    required this.bottom,
    required this.border,
    required this.shadow,
  });

  final Color top;
  final Color bottom;
  final Color border;
  final Color shadow;

  Path _plusPath(Size size) {
    final side = math.min(size.width, size.height);
    final center = Offset(size.width / 2, size.height / 2);
    final arm = side * 0.42;
    final radius = Radius.circular(arm * 0.5);
    final horizontal = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: center,
            width: side,
            height: arm,
          ),
          radius,
        ),
      );
    final vertical = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: center,
            width: arm,
            height: side,
          ),
          radius,
        ),
      );
    return Path.combine(ui.PathOperation.union, horizontal, vertical);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final path = _plusPath(size);
    canvas.drawShadow(path, shadow, 8, false);
    final fill = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [top, bottom],
      ).createShader(Offset.zero & size);
    canvas.drawPath(path, fill);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = border,
    );
  }

  @override
  bool shouldRepaint(covariant _SoftPlusPainter oldDelegate) =>
      oldDelegate.top != top ||
      oldDelegate.bottom != bottom ||
      oldDelegate.border != border ||
      oldDelegate.shadow != shadow;
}

class _SolidPlusPainter extends CustomPainter {
  const _SolidPlusPainter({required this.fill, required this.stroke});

  final Color fill;
  final Color stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(size.width, size.height);
    final center = Offset(size.width / 2, size.height / 2);
    final arm = side * 0.42;
    final radius = Radius.circular(arm * 0.5);
    final horizontal = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: center, width: side, height: arm),
          radius,
        ),
      );
    final vertical = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: center, width: arm, height: side),
          radius,
        ),
      );
    final path = Path.combine(ui.PathOperation.union, horizontal, vertical);
    canvas.drawPath(path, Paint()..color = fill);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..color = stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _SolidPlusPainter oldDelegate) =>
      oldDelegate.fill != fill || oldDelegate.stroke != stroke;
}

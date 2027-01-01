import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:liquid_glass_fx/liquid_glass_fx.dart' as fx;
import 'package:liquid_glass_toolkit/liquid_glass_toolkit.dart'
    show LiquidGlassAnimationConfig;

import 'haptics.dart';
import 'liquid_glass.dart';

class ControlIcon extends StatelessWidget {
  const ControlIcon(this.name, {this.size = 22, this.color, super.key});

  final String name;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => SvgPicture.asset(
        'Taprol_Assets/controls/$name.svg',
        width: size,
        height: size,
        colorFilter: ColorFilter.mode(
          color ??
              IconTheme.of(context).color ??
              Theme.of(context).colorScheme.onSurface,
          BlendMode.srcIn,
        ),
        excludeFromSemantics: true,
      );
}

/// A tactile glass control. Its hit target stays still while the face moves.
class GlassButton extends StatefulWidget {
  const GlassButton({
    required this.label,
    required this.onPressed,
    this.child,
    this.svgIcon,
    this.iconSize = 22,
    this.onLongPress,
    this.width,
    this.height,
    this.radius = 20,
    this.blur = 9,
    this.refract = false,
    this.tint,
    this.ink,
    this.circular = false,
    this.flat = false,
    this.active,
    this.status,
    super.key,
  }) : assert(child != null || svgIcon != null);

  final String label;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  final Widget? child;
  final String? svgIcon;
  final double iconSize;
  final double? width;
  final double? height;
  final double radius;
  final double blur;
  final bool refract;
  final Color? tint;
  final Color? ink;
  final bool circular;
  final bool flat;
  final bool? active;
  final String? status;

  @override
  State<GlassButton> createState() => _GlassButtonState();
}

class _GlassButtonState extends State<GlassButton>
    with SingleTickerProviderStateMixin {
  static const _motion = LiquidGlassAnimationConfig.snappy;
  static const _restingLight = Alignment(-0.34, -0.74);
  late final _scale = AnimationController.unbounded(vsync: this, value: 1);
  final _light = ValueNotifier<Alignment>(_restingLight);
  fx.LiquidGlassController? _lens;
  Offset? _touch;
  bool get _useLens =>
      widget.refract &&
      widget.blur > 0 &&
      !widget.flat &&
      !LiquidGlassTheme.isHighContrast(context) &&
      ui.ImageFilter.isShaderFilterSupported;
  bool _focused = false;

  @override
  void dispose() {
    _lens?.dispose();
    _light.dispose();
    _scale.dispose();
    super.dispose();
  }

  void _press(bool pressed) {
    if (!pressed) {
      _light.value = _restingLight;
      _touch = null;
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      _scale.value = 1;
      return;
    }
    _motion.drive(_scale, pressed ? 0.94 : 1.0, velocity: _scale.velocity);
    if (_useLens && pressed) {
      _lens?.press(_touch ?? context.size?.center(Offset.zero) ?? Offset.zero);
    } else if (!pressed && (_lens?.pressAmount ?? 0) > 0) {
      _lens?.release();
    }
  }

  void _pointAt(Offset local) {
    final size = context.size;
    if (size == null ||
        size.isEmpty ||
        MediaQuery.disableAnimationsOf(context)) {
      return;
    }
    _touch = local;
    _light.value = Alignment(
      (local.dx / size.width * 2 - 1).clamp(-1.0, 1.0),
      (local.dy / size.height * 2 - 1).clamp(-1.0, 1.0),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final contrast = LiquidGlassTheme.isHighContrast(context);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 220);
    final enabled = widget.onPressed != null || widget.onLongPress != null;
    final ink =
        enabled ? (widget.ink ?? colors.onSurface) : colors.onSurfaceVariant;
    final radius = BorderRadius.circular(widget.circular ? 999 : widget.radius);
    final useLens = _useLens;
    if (useLens) _lens ??= fx.LiquidGlassController(spring: _motion.spring);
    final icon = widget.svgIcon;
    final interactive = InkWell(
      borderRadius: radius,
      enableFeedback: false,
      splashFactory: NoSplash.splashFactory,
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      onFocusChange: (focus) => setState(() => _focused = focus),
      onHighlightChanged: _press,
      onTap: widget.onPressed == null
          ? null
          : () {
              Haptics.tap();
              widget.onPressed!();
            },
      onLongPress: widget.onLongPress == null
          ? null
          : () {
              Haptics.tap();
              widget.onLongPress!();
            },
      child: AnimatedBuilder(
        animation: _scale,
        builder: (context, face) => Transform.scale(
          scale: _scale.value,
          transformHitTests: false,
          child: face,
        ),
        child: AnimatedContainer(
          duration: duration,
          width: widget.width,
          height: widget.height,
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: widget.flat || contrast
                ? null
                : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: dark ? 0.34 : 0.16),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: _GlassBackdrop(
              blur: widget.blur,
              enabled: !widget.flat && !contrast && widget.blur > 0,
              lens: useLens ? _lens : null,
              radius: widget.circular ? 999 : widget.radius,
              child: TweenAnimationBuilder<Color?>(
                tween: ColorTween(end: widget.tint ?? Colors.transparent),
                duration: duration,
                builder: (context, tint, child) => CustomPaint(
                  painter: _GlassFace(
                    dark: dark,
                    highContrast: contrast,
                    focused: _focused,
                    flat: widget.flat,
                    radius: radius,
                    tint: tint ?? Colors.transparent,
                    outline: _focused ? colors.primary : colors.outline,
                    surface: colors.surface,
                    light: _light,
                    refracted: useLens,
                  ),
                  child: child,
                ),
                child: Center(
                  child: TweenAnimationBuilder<Color?>(
                    tween: ColorTween(end: ink),
                    duration: duration,
                    builder: (context, color, child) => IconTheme.merge(
                      data: IconThemeData(color: color),
                      child: DefaultTextStyle.merge(
                        style: TextStyle(
                            color: color, fontWeight: FontWeight.w600),
                        child: icon == null
                            ? widget.child!
                            : AnimatedSwitcher(
                                duration: duration,
                                layoutBuilder: (current, previous) => Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    ...previous,
                                    if (current != null) current
                                  ],
                                ),
                                child: ControlIcon(icon,
                                    key: ValueKey(icon), size: widget.iconSize),
                              ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return Tooltip(
      message: widget.label,
      excludeFromSemantics: true,
      child: Semantics(
        label: widget.label,
        value: widget.status,
        toggled: widget.active,
        button: true,
        enabled: enabled,
        child: Material(
          type: MaterialType.transparency,
          child: MouseRegion(
            onHover: enabled ? (event) => _pointAt(event.localPosition) : null,
            onExit: (_) => _light.value = _restingLight,
            child: Listener(
              onPointerDown:
                  enabled ? (event) => _pointAt(event.localPosition) : null,
              onPointerMove:
                  enabled ? (event) => _pointAt(event.localPosition) : null,
              child: interactive,
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassBackdrop extends StatelessWidget {
  const _GlassBackdrop({
    required this.blur,
    required this.enabled,
    required this.child,
    required this.lens,
    required this.radius,
  });

  final double blur;
  final bool enabled;
  final Widget child;
  final fx.LiquidGlassController? lens;
  final double radius;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    if (lens != null) {
      return LayoutBuilder(
        builder: (context, constraints) => fx.LiquidGlass(
          controller: lens,
          interactive: false,
          borderRadius: radius.clamp(0.0, constraints.biggest.shortestSide / 2),
          blurSigma: blur,
          quality: fx.LiquidGlassQuality.medium,
          refractionStrength: 0.46,
          highlightIntensity: 0.28,
          chromaticAberration: 0,
          tint: Colors.transparent,
          child: child,
        ),
      );
    }
    final filter = ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur);
    return BackdropGroup.of(context) == null
        ? BackdropFilter(filter: filter, child: child)
        : BackdropFilter.grouped(filter: filter, child: child);
  }
}

class _GlassFace extends CustomPainter {
  _GlassFace({
    required this.dark,
    required this.highContrast,
    required this.focused,
    required this.flat,
    required this.radius,
    required this.tint,
    required this.surface,
    required this.outline,
    required this.light,
    required this.refracted,
  }) : super(repaint: light);

  final bool dark;
  final bool highContrast;
  final bool focused;
  final bool flat;
  final BorderRadius radius;
  final Color tint;
  final Color surface;
  final Color outline;
  final ValueNotifier<Alignment> light;
  final bool refracted;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.shortestSide < 4) return;
    final rect = Offset.zero & size;
    final shape = radius.toRRect(rect);
    final paint = Paint();
    if (highContrast || flat) {
      if (highContrast && !flat) {
        canvas.drawRRect(shape, paint..color = surface);
      }
      if (highContrast || focused) {
        canvas.drawRRect(
            shape.deflate(1),
            paint
              ..color = outline
              ..strokeWidth = focused ? 2 : 1
              ..style = PaintingStyle.stroke);
      }
      return;
    }

    canvas.drawRRect(
        shape,
        paint
          ..shader = LinearGradient(
            begin: const Alignment(-0.68, -1),
            end: const Alignment(0.62, 1),
            colors: [
              Colors.white
                  .withValues(alpha: dark ? 0.23 : (refracted ? 0.57 : 0.76)),
              Colors.white.withValues(alpha: dark ? 0.065 : 0.37),
              const Color(0xFFAFC7E9).withValues(alpha: dark ? 0.17 : 0.21),
            ],
            stops: const [0, 0.52, 1],
          ).createShader(rect));
    if (tint.a > 0) {
      canvas.drawRRect(
          shape,
          paint
            ..shader = null
            ..color = tint.withValues(alpha: tint.a * (dark ? 0.28 : 0.16)));
    }
    canvas.drawRRect(
        shape.deflate(1),
        paint
          ..color = Colors.white
          ..shader = RadialGradient(
            center: light.value,
            radius: 0.92,
            colors: [
              Colors.white.withValues(alpha: dark ? 0.18 : 0.46),
              Colors.transparent
            ],
          ).createShader(rect));
    canvas.drawRRect(
        shape.deflate(0.55),
        paint
          ..strokeWidth = 1.1
          ..style = PaintingStyle.stroke
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Colors.white.withValues(alpha: dark ? 0.68 : 0.94),
              Colors.white.withValues(alpha: dark ? 0.12 : 0.18),
              const Color(0xFFABDAFF).withValues(alpha: dark ? 0.44 : 0.50),
            ],
          ).createShader(rect));
    canvas.drawRRect(
        shape.deflate(2.1),
        paint
          ..shader = null
          ..strokeWidth = 0.7
          ..color = Colors.white.withValues(alpha: dark ? 0.14 : 0.44));
    if (focused) {
      canvas.drawRRect(
          shape.deflate(1.5),
          paint
            ..strokeWidth = 2
            ..color = outline);
    }
  }

  @override
  bool shouldRepaint(_GlassFace old) =>
      dark != old.dark ||
      highContrast != old.highContrast ||
      focused != old.focused ||
      flat != old.flat ||
      radius != old.radius ||
      refracted != old.refracted ||
      tint != old.tint ||
      surface != old.surface ||
      outline != old.outline ||
      light != old.light;
}

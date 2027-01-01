import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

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

/// A solid remote key with a raised edge and light haptic feedback.
class TvButton extends StatelessWidget {
  const TvButton({
    required this.label,
    required this.onPressed,
    this.child,
    this.svgIcon,
    this.iconSize = 22,
    this.onLongPress,
    this.radius = 16,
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
  final double radius;
  final Color? tint;
  final Color? ink;
  final bool circular;
  final bool flat;
  final bool? active;
  final String? status;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final contrast = LiquidGlassTheme.isHighContrast(context);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 130);
    final cap = colors.surfaceContainerHigh;
    final face = flat
        ? Colors.transparent
        : Color.lerp(cap, tint ?? cap, contrast ? 0 : (dark ? 0.22 : 0.13))!;
    final shape = circular
        ? const CircleBorder()
        : RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius));
    final icon = svgIcon;
    final tap = onPressed;
    final hold = onLongPress;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        label: label,
        value: status,
        toggled: active,
        button: true,
        child: FilledButton(
          onPressed: tap == null
              ? null
              : () {
                  Haptics.tap();
                  tap();
                },
          onLongPress: hold == null
              ? null
              : () {
                  Haptics.tap();
                  hold();
                },
          style: FilledButton.styleFrom(
            enableFeedback: false,
            minimumSize: const Size(44, 44),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: EdgeInsets.zero,
            foregroundColor: ink ?? colors.onSurface,
            disabledForegroundColor: colors.onSurfaceVariant,
            backgroundColor: face,
            disabledBackgroundColor: face,
            surfaceTintColor: Colors.transparent,
            shape: shape,
            animationDuration: duration,
          ).copyWith(
            side: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.focused)) {
                return BorderSide(color: colors.primary, width: 2);
              }
              return flat
                  ? BorderSide.none
                  : BorderSide(
                      color: contrast ? colors.outline : colors.outlineVariant,
                    );
            }),
            elevation: WidgetStateProperty.resolveWith((states) =>
                flat || contrast || states.contains(WidgetState.pressed)
                    ? 0
                    : 1),
            shadowColor: WidgetStatePropertyAll(
              Colors.black.withValues(alpha: dark ? 0.80 : 0.26),
            ),
          ),
          child: ExcludeSemantics(
            child: icon == null
                ? child
                : AnimatedSwitcher(
                    duration: duration,
                    child:
                        ControlIcon(icon, key: ValueKey(icon), size: iconSize),
                  ),
          ),
        ),
      ),
    );
  }
}

import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as liquid;
import 'package:material_ui/material_ui.dart';

const liquidGlassAccent = Color(0xff765fd2);
const liquidGlassBackground = Color(0xfff6f4fb);

class LiquidGlassBackdrop extends StatelessWidget {
  const LiquidGlassBackdrop({super.key});

  @override
  Widget build(BuildContext context) => const Stack(
    fit: StackFit.expand,
    children: [
      ColoredBox(color: liquidGlassBackground),
      Positioned(
        top: -220,
        left: -200,
        child: _AmbientGlow(size: 560, color: Color(0x4d9a88e7)),
      ),
      Positioned(
        top: 260,
        right: -280,
        child: _AmbientGlow(size: 580, color: Color(0x3d7bd9e5)),
      ),
      Positioned(
        bottom: -300,
        left: -160,
        child: _AmbientGlow(size: 700, color: Color(0x318c79d8)),
      ),
      Positioned.fill(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0x128d77d8), Color(0x00000000), Color(0x387be0e7)],
              stops: [0, .48, 1],
            ),
          ),
        ),
      ),
    ],
  );
}

class _AmbientGlow extends StatelessWidget {
  const _AmbientGlow({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)]),
        ),
      ),
    ),
  );
}

class LiquidGlass extends StatelessWidget {
  const LiquidGlass({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.radius = 24,
    this.blur,
    this.tint,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final double? blur;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).colorScheme.brightness == Brightness.dark;
    final baseSettings = isDark
        ? liquid.LiquidGlassSettings.ios26Dark
        : liquid.LiquidGlassSettings.ios26Light;
    final settings = blur == null && tint == null
        ? null
        : baseSettings.copyWith(blur: blur, glassColor: tint);

    return liquid.GlassContainer(
      shape: liquid.LiquidRoundedSuperellipse(borderRadius: radius),
      padding: padding,
      settings: settings,
      quality: liquid.GlassQuality.standard,
      useOwnLayer: true,
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

class LiquidGlassButton extends StatelessWidget {
  const LiquidGlassButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.selectedIcon,
    this.selected = false,
    this.size = 48,
    this.prominent = false,
  });

  final String tooltip;
  final Widget icon;
  final Widget? selectedIcon;
  final VoidCallback? onPressed;
  final bool selected;
  final double size;
  final bool prominent;

  @override
  Widget build(BuildContext context) {
    final active = selected || prominent;
    final scheme = Theme.of(context).colorScheme;
    final buttonIcon = selected && selectedIcon != null ? selectedIcon! : icon;

    return Semantics(
      selected: selected,
      child: Tooltip(
        message: tooltip,
        child: liquid.GlassButton.custom(
          label: tooltip,
          width: size,
          height: size,
          shape: liquid.LiquidRoundedSuperellipse(borderRadius: size / 2),
          style: active
              ? liquid.GlassButtonStyle.prominent
              : liquid.GlassButtonStyle.filled,
          quality: liquid.GlassQuality.standard,
          useOwnLayer: true,
          interactionScale: 1.04,
          stretch: .12,
          enabled: onPressed != null,
          onTap: onPressed ?? () {},
          child: IconTheme(
            data: IconThemeData(
              color: onPressed == null
                  ? scheme.onSurface.withValues(alpha: .38)
                  : active
                  ? liquidGlassAccent
                  : scheme.onSurface,
              size: size * .42,
            ),
            child: Center(child: buttonIcon),
          ),
        ),
      ),
    );
  }
}

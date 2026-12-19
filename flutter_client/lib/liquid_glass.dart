import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

const liquidGlassAccent = Color(0xff70e6bb);
const liquidGlassBackground = Color(0xff0c1418);

class LiquidGlassBackdrop extends StatelessWidget {
  const LiquidGlassBackdrop({super.key});

  @override
  Widget build(BuildContext context) => const Stack(
    fit: StackFit.expand,
    children: [
      ColoredBox(color: liquidGlassBackground),
      Positioned(
        top: -190,
        left: -150,
        child: _AmbientGlow(size: 410, color: Color(0x3870e6bb)),
      ),
      Positioned(
        top: 210,
        right: -250,
        child: _AmbientGlow(size: 520, color: Color(0x183b8ca2)),
      ),
      Positioned(
        bottom: -300,
        left: 25,
        child: _AmbientGlow(size: 580, color: Color(0x1c70e6bb)),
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
    this.blur = 16,
    this.tint,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final double blur;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final surface = tint ?? scheme.surface.withValues(alpha: .38);
    final border = Colors.white.withValues(alpha: .16);

    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.white.withValues(alpha: .08),
                surface.withValues(alpha: .3),
                Colors.white.withValues(alpha: .025),
              ],
              stops: const [0, .42, 1],
            ),
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: border),
            boxShadow: [
              BoxShadow(
                color: liquidGlassAccent.withValues(alpha: .045),
                blurRadius: 24,
                spreadRadius: -10,
              ),
            ],
          ),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

class LiquidGlassButton extends StatefulWidget {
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
  State<LiquidGlassButton> createState() => _LiquidGlassButtonState();
}

class _LiquidGlassButtonState extends State<LiquidGlassButton> {
  bool pressed = false;

  @override
  Widget build(BuildContext context) {
    final active = widget.selected || widget.prominent;
    final scheme = Theme.of(context).colorScheme;
    final icon = widget.selected && widget.selectedIcon != null
        ? widget.selectedIcon!
        : widget.icon;
    final radius = BorderRadius.circular(widget.size / 2);

    return Semantics(
      selected: widget.selected,
      child: Tooltip(
        message: widget.tooltip,
        child: AnimatedScale(
          scale: pressed ? .93 : 1,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutBack,
          child: SizedBox.square(
            dimension: widget.size,
            child: ClipRRect(
              borderRadius: radius,
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Colors.white.withValues(alpha: active ? .2 : .1),
                        scheme.surface.withValues(alpha: active ? .48 : .35),
                        liquidGlassAccent.withValues(
                          alpha: active ? .14 : .045,
                        ),
                        Colors.white.withValues(alpha: .015),
                      ],
                    ),
                    borderRadius: radius,
                    border: Border.all(
                      color: Colors.white.withValues(alpha: active ? .32 : .18),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: liquidGlassAccent.withValues(
                          alpha: active ? .2 : .07,
                        ),
                        blurRadius: active ? 22 : 14,
                        spreadRadius: -6,
                      ),
                    ],
                  ),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: widget.onPressed,
                      onHighlightChanged: (value) {
                        if (pressed != value) setState(() => pressed = value);
                      },
                      borderRadius: radius,
                      splashColor: liquidGlassAccent.withValues(alpha: .2),
                      highlightColor: Colors.white.withValues(alpha: .06),
                      child: IconTheme(
                        data: IconThemeData(
                          color: widget.onPressed == null
                              ? scheme.onSurface.withValues(alpha: .38)
                              : active
                              ? liquidGlassAccent
                              : scheme.onSurface,
                          size: widget.size * (widget.prominent ? .48 : .42),
                        ),
                        child: Center(child: icon),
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
  }
}

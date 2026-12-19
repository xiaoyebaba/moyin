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
        child: _AmbientGlow(size: 460, color: Color(0x4a70e6bb)),
      ),
      Positioned(
        top: 120,
        right: -230,
        child: _AmbientGlow(size: 500, color: Color(0x263b8ca2)),
      ),
      Positioned(
        bottom: -260,
        left: -80,
        child: _AmbientGlow(size: 620, color: Color(0x2870e6bb)),
      ),
      Positioned.fill(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0x0870e6bb),
                Color(0x00000000),
                Color(0x10000000),
              ],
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
    final surface = tint ?? scheme.surface;
    final border = Colors.white.withValues(alpha: .22);

    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: blur + 4, sigmaY: blur + 4),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.white.withValues(alpha: .15),
                surface.withValues(alpha: .25),
                liquidGlassAccent.withValues(alpha: .055),
                Colors.black.withValues(alpha: .12),
              ],
              stops: const [0, .24, .68, 1],
            ),
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: border),
            boxShadow: [
              BoxShadow(
                color: liquidGlassAccent.withValues(alpha: .08),
                blurRadius: 28,
                spreadRadius: -8,
              ),
            ],
          ),
          child: Stack(
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.white.withValues(alpha: .06),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Padding(padding: padding, child: child),
            ],
          ),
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
                filter: ui.ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Colors.white.withValues(alpha: active ? .25 : .14),
                        scheme.surface.withValues(alpha: active ? .38 : .26),
                        liquidGlassAccent.withValues(
                          alpha: active ? .16 : .06,
                        ),
                        Colors.black.withValues(alpha: .1),
                      ],
                    ),
                    borderRadius: radius,
                    border: Border.all(
                      color: Colors.white.withValues(alpha: active ? .42 : .24),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: liquidGlassAccent.withValues(
                          alpha: active ? .24 : .1,
                        ),
                        blurRadius: active ? 24 : 16,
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

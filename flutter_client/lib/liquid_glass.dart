import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

const liquidGlassAccent = Color(0xff765fd2);
const liquidGlassBackground = Color(0xfff6f4fb);
const _liquidGlassInk = Color(0xff302b41);
const _liquidGlassEdge = Color(0xff827a96);
const _iceBlue = Color(0xff62c4d5);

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
    final border = _liquidGlassEdge.withValues(alpha: .2);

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
                Colors.white.withValues(alpha: .34),
                surface.withValues(alpha: .34),
                liquidGlassAccent.withValues(alpha: .08),
                const Color(0xffe8e5f1).withValues(alpha: .2),
              ],
              stops: const [0, .24, .68, 1],
            ),
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: border),
            boxShadow: [
              BoxShadow(
                color: _liquidGlassInk.withValues(alpha: .085),
                blurRadius: 28,
                offset: const Offset(0, 12),
              ),
              BoxShadow(
                color: liquidGlassAccent.withValues(alpha: .1),
                blurRadius: 34,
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
                          Colors.white.withValues(alpha: .35),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 0,
                left: radius,
                right: radius,
                height: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Colors.white.withValues(alpha: .08),
                        Colors.white.withValues(alpha: .82),
                        _iceBlue.withValues(alpha: .54),
                        Colors.white.withValues(alpha: .08),
                      ],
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
                filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Colors.white.withValues(alpha: active ? .42 : .22),
                        scheme.surface.withValues(alpha: active ? .4 : .27),
                        liquidGlassAccent.withValues(alpha: active ? .2 : .075),
                        _iceBlue.withValues(alpha: active ? .14 : .08),
                      ],
                    ),
                    borderRadius: radius,
                    border: Border.all(
                      color: _liquidGlassEdge.withValues(
                        alpha: active ? .29 : .17,
                      ),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: liquidGlassAccent.withValues(
                          alpha: active ? .14 : .05,
                        ),
                        blurRadius: active ? 20 : 13,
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
                      highlightColor: _liquidGlassInk.withValues(alpha: .035),
                      child: IconTheme(
                        data: IconThemeData(
                          color: widget.onPressed == null
                              ? scheme.onSurface.withValues(alpha: .38)
                              : active
                              ? liquidGlassAccent
                              : _liquidGlassInk,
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

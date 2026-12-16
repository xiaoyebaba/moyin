import 'dart:async';

import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:material_ui/material_ui.dart';

import 'lyrics.dart';
import 'playback.dart';

class LyricsView extends StatefulWidget {
  const LyricsView({super.key, required this.lyrics, required this.playback});

  final Lyrics lyrics;
  final Playback playback;

  @override
  State<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<LyricsView> {
  final controller = ScrollController();
  late final keys = List.generate(
    widget.lyrics.lines.length,
    (_) => GlobalKey(),
  );
  late final StreamSubscription<Duration> subscription;
  int active = -1;
  bool following = true;

  @override
  void initState() {
    super.initState();
    active = widget.lyrics.activeIndex(widget.playback.position);
    subscription = widget.playback.player.positionStream.listen((_) {
      final index = widget.lyrics.activeIndex(widget.playback.position);
      if (!mounted || index == active) return;
      setState(() => active = index);
      centerLine();
    });
    centerLine();
  }

  void centerLine() {
    if (!following || active < 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !following || active < 0) return;
      final lineContext = keys[active].currentContext;
      if (lineContext == null) return;
      final viewport = controller.position;
      final target = RenderAbstractViewport.of(lineContext.findRenderObject()!)
          .getOffsetToReveal(lineContext.findRenderObject()!, .4)
          .offset
          .clamp(viewport.minScrollExtent, viewport.maxScrollExtent);
      unawaited(
        controller.animateTo(
          target,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        ),
      );
    });
  }

  @override
  void dispose() {
    unawaited(subscription.cancel());
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Stack(
      children: [
        NotificationListener<ScrollStartNotification>(
          onNotification: (event) {
            if (widget.lyrics.synced &&
                event.dragDetails != null &&
                following) {
              setState(() => following = false);
            }
            return false;
          },
          child: SingleChildScrollView(
            controller: controller,
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 48),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, line) in widget.lyrics.lines.indexed)
                  Material(
                    key: keys[index],
                    color: index == active
                        ? colors.primary.withValues(alpha: .12)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: line.timeMs == null
                          ? null
                          : () {
                              setState(() => following = true);
                              unawaited(
                                widget.playback.seek(
                                  Duration(milliseconds: line.timeMs!),
                                ),
                              );
                              centerLine();
                            },
                      child: Semantics(
                        selected: index == active,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          child: Text(
                            line.text,
                            style: theme.textTheme.titleLarge?.copyWith(
                              color: index == active
                                  ? colors.primary
                                  : colors.onSurfaceVariant,
                              fontWeight: index == active
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (!following)
          Positioned(
            right: 12,
            bottom: 8,
            child: FilledButton.tonalIcon(
              onPressed: () {
                setState(() => following = true);
                centerLine();
              },
              icon: const Icon(Icons.my_location, size: 18),
              label: const Text('回到当前歌词'),
            ),
          ),
      ],
    );
  }
}

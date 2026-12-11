import 'dart:async';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:PiliPlus/common/motion.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/player_colors.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

class PlayOrPauseButton extends StatefulWidget {
  final PlPlayerController plPlayerController;

  const PlayOrPauseButton({
    super.key,
    required this.plPlayerController,
  });

  @override
  PlayOrPauseButtonState createState() => PlayOrPauseButtonState();
}

class PlayOrPauseButtonState extends State<PlayOrPauseButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController controller;
  late final StreamSubscription<bool> subscription;
  late Player player;
  bool _pressed = false;
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    player = widget.plPlayerController.videoPlayerController!;
    controller = AnimationController(
      vsync: this,
      value: player.state.playing ? 1 : 0,
      duration: MotionTokens.reduceMotionFromPlatform()
          ? Duration.zero
          : MotionTokens.control,
    );
    subscription = player.stream.playing.listen((playing) {
      if (playing) {
        controller.forward();
      } else {
        controller.reverse();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MotionTokens.reduceMotion(context);
    final targetDuration = reduce ? Duration.zero : MotionTokens.control;
    if (controller.duration != targetDuration) {
      controller.duration = targetDuration;
    }
    if (reduce) {
      final targetValue = player.state.playing ? 1.0 : 0.0;
      if (controller.value != targetValue || controller.isAnimating) {
        controller
          ..stop()
          ..value = targetValue;
      }
    }
  }

  @override
  void dispose() {
    subscription.cancel();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 42,
      height: 34,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
        },
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.plPlayerController.onDoubleTapCenter();
              return null;
            },
          ),
        },
        onShowFocusHighlight: (value) {
          if (mounted) setState(() => _focused = value);
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: widget.plPlayerController.onDoubleTapCenter,
          child: AnimatedContainer(
            duration: MotionTokens.durationOf(
              context,
              _pressed ? MotionTokens.press : MotionTokens.hover,
            ),
            curve: MotionTokens.move,
            decoration: BoxDecoration(
              color: _pressed
                  ? Colors.white.withValues(alpha: .04)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(4),
            ),
            foregroundDecoration: _focused
                ? BoxDecoration(
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: .6),
                    ),
                  )
                : null,
            child: Center(
              child: AnimatedIcon(
                semanticLabel: player.state.playing ? '暂停' : '播放',
                progress: controller,
                icon: AnimatedIcons.play_pause,
                color: PlayerColors.icon,
                size: 20,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

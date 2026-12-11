import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:PiliPlus/common/motion.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/player_colors.dart';
import 'package:material_ui/material_ui.dart';

class ComBtn extends StatefulWidget {
  final Widget icon;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onSecondaryTap;
  final double width;
  final double height;
  final String? tooltip;

  const ComBtn({
    super.key,
    required this.icon,
    this.onTap,
    this.onLongPress,
    this.onSecondaryTap,
    this.width = 34,
    this.height = 34,
    this.tooltip,
  });

  @override
  State<ComBtn> createState() => _ComBtnState();
}

class _ComBtnState extends State<ComBtn> {
  bool _hovering = false;
  bool _pressed = false;
  bool _focused = false;

  bool get _enabled =>
      widget.onTap != null ||
      widget.onLongPress != null ||
      widget.onSecondaryTap != null;

  @override
  Widget build(BuildContext context) {
    final child = SizedBox(
      width: widget.width,
      height: widget.height,
      child: FocusableActionDetector(
        enabled: _enabled,
        mouseCursor: _enabled ? SystemMouseCursors.click : MouseCursor.defer,
        shortcuts: widget.onTap == null
            ? null
            : const {
                SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
                SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
              },
        actions: widget.onTap == null
            ? null
            : {
                ActivateIntent: CallbackAction<ActivateIntent>(
                  onInvoke: (_) {
                    widget.onTap!();
                    return null;
                  },
                ),
              },
        onShowFocusHighlight: (value) {
          if (mounted) setState(() => _focused = value);
        },
        onShowHoverHighlight: widget.onTap == null
            ? null
            : (value) {
                if (mounted) setState(() => _hovering = value);
              },
        child: GestureDetector(
          onTapDown: widget.onTap == null
              ? null
              : (_) => setState(() => _pressed = true),
          onTapUp: widget.onTap == null
              ? null
              : (_) => setState(() => _pressed = false),
          onTapCancel: widget.onTap == null
              ? null
              : () => setState(() => _pressed = false),
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          onSecondaryTap: widget.onSecondaryTap,
          behavior: HitTestBehavior.opaque,
          child: AnimatedContainer(
            duration: MotionTokens.durationOf(
              context,
              _pressed ? MotionTokens.press : MotionTokens.hover,
            ),
            curve: MotionTokens.move,
            decoration: BoxDecoration(
              color: _pressed
                  ? Color.alphaBlend(
                      Colors.white.withValues(alpha: .04),
                      _hovering ? PlayerColors.hover : Colors.transparent,
                    )
                  : _hovering
                  ? PlayerColors.hover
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
            child: widget.icon,
          ),
        ),
      ),
    );
    final result = _enabled ? child : Opacity(opacity: .45, child: child);
    if (widget.tooltip != null) {
      return Tooltip(message: widget.tooltip!, child: result);
    }
    return result;
  }
}

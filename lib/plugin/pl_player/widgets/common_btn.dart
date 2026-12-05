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

  @override
  Widget build(BuildContext context) {
    final child = SizedBox(
      width: widget.width,
      height: widget.height,
      child: MouseRegion(
        onEnter: widget.onTap == null ? null : (_) => setState(() => _hovering = true),
        onExit: widget.onTap == null ? null : (_) => setState(() => _hovering = false),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          decoration: BoxDecoration(
            color: _hovering ? PlayerColors.hover : Colors.transparent,
            borderRadius: BorderRadius.circular(4),
          ),
          child: GestureDetector(
            onTap: widget.onTap,
            onLongPress: widget.onLongPress,
            onSecondaryTap: widget.onSecondaryTap,
            behavior: HitTestBehavior.opaque,
            child: widget.icon,
          ),
        ),
      ),
    );
    if (widget.tooltip != null) {
      return Tooltip(message: widget.tooltip, child: child);
    }
    return child;
  }
}

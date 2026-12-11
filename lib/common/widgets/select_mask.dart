import 'package:PiliPlus/common/motion.dart';
import 'package:PiliPlus/common/style.dart';
import 'package:material_ui/material_ui.dart';

Widget selectMask(
  ColorScheme colorScheme,
  bool checked, {
  BorderRadiusGeometry borderRadius = Style.mdRadius,
}) {
  final duration = MotionTokens.durationFromPlatform(MotionTokens.menu);
  return AnimatedOpacity(
    opacity: checked ? 1 : 0,
    duration: duration,
    curve: MotionTokens.enter,
    child: Container(
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        color: Colors.black.withValues(alpha: 0.6),
      ),
      child: AnimatedScale(
        scale: checked ? 1 : 0.96,
        duration: duration,
        curve: MotionTokens.enter,
        child: Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: colorScheme.surface.withValues(alpha: 0.8),
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.done_all_outlined,
            color: colorScheme.primary,
            semanticLabel: '取消选择',
          ),
        ),
      ),
    ),
  );
}

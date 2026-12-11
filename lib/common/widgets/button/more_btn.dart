import 'package:material_ui/material_ui.dart';

Widget moreTextButton({
  String text = '查看更多',
  required VoidCallback onTap,
  EdgeInsets? padding,
  Color? color,
}) {
  Widget child = Text.rich(
    style: TextStyle(color: color, height: 1),
    strutStyle: const StrutStyle(leading: 0, height: 1),
    TextSpan(
      children: [
        TextSpan(text: text),
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Icon(
            size: 22,
            color: color,
            Icons.keyboard_arrow_right,
          ),
        ),
      ],
    ),
  );
  if (padding != null) {
    child = Padding(padding: padding, child: child);
  }
  return Builder(
    builder: (context) {
      final colorScheme = ColorScheme.of(context);
      return Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(4),
          splashFactory: NoSplash.splashFactory,
          hoverColor: colorScheme.onSurface.withValues(alpha: .04),
          focusColor: colorScheme.onSurface.withValues(alpha: .06),
          highlightColor: colorScheme.onSurface.withValues(alpha: .04),
          child: child,
        ),
      );
    },
  );
}

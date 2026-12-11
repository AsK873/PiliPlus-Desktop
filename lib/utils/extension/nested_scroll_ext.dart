import 'package:PiliPlus/common/motion.dart';
import 'package:extended_nested_scroll_view/extended_nested_scroll_view.dart'
    show ExtendedNestedScrollViewState;
import 'package:flutter/widgets.dart' show Element;

extension ExtendedNestedScrollViewStateExt on ExtendedNestedScrollViewState {
  void refresh() {
    if (mounted) {
      (context as Element).markNeedsBuild();
    }
  }

  void animToTop() {
    if (mounted) {
      final position = innerNestedPositions.first;
      if (MotionTokens.reduceMotionFromPlatform() ||
          position.pixels >= position.viewportDimension * 7) {
        position.localJumpTo(0);
      } else {
        outerController.animateTo(
          outerController.offset,
          curve: MotionTokens.enter,
          duration: MotionTokens.panel,
        );
      }
    }
  }
}

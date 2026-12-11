import 'package:PiliPlus/common/motion.dart';
import 'package:flutter/widgets.dart' show ScrollController;

extension ScrollControllerExt on ScrollController {
  void animToTop() => animTo(0);

  void animTo(
    double offset, {
    Duration duration = MotionTokens.panel,
  }) {
    if (!hasClients) return;
    if (MotionTokens.reduceMotionFromPlatform()) {
      jumpTo(offset);
      return;
    }
    if ((offset - this.offset).abs() >= position.viewportDimension * 7) {
      jumpTo(offset);
    } else {
      animateTo(
        offset,
        duration: duration,
        curve: MotionTokens.enter,
      );
    }
  }

  void jumpToTop() {
    if (!hasClients) return;
    jumpTo(0);
  }
}

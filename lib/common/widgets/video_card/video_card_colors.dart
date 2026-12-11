import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:material_ui/material_ui.dart';

/// 视频卡片辅助信息的统一颜色。
///
/// 适用于 UP 主名字、播放量、弹幕数量、发布时间及其对应图标。
/// 颜色只表达“次级信息”层级，不改变字号、字重、布局或交互。
///
/// - 浅色：设计确认值 `#666666`
/// - 深色：设计确认值 `#B0B3B8`
/// - 纯黑：`#A8ABB0`，避免与纯黑主题下调暗后的标题 `onSurface` 过于接近
///
/// 深色与纯黑通过 [Pref.isPureBlackTheme] 区分；浅色优先，避免主题切换时
/// 残留的纯黑设置影响浅色模式。
abstract final class VideoCardColors {
  static const lightMeta = Color(0xFF666666);
  static const darkMeta = Color(0xFFB0B3B8);
  static const pureBlackMeta = Color(0xFFA8ABB0);

  static Color metaColor(Brightness brightness) {
    if (brightness == Brightness.light) {
      return lightMeta;
    }
    return Pref.isPureBlackTheme ? pureBlackMeta : darkMeta;
  }
}

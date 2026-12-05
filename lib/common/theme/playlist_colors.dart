import 'package:PiliPlus/common/theme/app_theme_colors.dart';
import 'package:PiliPlus/models/common/theme/dark_theme_color.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:material_ui/material_ui.dart';

/// 播放列表背景解析。
///
/// - 浅色：标准播放列表色；
/// - 标准深色：#303338；
/// - 黑色主题：保留原有 #2F3237；
/// - 纯黑主题：沿用当前 surface；
/// - 移动端：沿用 surface，保持原有行为。
abstract final class PlaylistColors {
  static const blackThemePlaylist = Color(0xFF2F3237);

  static Color resolve({
    required bool isDesktop,
    required Brightness brightness,
    required DarkThemeColor darkThemeColor,
    required bool isPureBlackTheme,
    required Color surface,
  }) {
    if (!isDesktop) return surface;
    if (brightness == Brightness.light) {
      return AppThemeColors.lightPlaylist;
    }
    if (isPureBlackTheme) return surface;
    if (darkThemeColor == DarkThemeColor.black) {
      return blackThemePlaylist;
    }
    return AppThemeColors.darkPlaylist;
  }

  static Color of(ColorScheme scheme) => resolve(
    isDesktop: PlatformUtils.isDesktop,
    brightness: scheme.brightness,
    darkThemeColor: Pref.darkThemeColor,
    isPureBlackTheme: Pref.isPureBlackTheme,
    surface: scheme.surface,
  );
}

import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';

/// PiliPlus-PC 标准桌面主题的颜色令牌。
///
/// 这里只定义「页面背景 / 主要层级 / 播放列表」三类中性背景；
/// 品牌色、文字色、图标色、强调色仍由 ColorScheme / BiliColors 提供。
/// 非桌面端不应用这些固定色，保持原有各平台主题。
abstract final class AppThemeColors {
  static const lightBackground = Color(0xFFF4F5F7);
  static const lightSidebar = Color(0xFFECEEF1);
  static const lightLayer = Color(0xFFFFFFFF);
  static const lightPlaylist = Color(0xFFFFFFFF);

  static const darkBackground = Color(0xFF252629);
  static const darkSidebar = Color(0xFF1B1C1F);
  static const darkLayer = Color(0xFF303338);
  static const darkPlaylist = Color(0xFF303338);

  /// surfaceContainerHigh/Highest 的统一派生系数。
  ///
  /// 设计规范只确认主要层级色；hover/浮层保留层级层次，统一按
  /// onSurface 的 4% / 8% 叠加，禁止各组件自行写死。
  static const _highAlpha = 0.04;
  static const _highestAlpha = 0.08;

  static Color background(Brightness brightness) =>
      brightness == Brightness.dark ? darkBackground : lightBackground;

  static Color sidebar(Brightness brightness) =>
      brightness == Brightness.dark ? darkSidebar : lightSidebar;

  static Color layer(Brightness brightness) =>
      brightness == Brightness.dark ? darkLayer : lightLayer;

  static Color playlist(Brightness brightness) =>
      brightness == Brightness.dark ? darkPlaylist : lightPlaylist;

  static Color surfaceContainerHigh(
    Brightness brightness,
    Color onSurface,
  ) => Color.alphaBlend(
    onSurface.withValues(alpha: _highAlpha),
    layer(brightness),
  );

  static Color surfaceContainerHighest(
    Brightness brightness,
    Color onSurface,
  ) => Color.alphaBlend(
    onSurface.withValues(alpha: _highestAlpha),
    layer(brightness),
  );

  /// 将标准桌面中性色写入 ColorScheme。
  ///
  /// 只覆盖 surface 系列，不动 primary/secondary/error/onSurface/outline
  /// 等品牌、文字和交互角色。
  static ColorScheme apply(ColorScheme scheme) => scheme.copyWith(
    surface: background(scheme.brightness),
    surfaceContainerLowest: layer(scheme.brightness),
    surfaceContainerLow: layer(scheme.brightness),
    surfaceContainer: layer(scheme.brightness),
    surfaceContainerHigh: surfaceContainerHigh(
      scheme.brightness,
      scheme.onSurface,
    ),
    surfaceContainerHighest: surfaceContainerHighest(
      scheme.brightness,
      scheme.onSurface,
    ),
  );

  /// 桌面标准主题下取「主要层级」；移动端/非标准深色主题保持原 surface。
  ///
  /// 用于少量仍直接使用 `colorScheme.surface` 作为面板/顶栏底色的历史调用点。
  static Color layerOf(ColorScheme scheme) {
    if (!PlatformUtils.isDesktop) return scheme.surface;
    if (scheme.surface != background(scheme.brightness)) return scheme.surface;
    return scheme.surfaceContainer;
  }

  /// 最热评论栏背景：中性桌面使用全局背景，其他主题沿用原有层级。
  static Color hotCommentBackground(
    Brightness brightness, {
    required bool neutral,
    required Color fallback,
  }) => neutral ? background(brightness) : fallback;

  /// 播放列表独立色；移动端保持原 surface。
  static Color playlistOf(ColorScheme scheme) =>
      PlatformUtils.isDesktop ? playlist(scheme.brightness) : scheme.surface;
}

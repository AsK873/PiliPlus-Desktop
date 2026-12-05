import 'package:PiliPlus/common/theme/app_theme_colors.dart';
import 'package:PiliPlus/models/common/enum_with_label.dart';
import 'package:material_ui/material_ui.dart';

/// 桌面端深色模式的背景配色方案（仅深色模式 + 桌面端生效）。
///
/// [standard] 是当前确认的全局色彩规范；[black] 保留原有独立黑色主题。
/// 卡片、弹窗、搜索框、文字与图标仍走 ColorScheme，不在此列。
enum DarkThemeColor implements EnumWithLabel {
  /// 标准：PiliPlus-PC 全局色彩规范（侧栏与内容区统一全局背景）
  standard(
    '标准',
    AppThemeColors.darkBackground,
    AppThemeColors.darkBackground,
  ),

  /// 黑色：侧栏与主功能区统一为近黑，保留原有独立行为
  black('黑色', Color(0xFF0E1114), Color(0xFF0E1114)),
  ;

  const DarkThemeColor(this.label, this.sidebar, this.content);

  @override
  final String label;

  /// 侧栏 Tab 背景色
  final Color sidebar;

  /// 主功能区背景色
  final Color content;
}

import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/theme/app_theme_colors.dart';
import 'package:PiliPlus/common/widgets/desktop/desktop_tokens.dart';
import 'package:PiliPlus/models/common/theme/dark_theme_color.dart';
import 'package:PiliPlus/utils/extension/theme_ext.dart';
import 'package:PiliPlus/utils/font_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoThemeData;
import 'package:flutter/foundation.dart' show PlatformDispatcher;
import 'package:material_ui/material_ui.dart';

abstract final class ThemeUtils {
  /// 标准桌面（浅色/标准深色）界面装饰使用中性色；黑色/纯黑/移动端返回 false。
  static bool useNeutralDesktopChrome(Brightness brightness) =>
      PlatformUtils.isDesktop &&
      !Pref.isPureBlackTheme &&
      (brightness == Brightness.light ||
          Pref.darkThemeColor == DarkThemeColor.standard);

  static late ThemeData lightTheme;

  static late ThemeData darkTheme;

  static late ThemeMode themeMode;

  static ThemeData get theme {
    if (themeMode == .dark ||
        (themeMode == .system &&
            PlatformDispatcher.instance.platformBrightness == .dark)) {
      return darkTheme;
    }
    return lightTheme;
  }

  static bool get isDarkMode => theme.isDark;

  static String themeUrl(bool isDark) =>
      'native.theme=${isDark ? 2 : 1}&night=${isDark ? 1 : 0}';

  static ThemeData getThemeData({
    required ColorScheme colorScheme,
    required bool isDynamic,
    bool isDark = false,
  }) {
    final fontWeight = Pref.appFontWeight;
    final fontFamily = FontUtils.fontFamily;

    TextTheme? textTheme;
    if (fontWeight != .normal) {
      final textStyle = TextStyle(fontWeight: fontWeight);
      textTheme = TextTheme(
        displayLarge: textStyle,
        displayMedium: textStyle,
        displaySmall: textStyle,
        headlineLarge: textStyle,
        headlineMedium: textStyle,
        headlineSmall: textStyle,
        titleLarge: textStyle,
        titleMedium: textStyle,
        titleSmall: textStyle,
        bodyLarge: textStyle,
        bodyMedium: textStyle,
        bodySmall: textStyle,
        labelLarge: textStyle,
        labelMedium: textStyle,
        labelSmall: textStyle,
      );
    }

    final useStandardDesktopColors =
        PlatformUtils.isDesktop &&
        (!isDark ||
            (!Pref.isPureBlackTheme &&
                Pref.darkThemeColor == DarkThemeColor.standard));
    final scheme = useStandardDesktopColors
        ? AppThemeColors.apply(colorScheme)
        : colorScheme;
    final desktopLayer = useStandardDesktopColors
        ? scheme.surfaceContainer
        : scheme.surface;

    final theme = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: useStandardDesktopColors
          ? scheme.surface
          : null,
      canvasColor: useStandardDesktopColors ? scheme.surface : null,
      applyElevationOverlayColor: useStandardDesktopColors ? false : null,
      fontFamily: fontFamily,
      textTheme: textTheme,
      appBarTheme: AppBarTheme(
        elevation: 0,
        titleSpacing: 0,
        centerTitle: false,
        scrolledUnderElevation: 0,
        backgroundColor: desktopLayer,
        surfaceTintColor: useStandardDesktopColors
            ? Colors.transparent
            : null,
        // 页面标题：桌面端走「桌面字号阶」的页面标题档（18），
        // 移动端保持原 16（未改动，见 DesktopTokens.fontPageTitle）。
        titleTextStyle: TextStyle(
          fontSize: PlatformUtils.isDesktop
              ? DesktopTokens.fontPageTitle
              : 16,
          fontWeight: fontWeight,
          fontFamily: fontFamily,
          color: scheme.onSurface,
        ),
      ),
      // Tab 标题：桌面端 14 → 16（桌面字号阶「分组/Tab 标题」），
      // 移动端传 null → 与改动前完全一致（TabBarThemeData 为空时
      // TabBar 取 Material3 默认 titleSmall 14）。
      tabBarTheme: PlatformUtils.isDesktop
          ? TabBarThemeData(
              labelStyle: const TextStyle(
                fontSize: DesktopTokens.fontSectionTitle,
              ),
              unselectedLabelStyle: const TextStyle(
                fontSize: DesktopTokens.fontSectionTitle,
              ),
              labelColor: useStandardDesktopColors ? scheme.onSurface : null,
              unselectedLabelColor: useStandardDesktopColors
                  ? scheme.onSurfaceVariant
                  : null,
              indicatorColor: useStandardDesktopColors
                  ? scheme.onSurface
                  : null,
              overlayColor: useStandardDesktopColors
                  ? WidgetStatePropertyAll(
                      scheme.onSurface.withValues(alpha: 0.04),
                    )
                  : null,
            )
          : null,
      // 桌面端：BottomSheet 统一为固定尺寸弹层（详见下面 bottomSheetTheme）
      navigationBarTheme: NavigationBarThemeData(
        surfaceTintColor: useStandardDesktopColors
            ? Colors.transparent
            : isDark
            ? colorScheme.surfaceContainerHighest
            : null,
      ),
      navigationRailTheme: useStandardDesktopColors
          ? NavigationRailThemeData(backgroundColor: desktopLayer)
          : null,
      bottomNavigationBarTheme: useStandardDesktopColors
          ? BottomNavigationBarThemeData(
              backgroundColor: desktopLayer,
              elevation: 0,
            )
          : null,
      snackBarTheme: SnackBarThemeData(
        elevation: 20,
        actionTextColor: colorScheme.primary,
        closeIconColor: colorScheme.secondary,
        backgroundColor: colorScheme.secondaryContainer,
        contentTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontWeight: fontWeight,
          color: colorScheme.onSecondaryContainer,
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: useStandardDesktopColors ? scheme.surfaceContainer : null,
        surfaceTintColor: useStandardDesktopColors
            ? Colors.transparent
            : isDark
            ? colorScheme.surfaceContainerHighest
            : null,
      ),
      cardTheme: CardThemeData(
        elevation: 1,
        margin: EdgeInsets.zero,
        color: useStandardDesktopColors ? scheme.surfaceContainer : null,
        shadowColor: Colors.transparent,
        surfaceTintColor: useStandardDesktopColors
            ? Colors.transparent
            : isDark
            ? colorScheme.onSurfaceVariant
            : null,
      ),
      progressIndicatorTheme: isDark
          ? ProgressIndicatorThemeData(
              // ignore: deprecated_member_use
              year2023: false,
              refreshBackgroundColor: colorScheme.onInverseSurface,
            )
          // ignore: deprecated_member_use
          : const ProgressIndicatorThemeData(year2023: false),
      dialogTheme: DialogThemeData(
        titleTextStyle: TextStyle(
          fontSize: 18,
          fontWeight: fontWeight,
          fontFamily: fontFamily,
          color: scheme.onSurface,
        ),
        backgroundColor: desktopLayer,
        surfaceTintColor: useStandardDesktopColors
            ? Colors.transparent
            : null,
        constraints: const BoxConstraints(minWidth: 280, maxWidth: 420),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: desktopLayer,
        surfaceTintColor: useStandardDesktopColors
            ? Colors.transparent
            : null,
        shape: const RoundedRectangleBorder(
          borderRadius: Style.bottomSheetRadius,
        ),
        // 桌面端弹层宿主统一为「固定尺寸浮层」：最大宽/高取自 DesktopTokens
        // （宽度 640 与各调用点既有值同值），由框架自动底部居中、超高则内部滚动，
        // 不再横向铺满整窗；移动端保持 null（全宽、不限高），行为与原来完全一致。
        //
        // 主题能统一的只有尺寸与外观：
        //   - `constraints` 由 `widget.constraints ?? bottomSheetTheme.constraints`
        //     兜底采用（material_ui bottom_sheet.dart:356），无需逐调用点传参；
        //     但调用点自带 constraints 时会整体覆盖主题值（本项目 15 处如此）。
        //   - `enableDrag` / `isDismissible` 是 showModalBottomSheet 的形参且硬默认
        //     true，主题无对应字段（同文件 1322 → 780），只能在调用点关闭。
        //   - `BottomSheetThemeData` 没有 padding 字段，内容内边距由调用方自理。
        constraints: PlatformUtils.isDesktop
            ? DesktopTokens.sheetConstraints
            : null,
      ),
      // ignore: deprecated_member_use
      sliderTheme: const SliderThemeData(year2023: false),
      tooltipTheme: TooltipThemeData(
        textStyle: TextStyle(
          fontSize: 14,
          color: Colors.white,
          fontFamily: fontFamily,
          fontWeight: fontWeight,
        ),
        decoration: const BoxDecoration(
          color: Color(0xE6616161), // Colors.grey[700]!.withValues(alpha: 0.9)
          borderRadius: BorderRadius.all(Radius.circular(4)),
        ),
      ),
      cupertinoOverrideTheme: CupertinoThemeData(
        selectionHandleColor: colorScheme.primary,
      ),
      switchTheme: const SwitchThemeData(
        padding: .zero,
        materialTapTargetSize: .shrinkWrap,
        thumbIcon: WidgetStateProperty<Icon?>.fromMap(
          <WidgetStatesConstraint, Icon?>{
            WidgetState.selected: Icon(Icons.done),
            WidgetState.any: null,
          },
        ),
      ),
      expansionTileTheme: const ExpansionTileThemeData(
        shape: Border(),
        collapsedShape: Border(),
      ),
      listTileTheme: const ListTileThemeData(controlAffinity: .leading),
      filledButtonTheme: useStandardDesktopColors
          ? FilledButtonThemeData(
              style: ButtonStyle(
                shadowColor: const WidgetStatePropertyAll(Colors.transparent),
                backgroundColor: WidgetStateProperty.resolveWith((states) {
                  if (states.contains(WidgetState.disabled)) {
                    return scheme.onSurface.withValues(alpha: 0.12);
                  }
                  return scheme.surfaceContainerHighest;
                }),
                foregroundColor: WidgetStateProperty.resolveWith((states) {
                  if (states.contains(WidgetState.disabled)) {
                    return scheme.onSurface.withValues(alpha: 0.38);
                  }
                  return scheme.onSurface;
                }),
                overlayColor: WidgetStateProperty.resolveWith((states) {
                  if (states.contains(WidgetState.disabled)) return null;
                  return scheme.onSurface.withValues(alpha: 0.08);
                }),
              ),
            )
          : const FilledButtonThemeData(
              style: ButtonStyle(
                shadowColor: WidgetStatePropertyAll(Colors.transparent),
              ),
            ),
      textButtonTheme: useStandardDesktopColors
          ? TextButtonThemeData(
              style: ButtonStyle(
                foregroundColor: WidgetStateProperty.resolveWith((states) {
                  if (states.contains(WidgetState.disabled)) {
                    return scheme.onSurface.withValues(alpha: 0.38);
                  }
                  return scheme.onSurface;
                }),
                overlayColor: WidgetStateProperty.resolveWith((states) {
                  if (states.contains(WidgetState.disabled)) return null;
                  return scheme.onSurface.withValues(alpha: 0.06);
                }),
              ),
            )
          : null,
      outlinedButtonTheme: useStandardDesktopColors
          ? OutlinedButtonThemeData(
              style: ButtonStyle(
                foregroundColor: WidgetStateProperty.resolveWith((states) {
                  if (states.contains(WidgetState.disabled)) {
                    return scheme.onSurface.withValues(alpha: 0.38);
                  }
                  return scheme.onSurface;
                }),
                overlayColor: WidgetStateProperty.resolveWith((states) {
                  if (states.contains(WidgetState.disabled)) return null;
                  return scheme.onSurface.withValues(alpha: 0.06);
                }),
              ),
            )
          : null,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: ZoomPageTransitionsBuilder(),
        },
      ),
    );
    // 纯黑主题优先，保持既有行为不变
    if (isDark && Pref.isPureBlackTheme) {
      return darkenTheme(theme);
    }
    // 仅「黑色」独立配色继续走旧覆盖；标准深色已直接使用新规范令牌。
    if (isDark &&
        PlatformUtils.isDesktop &&
        Pref.darkThemeColor != DarkThemeColor.standard) {
      return applyDesktopDarkBackground(theme);
    }
    return theme;
  }

  /// 桌面端深色模式背景配色：把「主功能区」背景换成用户在
  /// 「深色模式颜色」里选择的颜色（见 [Pref.darkThemeColor]）。
  ///
  /// 只覆盖与主功能区底色直接相关、且当前就等于 `colorScheme.surface` 的三处：
  ///   - `canvasColor`：`Material`（主壳及各页 SimpleScaffold）的默认底色
  ///   - `scaffoldBackgroundColor`：原生 `Scaffold` 页面的底色
  ///   - `appBarTheme.backgroundColor`：顶栏（原本取 `colorScheme.surface`，
  ///     与主功能区同色，不一起改会在顶栏下方露出接缝）
  /// 卡片、弹窗、弹出菜单、搜索框、文字与图标仍走 ColorScheme，不受影响。
  ///
  /// 侧栏背景与主功能区共用同一层 Material，因此无法在此处区分，
  /// 由主壳（pages/main/view.dart）按同一 Pref 单独绘制。
  static ThemeData applyDesktopDarkBackground(ThemeData theme) {
    final content = Pref.darkThemeColor.content;
    return theme.copyWith(
      canvasColor: content,
      scaffoldBackgroundColor: content,
      appBarTheme: theme.appBarTheme.copyWith(backgroundColor: content),
    );
  }

  static ThemeData darkenTheme(ThemeData theme) {
    final colorScheme = theme.colorScheme;
    final color = colorScheme.surfaceContainerHighest.darken(0.7);
    return theme.copyWith(
      canvasColor: Colors.black,
      scaffoldBackgroundColor: Colors.black,
      appBarTheme: theme.appBarTheme.copyWith(
        backgroundColor: Colors.black,
      ),
      cardTheme: theme.cardTheme.copyWith(
        color: colorScheme.surfaceContainer.darken(0.75),
      ),
      dialogTheme: theme.dialogTheme.copyWith(backgroundColor: color),
      bottomSheetTheme: theme.bottomSheetTheme.copyWith(
        backgroundColor: color,
      ),
      bottomNavigationBarTheme: theme.bottomNavigationBarTheme.copyWith(
        backgroundColor: color,
      ),
      navigationBarTheme: theme.navigationBarTheme.copyWith(
        backgroundColor: color,
      ),
      navigationRailTheme: theme.navigationRailTheme.copyWith(
        backgroundColor: Colors.black,
      ),
      popupMenuTheme: theme.popupMenuTheme.copyWith(color: color),
      colorScheme: colorScheme.copyWith(
        primary: colorScheme.primary.darken(0.1),
        onPrimary: colorScheme.onPrimary.darken(0.1),
        primaryContainer: colorScheme.primaryContainer.darken(0.1),
        onPrimaryContainer: colorScheme.onPrimaryContainer.darken(0.1),
        inversePrimary: colorScheme.inversePrimary.darken(0.1),
        secondary: colorScheme.secondary.darken(0.05),
        onSecondary: colorScheme.onSecondary.darken(0.05),
        secondaryContainer: colorScheme.secondaryContainer.darken(0.05),
        onSecondaryContainer: colorScheme.onSecondaryContainer.darken(0.05),
        error: colorScheme.error.darken(0.05),
        surface: Colors.black,
        onSurface: colorScheme.onSurface.darken(0.15),
        surfaceTint: colorScheme.surfaceTint.darken(),
        inverseSurface: colorScheme.inverseSurface.darken(),
        onInverseSurface: colorScheme.onInverseSurface.darken(),
        surfaceContainer: colorScheme.surfaceContainer.darken(),
        surfaceContainerHigh: colorScheme.surfaceContainerHigh.darken(),
        surfaceContainerHighest: colorScheme.surfaceContainerHighest.darken(
          0.4,
        ),
      ),
    );
  }
}

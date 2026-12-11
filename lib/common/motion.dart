import 'package:material_ui/material_ui.dart';

/// Cross-platform motion tokens for PiliPlus.
///
/// Keep this file free of app-specific widgets and platform helpers so it can
/// be imported from widgets, controllers, and route code alike.
abstract final class MotionTokens {
  // ===== Durations =====

  /// Press / tap feedback.
  static const Duration press = Duration(milliseconds: 90);

  /// Hover, selection tint, small color changes.
  static const Duration hover = Duration(milliseconds: 120);

  /// Icon switches, toasts, small hints, short slides.
  static const Duration control = Duration(milliseconds: 150);

  /// Popup menus, tooltips, light overlays.
  static const Duration menu = Duration(milliseconds: 180);

  /// Bottom sheets, side panels, top/bottom bars, content-page entrances.
  static const Duration panel = Duration(milliseconds: 220);

  /// Page transitions and full-screen surfaces.
  static const Duration page = Duration(milliseconds: 240);

  /// Exit is normally faster than enter.
  static const Duration exit = Duration(milliseconds: 140);

  // ===== Curves =====

  /// Default entrance / expansion curve.
  static const Curve enter = Curves.easeOutCubic;

  /// Hover, controls, and reversible movement.
  static const Curve move = Curves.fastOutSlowIn;

  /// Exit / collapse curve.
  static const Curve exitCurve = Curves.easeInCubic;

  /// Only for large surfaces; keep the duration short (<= panel).
  static const Curve emphasized = Curves.easeInOutCubicEmphasized;

  /// System "reduce motion" preference.
  ///
  /// Only [MediaQueryData.disableAnimations] is treated as "disable
  /// animations". [MediaQueryData.accessibleNavigation] is intentionally
  /// evaluated separately (see [accessibleNavigation]) and must not be
  /// merged into this check: accessible navigation changes focus/keyboard
  /// behavior, not the desire for visual motion.
  static bool reduceMotion(BuildContext context) {
    final mediaQuery = MediaQuery.maybeOf(context);
    final platform = WidgetsBinding
        .instance
        .platformDispatcher
        .accessibilityFeatures
        .disableAnimations;
    return (mediaQuery?.disableAnimations ?? false) || platform;
  }

  /// Platform-only reduce-motion check for code that has no [BuildContext]
  /// (for example a Route created before it is built).
  static bool reduceMotionFromPlatform() => WidgetsBinding
      .instance
      .platformDispatcher
      .accessibilityFeatures
      .disableAnimations;

  /// Accessible-navigation preference, evaluated independently from
  /// [reduceMotion]. Do not use this to disable all animations.
  static bool accessibleNavigation(BuildContext context) {
    final mediaQuery = MediaQuery.maybeOf(context);
    final platform = WidgetsBinding
        .instance
        .platformDispatcher
        .accessibilityFeatures
        .accessibleNavigation;
    return (mediaQuery?.accessibleNavigation ?? false) || platform;
  }

  /// Returns [normal], or [Duration.zero] when the system asks for reduced
  /// motion.
  static Duration durationOf(BuildContext context, Duration normal) =>
      reduceMotion(context) ? Duration.zero : normal;

  /// Context-free variant for route constructors.
  static Duration durationFromPlatform(Duration normal) =>
      reduceMotionFromPlatform() ? Duration.zero : normal;
}

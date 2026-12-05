/// 当前页面临时 Overlay 的返回（Esc）委托。
///
/// `main.dart` 在桌面端先于焦点系统接收 Esc；预览层不是 Navigator route，
/// 因此需要在这里登记一个活动预览的关闭回调，由全局 early handler 优先调用。
abstract final class OverlayBackDispatcher {
  static bool Function()? _handler;

  static void register(bool Function() handler) {
    _handler = handler;
  }

  static void unregister(bool Function() handler) {
    if (identical(_handler, handler)) _handler = null;
  }

  /// 返回 true 表示本次返回事件已被活动 Overlay 消费。
  static bool handleBack() {
    final handler = _handler;
    if (handler == null) return false;
    return handler();
  }
}

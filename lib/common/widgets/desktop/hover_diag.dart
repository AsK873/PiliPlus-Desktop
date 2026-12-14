import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Hover 诊断总开关。
///
/// 只有 Debug 构建并且显式传入
/// `--dart-define=HOVER_DIAG=true` 时才为 true。
/// Release 下 `kDebugMode` 为 false，配合 const 可被 tree-shake。
const bool hoverDiagEnabled =
    kDebugMode && bool.fromEnvironment('HOVER_DIAG', defaultValue: false);

/// Hover 诊断日志。
///
/// 只做低频结构化输出，不持有 BuildContext，不写文件。
/// 日志格式固定以 `[HOVER_DIAG]` 开头，便于从普通日志中筛选。
abstract final class HoverDiag {
  static int _seq = 0;
  static int _state = 0;
  static final Stopwatch _clock = Stopwatch()..start();
  static final String runId =
      DateTime.now().millisecondsSinceEpoch.toRadixString(36);
  static final Map<Object, HoverDiagCardTarget> _cardTargets =
      Map<Object, HoverDiagCardTarget>.identity();

  static Iterable<HoverDiagCardTarget> get cardTargets =>
      _cardTargets.values;

  static HoverDiagCardTarget? cardTargetFor(Object target) =>
      _cardTargets[target];

  static void registerCardTarget(
    Object target, {
    required String id,
    int? index,
    int? state,
  }) {
    _cardTargets[target] = HoverDiagCardTarget(
      target: target,
      id: id,
      bvid: id.startsWith('bvid:') ? id.substring(5) : null,
      index: index,
      state: state,
    );
  }

  static void unregisterCardTarget(Object target) {
    _cardTargets.remove(target);
  }

  /// UNKNOWN / NORMAL / MAXIMIZED / RESTORED.
  /// 只由现有窗口回调或显式测试标记设置，不从异步 API 推断。
  static String windowState = 'UNKNOWN';

  static int nowMs() => _clock.elapsedMilliseconds;

  static void setWindowState(String value) {
    windowState = value;
  }

  static int nextStateId() => ++_state;

  static void log(
    String event, {
    String? layer,
    String? id,
    String? bvid,
    int? index,
    int? state,
    String? hover,
    String? source,
    String? oldId,
    String? newId,
    int? oldIndex,
    int? newIndex,
    int? device,
    int? pointer,
    Offset? globalPosition,
    Offset? localPosition,
    Offset? delta,
    int? buttons,
    String? kind,
    int? eventTimeMs,
    int? postFrameMs,
    int? viewId,
    int? pathCount,
    int? annotationCount,
    String? cardMatch,
    String? pathSummary,
    String? targetId,
    String? targetBvid,
    int? targetIndex,
    int? targetState,
    bool? targetAttached,
    String? targetRect,
    String? targetLocal,
    String? targetPaintBounds,
    String? geometry,
    Size? media,
    Size? view,
    double? dpr,
    Size? rectSize,
    Offset? rectTopLeft,
    String? windowStateOverride,
  }) {
    if (!hoverDiagEnabled) return;
    final seq = (++_seq).toString().padLeft(6, '0');
    final resolvedBvid = bvid ??
        (id != null && id.startsWith('bvid:') ? id.substring(5) : null);
    final parts = <String>[
      '[HOVER_DIAG]',
      'run=$runId',
      'seq=$seq',
      't=${_clock.elapsedMilliseconds}ms',
      'event=$event',
      'layer=${layer ?? 'CARD'}',
      'window=${windowStateOverride ?? windowState}',
      'id=${id ?? 'n/a'}',
      'bvid=${resolvedBvid ?? 'n/a'}',
      'index=${index?.toString() ?? 'n/a'}',
      'state=${state == null ? 'n/a' : 'S$state'}',
      'hover=${hover ?? 'n/a'}',
      'source=${source ?? 'n/a'}',
      'oldId=${oldId ?? 'n/a'}',
      'newId=${newId ?? 'n/a'}',
      'oldIndex=${oldIndex?.toString() ?? 'n/a'}',
      'newIndex=${newIndex?.toString() ?? 'n/a'}',
      'device=${device?.toString() ?? 'n/a'}',
      'pointer=${pointer?.toString() ?? 'n/a'}',
      'global=${_fmtOffset(globalPosition)}',
      'local=${_fmtOffset(localPosition)}',
      'delta=${_fmtOffset(delta)}',
      'buttons=${buttons?.toString() ?? 'n/a'}',
      'kind=${kind ?? 'n/a'}',
      'eventTime=${eventTimeMs?.toString() ?? 'n/a'}',
      'postFrame=${postFrameMs?.toString() ?? 'n/a'}',
      'viewId=${viewId?.toString() ?? 'n/a'}',
      'pathCount=${pathCount?.toString() ?? 'n/a'}',
      'annotationCount=${annotationCount?.toString() ?? 'n/a'}',
      'cardMatch=${cardMatch ?? 'n/a'}',
      'path=${pathSummary ?? 'n/a'}',
      'targetId=${targetId ?? 'n/a'}',
      'targetBvid=${targetBvid ?? 'n/a'}',
      'targetIndex=${targetIndex?.toString() ?? 'n/a'}',
      'targetState=${targetState == null ? 'n/a' : 'S$targetState'}',
      'targetAttached=${targetAttached?.toString() ?? 'n/a'}',
      'targetRect=${targetRect ?? 'n/a'}',
      'targetLocal=${targetLocal ?? 'n/a'}',
      'targetPaintBounds=${targetPaintBounds ?? 'n/a'}',
      'geometry=${geometry ?? 'n/a'}',
      if (media != null) 'media=${media.width}x${media.height}',
      if (view != null) 'view=${view.width}x${view.height}',
      if (dpr != null) 'dpr=$dpr',
      if (rectSize != null)
        'rect=${rectSize.width.toStringAsFixed(1)}x'
            '${rectSize.height.toStringAsFixed(1)}',
      if (rectTopLeft != null)
        'topLeft=${rectTopLeft.dx.toStringAsFixed(1)},'
            '${rectTopLeft.dy.toStringAsFixed(1)}',
    ];
    debugPrint(parts.join(' '));
  }

  static String _fmtOffset(Offset? value) {
    if (value == null) return 'n/a';
    return '${value.dx.toStringAsFixed(1)},${value.dy.toStringAsFixed(1)}';
  }
}

class HoverDiagCardTarget {
  const HoverDiagCardTarget({
    required this.target,
    required this.id,
    this.bvid,
    this.index,
    this.state,
  });

  final Object target;
  final String id;
  final String? bvid;
  final int? index;
  final int? state;
}

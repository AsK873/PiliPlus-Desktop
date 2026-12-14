import 'package:PiliPlus/common/widgets/desktop/hover_diag.dart';
import 'package:flutter/gestures.dart'
    show
        HitTestResult,
        PointerHoverEvent,
        PointerMoveEvent,
        PointerScrollEvent;
import 'package:flutter/rendering.dart'
    show BoxHitTestEntry, RenderBox, RenderMouseRegion;
import 'package:flutter/services.dart' show MouseTrackerAnnotation;
import 'package:material_ui/material_ui.dart';

/// 只用于 HOVER_DIAG 的父级指针观测层。
///
/// 结构：
/// MouseRegion（父级 enter/hover/exit）
///   → Listener（原始 pointer）
///      → child
///
/// 不消费事件、不改变子级 opaque/hitTestBehavior。
class HoverDiagPointerScope extends StatefulWidget {
  const HoverDiagPointerScope({
    super.key,
    required this.child,
    this.region = 'home-grid',
  });

  final Widget child;
  final String region;

  @override
  State<HoverDiagPointerScope> createState() => _HoverDiagPointerScopeState();
}

class _HoverDiagPointerScopeState extends State<HoverDiagPointerScope> {
  int _lastPointerMs = 0;
  Offset? _lastPointerPos;
  int _lastParentMs = 0;
  Offset? _lastParentPos;

  bool _sampleScheduled = false;
  Offset? _pendingGlobal;
  Offset? _pendingLocal;
  int? _pendingEventTimeMs;
  int? _pendingPointer;
  int? _pendingDevice;
  String? _lastSampleWindow;

  bool _shouldLogHover(int lastMs, Offset? lastPos, Offset pos) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final moved = lastPos == null || (pos - lastPos).distance >= 4;
    if (!moved && now - lastMs < 100) return false;
    return now - lastMs >= 100 || moved;
  }

  void _logPointer(
    String type,
    PointerEvent event, {
    bool throttle = false,
  }) {
    if (!hoverDiagEnabled) return;
    if (throttle &&
        !_shouldLogHover(_lastPointerMs, _lastPointerPos, event.position)) {
      return;
    }
    _lastPointerMs = DateTime.now().millisecondsSinceEpoch;
    _lastPointerPos = event.position;
    Offset? delta;
    if (event is PointerScrollEvent) {
      delta = event.scrollDelta;
    } else if (event is PointerMoveEvent || event is PointerHoverEvent) {
      delta = event.delta;
    }
    HoverDiag.log(
      'POINTER_$type',
      layer: 'POINTER',
      device: event.device,
      pointer: event.pointer,
      globalPosition: event.position,
      localPosition: event.localPosition,
      delta: delta,
      buttons: event.buttons,
      kind: event.kind.name,
      eventTimeMs: event.timeStamp.inMilliseconds,
      source: widget.region,
    );
  }

  bool _logParent(
    String type,
    PointerEvent event, {
    bool throttle = false,
  }) {
    if (!hoverDiagEnabled) return false;
    if (throttle &&
        !_shouldLogHover(_lastParentMs, _lastParentPos, event.position)) {
      return false;
    }
    _lastParentMs = DateTime.now().millisecondsSinceEpoch;
    _lastParentPos = event.position;
    HoverDiag.log(
      'PARENT_$type',
      layer: 'PARENT',
      device: event.device,
      pointer: event.pointer,
      globalPosition: event.position,
      localPosition: event.localPosition,
      delta: event is PointerHoverEvent ? event.delta : null,
      buttons: event.buttons,
      kind: event.kind.name,
      eventTimeMs: event.timeStamp.inMilliseconds,
      source: widget.region,
    );
    return true;
  }

  void _queueHitTestSample(PointerEvent event) {
    if (!hoverDiagEnabled) return;
    _pendingGlobal = event.position;
    _pendingLocal = event.localPosition;
    _pendingEventTimeMs = event.timeStamp.inMilliseconds;
    _pendingPointer = event.pointer;
    _pendingDevice = event.device;
    _lastSampleWindow = HoverDiag.windowState;
    if (_sampleScheduled) return;
    _sampleScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _sampleScheduled = false;
      if (!mounted) return;
      _runHitTestSample();
    });
  }

  void _runHitTestSample() {
    final global = _pendingGlobal;
    final local = _pendingLocal;
    final eventTimeMs = _pendingEventTimeMs;
    final pointer = _pendingPointer;
    final device = _pendingDevice;
    _pendingGlobal = null;
    _pendingLocal = null;
    _pendingEventTimeMs = null;
    _pendingPointer = null;
    _pendingDevice = null;
    if (global == null || !mounted) return;

    final view = View.of(context);
    final result = HitTestResult();
    try {
      WidgetsBinding.instance.hitTestInView(result, global, view.viewId);
    } catch (error) {
      HoverDiag.log(
        'HITTEST_ERROR',
        layer: 'HITTEST',
        device: device,
        pointer: pointer,
        globalPosition: global,
        localPosition: local,
        eventTimeMs: eventTimeMs,
        viewId: view.viewId,
        source: '$error',
      );
      return;
    }

    final postFrameMs = HoverDiag.nowMs();
    final path = result.path.toList();
    HoverDiagCardTarget? pathTarget;
    for (final entry in path) {
      final target = HoverDiag.cardTargetFor(entry.target);
      if (target != null) {
        pathTarget ??= target;
      }
    }

    final candidates = <HoverDiagCardTarget>[];
    for (final target in HoverDiag.cardTargets) {
      final object = target.target;
      if (object is! RenderBox || !object.attached || !object.hasSize) {
        continue;
      }
      final targetLocal = object.globalToLocal(global);
      if (object.size.contains(targetLocal)) {
        candidates.add(target);
      }
    }

    final expected = pathTarget ?? (candidates.length == 1 ? candidates.single : null);
    final cardMatch = expected == null
        ? 'UNKNOWN'
        : pathTarget != null
        ? 'MATCH'
        : 'NO_MATCH';

    RenderBox? targetBox;
    String? targetRect;
    String? targetLocalText;
    String? targetPaintBounds;
    bool? targetAttached;
    if (expected?.target is RenderBox) {
      targetBox = expected!.target as RenderBox;
      targetAttached = targetBox.attached;
      if (targetBox.hasSize) {
        final topLeft = targetBox.localToGlobal(Offset.zero);
        final targetLocal = targetBox.globalToLocal(global);
        targetRect =
            '${targetBox.size.width.toStringAsFixed(1)}x'
            '${targetBox.size.height.toStringAsFixed(1)}'
            '@${topLeft.dx.toStringAsFixed(1)},'
            '${topLeft.dy.toStringAsFixed(1)}';
        targetLocalText =
            '${targetLocal.dx.toStringAsFixed(1)},'
            '${targetLocal.dy.toStringAsFixed(1)}';
        targetPaintBounds = targetBox.paintBounds
            .toString()
            .replaceAll(' ', '_');
      }
    }

    final annotations = path
        .where((entry) => entry.target is MouseTrackerAnnotation)
        .length;
    final regions = path
        .where((entry) => entry.target is RenderMouseRegion)
        .length;

    final summary = StringBuffer();
    for (var i = 0; i < path.length; i++) {
      if (i > 0) summary.write('|');
      final entry = path[i];
      final target = entry.target;
      summary.write('$i:${target.runtimeType}#${identityHashCode(target)}');
      if (entry is BoxHitTestEntry) {
        summary.write('@${entry.localPosition.dx.toStringAsFixed(1)},'
            '${entry.localPosition.dy.toStringAsFixed(1)}');
      }
      final card = HoverDiag.cardTargetFor(target);
      if (card != null) {
        summary.write('{card=${card.id},index=${card.index}}');
      }
    }

    HoverDiag.log(
      'HITTEST_SAMPLE',
      layer: 'HITTEST',
      id: expected?.id,
      bvid: expected?.bvid,
      index: expected?.index,
      state: expected?.state,
      device: device,
      pointer: pointer,
      globalPosition: global,
      localPosition: local,
      eventTimeMs: eventTimeMs,
      postFrameMs: postFrameMs,
      viewId: view.viewId,
      pathCount: path.length,
      annotationCount: annotations,
      cardMatch: cardMatch,
      targetId: expected?.id,
      targetBvid: expected?.bvid,
      targetIndex: expected?.index,
      targetState: expected?.state,
      targetAttached: targetAttached,
      targetRect: targetRect,
      targetLocal: targetLocalText,
      targetPaintBounds: targetPaintBounds,
      source: widget.region,
      windowStateOverride: HoverDiag.windowState,
      media: MediaQuery.sizeOf(context),
      view: view.physicalSize,
      dpr: view.devicePixelRatio,
    );
    HoverDiag.log(
      'HITTEST_PATH',
      layer: 'HITTEST',
      id: expected?.id,
      bvid: expected?.bvid,
      index: expected?.index,
      state: expected?.state,
      globalPosition: global,
      eventTimeMs: eventTimeMs,
      viewId: view.viewId,
      pathCount: path.length,
      annotationCount: annotations,
      cardMatch: cardMatch,
      targetId: expected?.id,
      targetBvid: expected?.bvid,
      targetIndex: expected?.index,
      targetState: expected?.state,
      targetAttached: targetAttached,
      targetRect: targetRect,
      targetLocal: targetLocalText,
      targetPaintBounds: targetPaintBounds,
      pathSummary: summary.toString(),
      source: 'regions=$regions,annotations=$annotations',
    );
    HoverDiag.log(
      'HITTEST_CARD_MATCH',
      layer: 'HITTEST',
      id: expected?.id,
      bvid: expected?.bvid,
      index: expected?.index,
      state: expected?.state,
      cardMatch: cardMatch,
      targetId: expected?.id,
      targetBvid: expected?.bvid,
      targetIndex: expected?.index,
      targetState: expected?.state,
      targetAttached: targetAttached,
      targetRect: targetRect,
      targetLocal: targetLocalText,
      targetPaintBounds: targetPaintBounds,
      pathCount: path.length,
      annotationCount: annotations,
      source: pathTarget != null
          ? 'pathTarget'
          : candidates.length == 1
          ? 'geometryCandidate'
          : 'unknown',
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!hoverDiagEnabled) return widget.child;

    Widget content = Listener(
      behavior: HitTestBehavior.deferToChild,
      onPointerHover: (event) => _logPointer('HOVER', event, throttle: true),
      onPointerMove: (event) => _logPointer('MOVE', event, throttle: true),
      onPointerDown: (event) => _logPointer('DOWN', event),
      onPointerUp: (event) => _logPointer('UP', event),
      onPointerSignal: (event) => _logPointer('SIGNAL', event),
      child: widget.child,
    );

    content = MouseRegion(
      opaque: false,
      hitTestBehavior: HitTestBehavior.translucent,
      onEnter: (event) {
        _logParent('ENTER', event);
        _queueHitTestSample(event);
      },
      onHover: (event) {
        final stateChanged = _lastSampleWindow != HoverDiag.windowState;
        if (_logParent('HOVER', event, throttle: !stateChanged)) {
          _queueHitTestSample(event);
        }
      },
      onExit: (event) => _logParent('EXIT', event),
      child: content,
    );

    return content;
  }
}

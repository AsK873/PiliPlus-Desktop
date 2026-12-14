// =============================================================
// PiliPlus Windows 妗岄潰鍖?路 鍗＄墖鎮仠鍙嶉锛堢函 UI锛?
// 妗岄潰 hover锛氳交寰彁浜?+ 鍦嗚鎻忚竟 + 鎵嬪瀷鍏夋爣锛屼粎浣滆瑙夊弽棣堬紝
// 涓嶅惈鐐瑰嚮/鑿滃崟閫昏緫锛涚敱淇℃伅娴佸悇椤垫寜闇€鍖呰鍗＄墖浣跨敤銆?
// =============================================================
import 'dart:async';

import 'package:PiliPlus/common/motion.dart';
import 'package:PiliPlus/common/widgets/desktop/hover_diag.dart';
import 'package:flutter/gestures.dart'
    show
        HitTestResult,
        PointerCancelEvent,
        PointerDownEvent,
        PointerEnterEvent,
        PointerEvent,
        PointerExitEvent,
        PointerHoverEvent,
        PointerUpEvent;
import 'package:flutter/rendering.dart'
    show BoxHitTestEntry, RenderBox, RenderMouseRegion;
import 'package:flutter/services.dart' show MouseTrackerAnnotation;
import 'package:material_ui/material_ui.dart';

class HoverCard extends StatefulWidget {
  const HoverCard({
    super.key,
    required this.child,
    this.duration = MotionTokens.hover,
    this.onHoverDelay,
    this.hoverDelay = const Duration(milliseconds: 400),
    this.diagId,
    this.diagIndex,
  });

  final Widget child;
  final Duration duration;

  /// 鎮仠鍋滅暀 [hoverDelay] 鍚庤Е鍙戜竴娆★紙鐢ㄤ簬棰勫彇绛変綆浼樺厛绾у姩浣滐級锛?
  /// 鏈仠鐣欐弧鍗崇寮€涓嶄細瑙﹀彂銆?
  final VoidCallback? onHoverDelay;
  final Duration hoverDelay;

  /// 璇婃柇鐢細鍗＄墖绋冲畾韬唤锛堝 bvid:... / aid:...锛夛紱姝ｅ紡杩愯涓嶅弬涓庨€昏緫銆?
  final String? diagId;

  /// 璇婃柇鐢細褰撳墠缃戞牸 index锛涙寮忚繍琛屼笉鍙備笌閫昏緫銆?
  final int? diagIndex;

  @override
  State<HoverCard> createState() => _HoverCardState();
}

class _HoverCardState extends State<HoverCard> {
  bool _hover = false;
  Timer? _hoverTimer;
  int? _diagStateId;

  int _lastPointerMs = 0;
  Offset? _lastPointerPos;
  bool _hitTestScheduled = false;
  Offset? _pendingGlobalPosition;
  int? _pendingEventTimeMs;
  int? _pendingPointer;
  int? _pendingDevice;
  Object? _diagRenderTarget;

  String get _diagId => widget.diagId ?? 'unknown';

  void _logDiag(
    String event, {
    String? hover,
    String? source,
    String? oldId,
    String? newId,
    int? oldIndex,
    int? newIndex,
    bool withContext = false,
    PointerEvent? pointerEvent,
    String layer = 'CARD',
  }) {
    if (!hoverDiagEnabled) return;
    Size? media;
    Size? view;
    double? dpr;
    if (withContext && mounted) {
      media = MediaQuery.sizeOf(context);
      final viewOf = View.of(context);
      view = viewOf.physicalSize;
      dpr = viewOf.devicePixelRatio;
    }
    HoverDiag.log(
      event,
      layer: layer,
      id: _diagId,
      index: widget.diagIndex,
      state: _diagStateId,
      hover: hover,
      source: source,
      oldId: oldId,
      newId: newId,
      oldIndex: oldIndex,
      newIndex: newIndex,
      device: pointerEvent?.device,
      pointer: pointerEvent?.pointer,
      globalPosition: pointerEvent?.position,
      localPosition: pointerEvent?.localPosition,
      buttons: pointerEvent?.buttons,
      kind: pointerEvent?.kind.name,
      eventTimeMs: pointerEvent?.timeStamp.inMilliseconds,
      media: media,
      view: view,
      dpr: dpr,
    );
  }

  void _queueHitTest(PointerEvent event) {
    _pendingGlobalPosition = event.position;
    _pendingEventTimeMs = event.timeStamp.inMilliseconds;
    _pendingPointer = event.pointer;
    _pendingDevice = event.device;
    if (_hitTestScheduled) return;
    _hitTestScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _hitTestScheduled = false;
      if (!mounted) return;
      _runHitTestSample();
    });
  }

  void _logPointerEvent(String event, PointerEvent pointerEvent) {
    final renderObject = context.findRenderObject();
    Size? rectSize;
    Offset? rectTopLeft;
    if (renderObject is RenderBox && renderObject.hasSize) {
      rectSize = renderObject.size;
      rectTopLeft = renderObject.localToGlobal(Offset.zero);
    }
    HoverDiag.log(
      event,
      layer: 'CARD_POINTER',
      id: _diagId,
      index: widget.diagIndex,
      state: _diagStateId,
      device: pointerEvent.device,
      pointer: pointerEvent.pointer,
      globalPosition: pointerEvent.position,
      localPosition: pointerEvent.localPosition,
      buttons: pointerEvent.buttons,
      kind: pointerEvent.kind.name,
      eventTimeMs: pointerEvent.timeStamp.inMilliseconds,
      rectSize: rectSize,
      rectTopLeft: rectTopLeft,
      source: event,
    );
  }

  void _onCardPointerDown(PointerDownEvent event) {
    if (!hoverDiagEnabled) return;
    _logPointerEvent('CARD_POINTER_DOWN', event);
    _queueHitTest(event);
  }

  void _onCardPointerUp(PointerUpEvent event) {
    if (!hoverDiagEnabled) return;
    _logPointerEvent('CARD_POINTER_UP', event);
    _queueHitTest(event);
  }

  void _onCardPointerCancel(PointerCancelEvent event) {
    if (!hoverDiagEnabled) return;
    _logPointerEvent('CARD_POINTER_CANCEL', event);
    _queueHitTest(event);
  }

  void _onCardPointerHover(PointerHoverEvent event) {
    if (!hoverDiagEnabled) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final moved =
        _lastPointerPos == null ||
        (event.position - _lastPointerPos!).distance >= 4;
    if (!moved && now - _lastPointerMs < 100) return;
    _lastPointerMs = now;
    _lastPointerPos = event.position;

    _logDiag(
      'CARD_LISTENER_HOVER',
      layer: 'CARD_LISTENER',
      source: 'onPointerHover',
      pointerEvent: event,
    );
    _queueHitTest(event);
  }

  void _runHitTestSample() {
    final globalPosition = _pendingGlobalPosition;
    if (globalPosition == null || !mounted) return;
    final eventTimeMs = _pendingEventTimeMs;
    final pointer = _pendingPointer;
    final device = _pendingDevice;
    _pendingGlobalPosition = null;
    _pendingEventTimeMs = null;
    _pendingPointer = null;
    _pendingDevice = null;

    final view = View.of(context);
    final result = HitTestResult();
    try {
      WidgetsBinding.instance.hitTestInView(
        result,
        globalPosition,
        view.viewId,
      );
    } catch (error) {
      HoverDiag.log(
        'HITTEST_ERROR',
        layer: 'HITTEST',
        id: _diagId,
        index: widget.diagIndex,
        state: _diagStateId,
        device: device,
        pointer: pointer,
        globalPosition: globalPosition,
        eventTimeMs: eventTimeMs,
        viewId: view.viewId,
        source: '$error',
      );
      return;
    }

    final postFrameMs = HoverDiag.nowMs();
    final path = result.path.toList();
    final renderObject = context.findRenderObject();
    final cardRegion = renderObject is RenderMouseRegion
        ? renderObject
        : null;
    final cardMatch = cardRegion == null
        ? 'UNKNOWN'
        : path.any((entry) => identical(entry.target, cardRegion))
        ? 'MATCH'
        : 'NO_MATCH';
    final annotations = path
        .where((entry) => entry.target is MouseTrackerAnnotation)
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
    }

    HoverDiag.log(
      'HITTEST_SAMPLE',
      layer: 'HITTEST',
      id: _diagId,
      index: widget.diagIndex,
      state: _diagStateId,
      device: device,
      pointer: pointer,
      globalPosition: globalPosition,
      eventTimeMs: eventTimeMs,
      postFrameMs: postFrameMs,
      viewId: view.viewId,
      pathCount: path.length,
      annotationCount: annotations,
      cardMatch: cardMatch,
      source: renderObject?.runtimeType.toString() ?? 'n/a',
      windowStateOverride: HoverDiag.windowState,
    );
    HoverDiag.log(
      'HITTEST_PATH',
      layer: 'HITTEST',
      id: _diagId,
      index: widget.diagIndex,
      state: _diagStateId,
      globalPosition: globalPosition,
      eventTimeMs: eventTimeMs,
      pathCount: path.length,
      annotationCount: annotations,
      cardMatch: cardMatch,
      pathSummary: summary.toString(),
    );
    HoverDiag.log(
      'HITTEST_CARD_MATCH',
      layer: 'HITTEST',
      id: _diagId,
      index: widget.diagIndex,
      state: _diagStateId,
      cardMatch: cardMatch,
      source: cardRegion == null
          ? 'cardRegion=UNKNOWN'
          : 'cardRegion=${cardRegion.runtimeType}'
                '#${identityHashCode(cardRegion)}',
      pathCount: path.length,
      annotationCount: annotations,
    );
  }

  void _scheduleDiagRect() {
    if (!hoverDiagEnabled) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final renderObject = context.findRenderObject();
      if (renderObject is! RenderBox || !renderObject.hasSize) return;
      if (renderObject is RenderMouseRegion) {
        if (_diagRenderTarget != null &&
            !identical(_diagRenderTarget, renderObject)) {
          HoverDiag.unregisterCardTarget(_diagRenderTarget!);
        }
        _diagRenderTarget = renderObject;
        HoverDiag.registerCardTarget(
          renderObject,
          id: _diagId,
          index: widget.diagIndex,
          state: _diagStateId,
        );
      } else {
        HoverDiag.log(
          'TARGET_UNKNOWN',
          layer: 'CARD',
          id: _diagId,
          index: widget.diagIndex,
          state: _diagStateId,
          source: renderObject.runtimeType.toString(),
        );
      }
      HoverDiag.log(
        'RECT',
        id: _diagId,
        index: widget.diagIndex,
        state: _diagStateId,
        rectSize: renderObject.size,
        rectTopLeft: renderObject.localToGlobal(Offset.zero),
      );
    });
  }

  @override
  void initState() {
    super.initState();
    if (hoverDiagEnabled) {
      _diagStateId = HoverDiag.nextStateId();
      _logDiag('INIT', hover: 'false');
    }
    _scheduleDiagRect();
  }

  @override
  void didUpdateWidget(covariant HoverCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!hoverDiagEnabled) return;
    _logDiag(
      'UPDATE',
      hover: '$_hover',
      oldId: oldWidget.diagId,
      newId: widget.diagId,
      oldIndex: oldWidget.diagIndex,
      newIndex: widget.diagIndex,
    );
    if (oldWidget.diagId != widget.diagId ||
        oldWidget.diagIndex != widget.diagIndex) {
      _logDiag(
        'IDENTITY_CHANGED',
        hover: '$_hover',
        oldId: oldWidget.diagId,
        newId: widget.diagId,
        oldIndex: oldWidget.diagIndex,
        newIndex: widget.diagIndex,
      );
    }
    _scheduleDiagRect();
  }

  void _onEnter(PointerEnterEvent event) {
    final before = _hover;
    setState(() => _hover = true);
    _logDiag(
      'ENTER',
      hover: '$before->$_hover',
      source: 'onEnter',
      withContext: true,
      pointerEvent: event,
    );
    _scheduleDiagRect();
    final onHoverDelay = widget.onHoverDelay;
    if (onHoverDelay != null) {
      _hoverTimer?.cancel();
      _hoverTimer = Timer(widget.hoverDelay, onHoverDelay);
    }
  }

  void _onExit(PointerExitEvent event) {
    final before = _hover;
    _hoverTimer?.cancel();
    _hoverTimer = null;
    setState(() => _hover = false);
    _logDiag(
      'EXIT',
      hover: '$before->$_hover',
      source: 'onExit',
      withContext: true,
      pointerEvent: event,
    );
    _scheduleDiagRect();
  }

  @override
  void dispose() {
    if (_diagRenderTarget != null) {
      HoverDiag.unregisterCardTarget(_diagRenderTarget!);
      _diagRenderTarget = null;
    }
    _logDiag('DISPOSE', hover: '$_hover');
    _hoverTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: _onEnter,
      onExit: _onExit,
      child: Listener(
        behavior: HitTestBehavior.deferToChild,
        onPointerDown: _onCardPointerDown,
        onPointerUp: _onCardPointerUp,
        onPointerCancel: _onCardPointerCancel,
        onPointerHover: _onCardPointerHover,
        child: AnimatedContainer(
          duration: MotionTokens.durationOf(context, widget.duration),
          curve: MotionTokens.move,
          // WinUI 3 椋庢牸锛氭偓鍋滃彧鍋氳〃闈㈠井鎻愪寒锛屼笉鍋氱缉鏀?浣嶇Щ
          decoration: BoxDecoration(
            color: _hover
                ? ColorScheme.of(context).surfaceContainerHighest.withValues(
                    alpha: 0.5,
                  )
                : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          // 缁嗚竟鐢?foregroundDecoration 缁樺埗锛屽畬鍏ㄤ笉鍙備笌甯冨眬
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: _hover
                  ? ColorScheme.of(context).outlineVariant
                  : Colors.transparent,
            ),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}


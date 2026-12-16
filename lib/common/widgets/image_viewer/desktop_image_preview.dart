/*
 * This file is part of PiliPlus
 *
 * PiliPlus is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * PiliPlus is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with PiliPlus.  If not, see <https://www.gnu.org/licenses/>.
 */

import 'dart:async';
import 'dart:math' as math;

import 'package:PiliPlus/common/motion.dart';
import 'package:PiliPlus/common/widgets/desktop/desktop_tokens.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/image_viewer/hero_dialog_route.dart';
import 'package:PiliPlus/utils/image_utils.dart';
import 'package:PiliPlus/utils/overlay_back_dispatcher.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter/gestures.dart'
    show PointerScrollEvent, PointerSignalEvent;
import 'package:cached_network_image_ce/cached_network_image.dart'
    show CachedNetworkImageProvider;
import 'package:flutter/services.dart'
    show HardwareKeyboard, LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

/// 评论区图片的「当前页面临时预览层」。
///
/// 与全局 [GalleryViewer]（`PageUtils.imageView`，全屏黑色 HeroDialogRoute）
/// 完全独立：不改动全局预览的任何默认行为，只在评论区按需叠加本层。
///
/// 桌面端新增：10%–1000% 自由缩放、Ctrl+滚轮缩放、普通滚轮切图、
/// 左键拖动、双击 100%/适应窗口、底部缩放控件和左右切图按钮。
/// 移动端保持原有 PageView/保存/关闭方式。
///
/// 遮罩：`Colors.grey` @ 50% 不透明度，铺满整个当前可视区域；底下评论页仍可见；
/// 图片默认面积 ≈ 可视区域的 50%，严格等比、不拉伸、不裁剪。
/// 通用桌面静态网络图片预览项。
class DesktopPreviewImage {
  const DesktopPreviewImage({
    required this.url,
    this.displayUrl,
    this.width,
    this.height,
  });

  /// 原图 URL：保存、复制、网页打开使用。
  final String url;

  /// 实际显示 URL；为空时使用 [url]。
  final String? displayUrl;

  /// 展示图已知宽高；未知时为空，由核心解析。
  final int? width;
  final int? height;
}

enum DesktopPreviewHost { overlay, heroRoute }

class DesktopPreviewOptions {
  const DesktopPreviewOptions({
    this.host = DesktopPreviewHost.overlay,
    this.heroTags,
    this.fallbackToOriginal = true,
    this.displayQuality,
    this.onPageChanged,
  });

  final DesktopPreviewHost host;

  /// 与 images 等长；null 表示该张不使用 Hero。
  final List<String?>? heroTags;

  final bool fallbackToOriginal;

  /// NetworkImgLayer 的 quality；null 保持默认。
  final int? displayQuality;

  final ValueChanged<int>? onPageChanged;
}

final Color desktopPreviewMaskColor = Colors.grey.withValues(alpha: 0.5);

/// 图片总面积目标占可视区域面积的比例
const double _kTargetAreaRatio = 0.5;

/// 图片与可视区域边缘的安全边距
const double _kMargin = 24;

/// 桌面缩放上下限（相对 API 原图尺寸）
const double _kMaxZoom = 10.0;
const double _kZoomStep = 1.25;
const double _kScaleEpsilon = 0.01;

/// 长截图判定阈值：实际高度 / 宽度 >= 2.0。
const double _kLongImageAspectRatio = 2.0;

enum _PreviewScaleMode { fitAll, initial, original, custom }

/// 桌面滚轮意图：普通滚轮切图，Ctrl+滚轮缩放。
enum DesktopPreviewWheelAction { page, zoom }

DesktopPreviewWheelAction desktopPreviewWheelAction(bool controlPressed) =>
    controlPressed
    ? DesktopPreviewWheelAction.zoom
    : DesktopPreviewWheelAction.page;

/// 使用图片实际宽高判断是否满足长截图阈值（高 / 宽 >= 2.0）。
/// 宽高无效（非有限值或非正数）时返回 false。
bool desktopPreviewIsLongImage({
  required double width,
  required double height,
}) {
  if (!width.isFinite || !height.isFinite || width <= 0 || height <= 0) {
    return false;
  }
  return height / width >= _kLongImageAspectRatio;
}

/// 双击放大目标：Fit 小于 100% 时放大到 100%，否则不突破原图尺寸。
double desktopPreviewDoubleTapScale(double fitScale) =>
    fitScale < 1.0 ? 1.0 : fitScale;

/// 把桌面缩放值限制在动态最小 fitScale 与 1000% 上限之间。
double desktopPreviewClampZoom(
  double value, {
  required double minScale,
  double maxScale = _kMaxZoom,
}) => value.clamp(minScale, maxScale).toDouble();

/// 初始缩放：宽度不超过显示区域时 100%，否则宽度适应显示区域。
/// 不因高度超出而缩小，避免长截图文字过小。
double desktopPreviewInitialScale({
  required double displayWidth,
  required double imageWidth,
}) {
  if (displayWidth <= 0 || imageWidth <= 0) return 1.0;
  return math.min(1.0, displayWidth / imageWidth);
}

/// 动态最小缩放：必须同时允许 Fit All、初始宽度适应和 100%。
double desktopPreviewMinScale(double fitAllScale, double initialScale) =>
    math.min(fitAllScale, initialScale);

/// 计算缩放/拖动后的合法图片左上角 translation。
///
/// 坐标系为图片显示框（InteractiveViewer viewport）：图片左上角 = translation。
/// - 缩放后宽度 <= 视口：水平居中；
/// - 否则左右边缘不能同时脱离视口；
/// - 高度同理。
({double dx, double dy}) desktopPreviewClampTranslation({
  required double displayWidth,
  required double displayHeight,
  required double imageWidth,
  required double imageHeight,
  required double scale,
  required double dx,
  required double dy,
}) {
  final scaledWidth = imageWidth * scale;
  final scaledHeight = imageHeight * scale;
  final double x;
  final double y;
  if (scaledWidth <= displayWidth) {
    x = (displayWidth - scaledWidth) / 2;
  } else {
    x = dx.clamp(displayWidth - scaledWidth, 0.0);
  }
  if (scaledHeight <= displayHeight) {
    y = (displayHeight - scaledHeight) / 2;
  } else {
    y = dy.clamp(displayHeight - scaledHeight, 0.0);
  }
  return (dx: x, dy: y);
}

/// 根据「可视区域尺寸 + 图片原始宽高比」计算显示尺寸。
({double width, double height}) desktopPreviewImageSize({
  required double viewportWidth,
  required double viewportHeight,
  required double aspectRatio,
}) {
  if (!viewportWidth.isFinite ||
      !viewportHeight.isFinite ||
      viewportWidth <= 0 ||
      viewportHeight <= 0) {
    return (width: 0, height: 0);
  }
  final double aspect = (aspectRatio.isFinite && aspectRatio > 0)
      ? aspectRatio
      : 1.0;
  final double targetArea = viewportWidth * viewportHeight * _kTargetAreaRatio;
  double width = math.sqrt(targetArea * aspect);
  double height = width / aspect;

  final double maxWidth = math.max(0.0, viewportWidth - _kMargin * 2);
  final double maxHeight = math.max(0.0, viewportHeight - _kMargin * 2);
  final double scale = math.min(
    1.0,
    math.min(maxWidth / width, maxHeight / height),
  );
  width *= scale;
  height *= scale;
  return (width: width, height: height);
}

/// 打开评论区图片预览层（当前页面 Overlay，不推路由）。
/// 桌面静态图片预览会话；close 幂等。
class DesktopPreviewSession {
  DesktopPreviewSession._(this._onClosed);

  DesktopPreviewSession._closed(this._onClosed) : _closed = true;

  final VoidCallback? _onClosed;
  OverlayEntry? _entry;
  NavigatorState? _navigator;
  Route<void>? _route;
  bool _closed = false;

  bool get isOpen =>
      !_closed && ((_entry?.mounted ?? false) || (_route?.isActive ?? false));

  void close() {
    if (_closed) return;
    _closed = true;
    final entry = _entry;
    _entry = null;
    if (entry != null && entry.mounted) entry.remove();
    final nav = _navigator;
    final route = _route;
    _navigator = null;
    _route = null;
    if (route != null && route.isActive && nav != null) {
      nav.pop();
    }
    if (identical(_activeDesktopPreview, this)) _activeDesktopPreview = null;
    _onClosed?.call();
  }

  void _markRouteClosed() {
    if (_closed) return;
    _closed = true;
    _navigator = null;
    _route = null;
    if (identical(_activeDesktopPreview, this)) _activeDesktopPreview = null;
    _onClosed?.call();
  }
}

DesktopPreviewSession? _activeDesktopPreview;

/// 解析未知宽高；失败/超时返回原对象，由核心占位逻辑兜底。
Future<DesktopPreviewImage> resolveDesktopPreviewImageSize(
  BuildContext context,
  DesktopPreviewImage image, {
  int? displayQuality,
}) async {
  final w = image.width;
  final h = image.height;
  if (w != null && h != null && w > 0 && h > 0) return image;
  final provider = CachedNetworkImageProvider(
    ImageUtils.thumbnailUrl(
      image.displayUrl ?? image.url,
      displayQuality ?? 1,
    ),
  );
  final stream = provider.resolve(createLocalImageConfiguration(context));
  final completer = Completer<Size?>();
  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (info, _) {
      if (!completer.isCompleted) {
        completer.complete(
          Size(
            info.image.width.toDouble(),
            info.image.height.toDouble(),
          ),
        );
      }
      stream.removeListener(listener);
    },
    onError: (_, _) {
      if (!completer.isCompleted) completer.complete(null);
      stream.removeListener(listener);
    },
  );
  stream.addListener(listener);
  final size = await completer.future.timeout(
    const Duration(seconds: 5),
    onTimeout: () => null,
  );
  if (size == null || size.width <= 0 || size.height <= 0) return image;
  return DesktopPreviewImage(
    url: image.url,
    displayUrl: image.displayUrl,
    width: size.width.toInt(),
    height: size.height.toInt(),
  );
}

/// 打开通用桌面静态图片预览；同一时间只保留一个 active session。
DesktopPreviewSession showDesktopImagePreview(
  BuildContext context, {
  required List<DesktopPreviewImage> images,
  int initialIndex = 0,
  DesktopPreviewOptions options = const DesktopPreviewOptions(),
  VoidCallback? onClosed,
}) {
  if (images.isEmpty) {
    return DesktopPreviewSession._closed(onClosed);
  }
  _activeDesktopPreview?.close();
  final maxIndex = math.max(0, images.length - 1);
  final index = initialIndex.clamp(0, maxIndex);
  late final DesktopPreviewSession session;
  session = DesktopPreviewSession._(onClosed);

  Widget buildView({bool animateEntrance = true}) => DesktopImagePreviewView(
    images: images,
    initialIndex: index,
    heroTags: options.heroTags,
    fallbackToOriginal: options.fallbackToOriginal,
    displayQuality: options.displayQuality,
    onPageChanged: options.onPageChanged,
    onDismiss: session.close,
    animateEntrance: animateEntrance,
  );

  if (options.host == DesktopPreviewHost.heroRoute) {
    final navigator = Navigator.of(context);
    final route = HeroDialogRoute<void>(
      pageBuilder: (_, _, _) => buildView(animateEntrance: false),
    );
    session
      .._navigator = navigator
      .._route = route;
    _activeDesktopPreview = session;
    navigator.push<void>(route).whenComplete(session._markRouteClosed);
  } else {
    final entry = OverlayEntry(builder: (_) => buildView());
    session._entry = entry;
    _activeDesktopPreview = session;
    Overlay.of(context).insert(entry);
  }
  return session;
}

class DesktopImagePreviewView extends StatefulWidget {
  const DesktopImagePreviewView({
    super.key,
    required this.images,
    this.initialIndex = 0,
    this.heroTags,
    this.fallbackToOriginal = true,
    this.displayQuality,
    this.onPageChanged,
    required this.onDismiss,
    this.animateEntrance = true,
  });

  final List<DesktopPreviewImage> images;
  final int initialIndex;
  final List<String?>? heroTags;
  final bool fallbackToOriginal;
  final int? displayQuality;
  final ValueChanged<int>? onPageChanged;
  final VoidCallback onDismiss;
  final bool animateEntrance;

  @override
  State<DesktopImagePreviewView> createState() =>
      _DesktopImagePreviewViewState();
}

class _DesktopImagePreviewViewState extends State<DesktopImagePreviewView> {
  late final PageController _controller;
  late final int _initialIndex;
  late int _currentIndex;
  bool _dismissed = false;
  bool _menuOpen = false;
  FocusNode? _previousFocus;
  late final bool Function() _backHandler = () {
    if (_dismissed) return false;
    _dismiss();
    return true;
  };

  @override
  void initState() {
    super.initState();
    final maxIndex = math.max(0, widget.images.length - 1);
    _initialIndex = widget.initialIndex.clamp(0, maxIndex);
    _currentIndex = _initialIndex;
    _controller = PageController(initialPage: _initialIndex);
    _previousFocus = FocusManager.instance.primaryFocus;
    OverlayBackDispatcher.register(_backHandler);
  }

  @override
  void dispose() {
    OverlayBackDispatcher.unregister(_backHandler);
    _closeMenu();
    _controller.dispose();
    final previous = _previousFocus;
    _previousFocus = null;
    if (previous != null && previous.canRequestFocus) {
      previous.requestFocus();
    }
    super.dispose();
  }

  void _dismiss() {
    if (_dismissed) return;
    _dismissed = true;
    _closeMenu();
    widget.onDismiss();
  }

  void _onPageChanged(int index) {
    _closeMenu();
    setState(() {
      _currentIndex = index;
    });
    widget.onPageChanged?.call(index);
  }

  void _goToPage(int index) {
    final target = index.clamp(0, widget.images.length - 1);
    if (target == _currentIndex) return;
    _closeMenu();
    _controller.animateToPage(
      target,
      duration: const Duration(milliseconds: 200),
      curve: Curves.ease,
    );
  }

  void _changePage(int offset) {
    if (widget.images.length < 2) return;
    _goToPage(_currentIndex + offset);
  }

  void _showDesktopMenu(DesktopPreviewImage item, Offset globalPosition) {
    if (_menuOpen) return;
    _menuOpen = true;
    final future = showMenu(
      context: context,
      position: PageUtils.menuPosition(globalPosition),
      items: [
        PopupMenuItem(
          height: 42,
          onTap: () => ImageUtils.downloadImg([item.url]),
          child: const Text('保存图片', style: TextStyle(fontSize: 14)),
        ),
        PopupMenuItem(
          height: 42,
          onTap: () => Utils.copyText(item.url),
          child: const Text('复制链接', style: TextStyle(fontSize: 14)),
        ),
        PopupMenuItem(
          height: 42,
          onTap: () => PageUtils.launchURL(item.url),
          child: const Text('网页打开', style: TextStyle(fontSize: 14)),
        ),
      ],
    );
    future.whenComplete(() {
      if (mounted) _menuOpen = false;
    });
  }

  /// [showMenu] 是 Navigator route；关闭预览时必须先关闭它，否则会残留。
  void _closeMenu() {
    if (!_menuOpen || !mounted) return;
    _menuOpen = false;
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      // 当前 route 栈顶部是 showMenu 的 PopupRoute；不要 pop 播放器页面。
      navigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final content = _buildContent(context);
    if (!widget.animateEntrance) return content;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: MotionTokens.durationOf(context, MotionTokens.hover),
      curve: MotionTokens.enter,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (1 - t) * 4),
          child: child,
        ),
      ),
      child: content,
    );
  }

  Widget _buildContent(BuildContext context) {
    if (widget.images.isEmpty) return const SizedBox.shrink();
    return FocusScope(
      autofocus: PlatformUtils.isDesktop,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
              _changePage(-1),
          const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
              _changePage(1),
        },
        child: Focus(
          autofocus: PlatformUtils.isDesktop,
          child: PopScope<void>(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) _dismiss();
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                PageView.builder(
                  controller: _controller,
                  physics: PlatformUtils.isDesktop
                      ? const NeverScrollableScrollPhysics()
                      : const AlwaysScrollableScrollPhysics(),
                  onPageChanged: _onPageChanged,
                  itemCount: widget.images.length,
                  itemBuilder: (context, index) => _DesktopImagePage(
                    key: ValueKey(
                      '${index}-${_currentIndex}-${widget.images[index].url}',
                    ),
                    item: widget.images[index],
                    index: index,
                    total: widget.images.length,
                    heroTag: widget.heroTags?[index],
                    fallbackToOriginal: widget.fallbackToOriginal,
                    displayQuality: widget.displayQuality,
                    onDismiss: _dismiss,
                    onSecondaryTap: (item, position) =>
                        _showDesktopMenu(item, position),
                    onChangePage: _changePage,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DesktopImagePage extends StatefulWidget {
  const _DesktopImagePage({
    super.key,
    required this.item,
    required this.index,
    required this.total,
    this.heroTag,
    required this.fallbackToOriginal,
    required this.displayQuality,
    required this.onDismiss,
    required this.onSecondaryTap,
    required this.onChangePage,
  });

  final DesktopPreviewImage item;
  final int index;
  final int total;
  final String? heroTag;
  final bool fallbackToOriginal;
  final int? displayQuality;
  final VoidCallback onDismiss;
  final void Function(DesktopPreviewImage item, Offset globalPosition)
  onSecondaryTap;
  final ValueChanged<int> onChangePage;

  @override
  State<_DesktopImagePage> createState() => _DesktopImagePageState();
}

class _DesktopImagePageState extends State<_DesktopImagePage> {
  late final TransformationController _zoomController =
      TransformationController();
  Size _originalSize = Size.zero;
  bool _sizeReady = false;
  bool _sizeResolveStarted = false;
  bool _sizeError = false;
  bool _useOriginal = false;
  ImageStream? _sizeStream;
  ImageStreamListener? _sizeListener;

  bool _hovering = false;
  double _fitScale = 1.0;
  double _currentScale = 1.0;
  double _maxScale = _kMaxZoom;
  double _minScale = 1.0;
  Size _displaySize = Size.zero;
  Size? _lastViewport;
  Size? _lastOriginalSize;
  bool _configured = false;
  bool _constraining = false;
  _PreviewScaleMode _scaleMode = _PreviewScaleMode.fitAll;
  double _initialScale = 1.0;
  Offset? _doubleTapLocal;

  @override
  void initState() {
    super.initState();
    _zoomController.addListener(_onTransformChanged);
    final w = widget.item.width;
    final h = widget.item.height;
    if (w != null && h != null && w > 0 && h > 0) {
      _originalSize = Size(w.toDouble(), h.toDouble());
      _sizeReady = true;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_sizeReady && !_sizeResolveStarted) _resolveSize();
  }

  @override
  void dispose() {
    _removeSizeListener();
    _zoomController
      ..removeListener(_onTransformChanged)
      ..dispose();
    super.dispose();
  }

  String get _displaySrc => _useOriginal
      ? widget.item.url
      : (widget.item.displayUrl ?? widget.item.url);

  void _removeSizeListener() {
    final stream = _sizeStream;
    final listener = _sizeListener;
    if (stream != null && listener != null) {
      stream.removeListener(listener);
    }
    _sizeStream = null;
    _sizeListener = null;
  }

  void _resolveSize() {
    if (_sizeReady || !mounted) return;
    _sizeResolveStarted = true;
    final provider = CachedNetworkImageProvider(
      ImageUtils.thumbnailUrl(_displaySrc, widget.displayQuality ?? 1),
    );
    final stream = provider.resolve(createLocalImageConfiguration(context));
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        _removeSizeListener();
        if (!mounted) return;
        final w = info.image.width.toDouble();
        final h = info.image.height.toDouble();
        if (w <= 0 || h <= 0) {
          _onSizeError();
          return;
        }
        setState(() {
          _originalSize = Size(w, h);
          _sizeReady = true;
          _sizeError = false;
        });
      },
      onError: (_, _) {
        _removeSizeListener();
        _onSizeError();
      },
    );
    _sizeStream = stream;
    _sizeListener = listener;
    stream.addListener(listener);
  }

  void _onSizeError() {
    if (!mounted) return;
    if (widget.fallbackToOriginal &&
        !_useOriginal &&
        widget.item.displayUrl != null &&
        widget.item.displayUrl != widget.item.url) {
      _useOriginal = true;
      _sizeResolveStarted = false;
      _resolveSize();
      return;
    }
    setState(() => _sizeError = true);
  }

  void _onTransformChanged() {
    if (_constraining) return;
    final matrix = _zoomController.value;
    final scale = matrix.getMaxScaleOnAxis();
    final constrained = _constrainMatrix(matrix, scale);
    final before = matrix.getTranslation();
    final after = constrained.getTranslation();
    if ((before.x - after.x).abs() > 0.0001 ||
        (before.y - after.y).abs() > 0.0001 ||
        (scale - _currentScale).abs() > 0.0001) {
      _constraining = true;
      _zoomController.value = constrained;
      _constraining = false;
      if (mounted) {
        setState(() => _currentScale = constrained.getMaxScaleOnAxis());
      }
    }
  }

  Matrix4 _constrainMatrix(Matrix4 matrix, double scale) {
    if (!scale.isFinite || scale <= 0) {
      return _fitMatrix(_displaySize, _fitScale);
    }
    final translation = matrix.getTranslation();
    final bounds = desktopPreviewClampTranslation(
      displayWidth: _displaySize.width,
      displayHeight: _displaySize.height,
      imageWidth: _originalSize.width,
      imageHeight: _originalSize.height,
      scale: scale,
      dx: translation.x,
      dy: translation.y,
    );
    final result = matrix.clone();
    result.setTranslationRaw(bounds.dx, bounds.dy, translation.z);
    return result;
  }

  void _configureFor(Size display, Size viewport) {
    final firstConfigure = !_configured;
    final sizeChanged = !firstConfigure &&
        (display != _displaySize ||
            viewport != _lastViewport ||
            _originalSize != _lastOriginalSize);
    if (!firstConfigure && !sizeChanged) return;

    _displaySize = display;
    _lastViewport = viewport;
    _lastOriginalSize = _originalSize;
    _configured = true;
    final fit = math.min(
      display.width / _originalSize.width,
      display.height / _originalSize.height,
    );
    _fitScale = fit > 0 && fit.isFinite ? fit : 1.0;
    final useLongPreview = _useLongPreview;
    // 普通图片保持严格 Fit；长截图初始以宽度为准（小图最大 100%）。
    _initialScale = useLongPreview
        ? desktopPreviewInitialScale(
            displayWidth: display.width,
            imageWidth: _originalSize.width,
          )
        : _fitScale;
    _minScale = math.min(
      1.0,
      desktopPreviewMinScale(_fitScale, _initialScale),
    );
    _maxScale = math.max(_kMaxZoom, math.max(_fitScale, _initialScale));
    // 布局/窗口/原图尺寸变化后：普通图片回 Fit，长图回宽度优先的初始状态。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _displaySize != display) return;
      _doubleTapLocal = null;
      if (useLongPreview) {
        _setInitial();
      } else {
        _setFit();
      }
    });
  }

  Matrix4 _fitMatrix(Size display, double scale, {bool alignTop = false}) {
    final dx = (display.width - _originalSize.width * scale) / 2;
    final dy = alignTop
        ? 0.0
        : (display.height - _originalSize.height * scale) / 2;
    return Matrix4.identity()
      ..translateByDouble(dx, dy, 0, 1)
      ..scaleByDouble(scale, scale, scale, 1);
  }

  void _setFit() {
    if (!mounted || _displaySize.isEmpty) return;
    _zoomController.value = _fitMatrix(_displaySize, _fitScale);
    _currentScale = _fitScale;
    _scaleMode = _PreviewScaleMode.fitAll;
  }

  void _setInitial() {
    if (!mounted || _displaySize.isEmpty) return;
    _zoomController.value = _fitMatrix(
      _displaySize,
      _initialScale,
      alignTop: _useLongPreview,
    );
    _currentScale = _initialScale;
    _scaleMode = _PreviewScaleMode.initial;
  }

  void _applyZoom(double target, Offset local) {
    if (_displaySize.isEmpty) return;
    target = desktopPreviewClampZoom(
      target,
      minScale: _minScale,
      maxScale: _maxScale,
    );
    if ((target - _currentScale).abs() <= 0.0001) return;
    if ((target - _initialScale).abs() <= _kScaleEpsilon) {
      // 回到初始宽度适应状态：居中并清除拖动累计的 translation。
      _setInitial();
      return;
    }
    if ((target - _fitScale).abs() <= _kScaleEpsilon) {
      // Fit All：整图居中适应。
      _setFit();
      return;
    }
    final inverse = Matrix4.inverted(_zoomController.value);
    final scene = MatrixUtils.transformPoint(inverse, local);
    _zoomController.value = Matrix4.identity()
      ..translateByDouble(local.dx, local.dy, 0, 1)
      ..scaleByDouble(target, target, target, 1)
      ..translateByDouble(-scene.dx, -scene.dy, 0, 1);
    _currentScale = target;
    // 100% 原图也必须使用指针中心矩阵，不能居中早退。
    _scaleMode = (target - 1.0).abs() <= _kScaleEpsilon
        ? _PreviewScaleMode.original
        : _PreviewScaleMode.custom;
  }

  void _zoomStep(double factor, {Offset? center}) {
    _applyZoom(
      _currentScale * factor,
      center ?? _displaySize.center(Offset.zero),
    );
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (!PlatformUtils.isDesktop || event is! PointerScrollEvent) return;
    final action = desktopPreviewWheelAction(
      HardwareKeyboard.instance.isControlPressed,
    );
    if (action == DesktopPreviewWheelAction.page) {
      // 普通滚轮：切换图片（向上上一张，向下下一张）
      widget.onChangePage(event.scrollDelta.dy < 0 ? -1 : 1);
      return;
    }
    // Ctrl+滚轮：以指针为中心缩放（向上放大，向下缩小）
    final factor = math.exp(-event.scrollDelta.dy / 200);
    _zoomStep(factor, center: event.localPosition);
  }

  void _onDoubleTap() {
    final local = _doubleTapLocal ?? _displaySize.center(Offset.zero);
    if (_useLongPreview) {
      // 长截图：初始宽度适配 ↔ 100% 原图；Fit All 由底部控件负责。
      if (_scaleMode == _PreviewScaleMode.original ||
          (_currentScale - 1.0).abs() <= _kScaleEpsilon) {
        _setInitial();
      } else {
        _applyZoom(1.0, local);
      }
      return;
    }
    final target = desktopPreviewDoubleTapScale(_fitScale);
    if (_scaleMode == _PreviewScaleMode.original ||
        (_currentScale - target).abs() <= _kScaleEpsilon) {
      _setFit();
      return;
    }
    _applyZoom(target, local);
  }

  bool get _useLongPreview =>
      PlatformUtils.isDesktop &&
      desktopPreviewIsLongImage(
        width: _originalSize.width,
        height: _originalSize.height,
      );

  bool get _isZoomed => _currentScale > _fitScale * 1.01;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    if (!_sizeReady) {
      return _buildSizePlaceholder(colorScheme);
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final viewport = Size(constraints.maxWidth, constraints.maxHeight);
        final availableHeight = math.max(
          80.0,
          viewport.height - 92,
        );
        final useLongPreview = _useLongPreview;
        final Size display;
        if (useLongPreview) {
          display = Size(
            math.max(0.0, viewport.width - _kMargin * 2),
            math.max(0.0, availableHeight - _kMargin * 2),
          );
        } else {
          final size = desktopPreviewImageSize(
            viewportWidth: viewport.width,
            viewportHeight: availableHeight,
            aspectRatio: _aspectOf(widget.item),
          );
          display = Size(size.width, size.height);
        }
        _configureFor(display, viewport);
        final scale = _currentScale;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onSecondaryTapUp: PlatformUtils.isDesktop
              ? (details) =>
                    widget.onSecondaryTap(widget.item, details.globalPosition)
              : null,
          child: Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onDismiss,
                child: ColoredBox(color: desktopPreviewMaskColor),
              ),
              if (PlatformUtils.isDesktop)
                Positioned(
                  top: 12,
                  right: 12,
                  child: _buildCloseButton(colorScheme),
                ),
              Center(
                child: MouseRegion(
                  onEnter: PlatformUtils.isDesktop
                      ? (_) => _setHover(true)
                      : null,
                  onExit: PlatformUtils.isDesktop
                      ? (_) => _setHover(false)
                      : null,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: display.width,
                        height: display.height,
                        child: Listener(
                          onPointerSignal: _onPointerSignal,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Positioned.fill(
                                child: PlatformUtils.isDesktop
                                                  ? GestureDetector(
                                                      behavior: HitTestBehavior.opaque,
                                                      onTap: () {},
                                                      onDoubleTapDown: (details) =>
                                                          _doubleTapLocal =
                                                              details.localPosition,
                                                      onDoubleTap: _onDoubleTap,
                                        child: InteractiveViewer(
                                          transformationController:
                                              _zoomController,
                                          minScale: _minScale,
                                          maxScale: _maxScale,
                                          constrained: false,
                                          panEnabled: _isZoomed,
                                          scaleEnabled: true,
                                          // 滚轮由本页 Listener 接管：普通滚轮切图、Ctrl+滚轮缩放；
                                          // 把 InteractiveViewer 自身的滚轮缩放因子调到极大，
                                          // 避免同一次 PointerScrollEvent 再缩放一次。
                                          scaleFactor: 1e12,
                                          clipBehavior: Clip.hardEdge,
                                          boundaryMargin: const EdgeInsets.all(
                                            double.infinity,
                                          ),
                                          child: SizedBox(
                                            width: _originalSize.width,
                                            height: _originalSize.height,
                                            child: NetworkImgLayer(
                                              src:
                                                  widget.item.displayUrl ??
                                                  widget.item.url,
                                              fit: BoxFit.contain,
                                              width: _originalSize.width,
                                              height: _originalSize.height,
                                            ),
                                          ),
                                        ),
                                      )
                                    : GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTap: () {},
                                        child: _hero(
                                          NetworkImgLayer(
                                            src: _displaySrc,
                                            quality: widget.displayQuality ?? 1,
                                            fit: BoxFit.contain,
                                            width: display.width,
                                            height: display.height,
                                          ),
                                        ),
                                      ),
                              ),
                              if (PlatformUtils.isDesktop)
                                Positioned(
                                  top: 4,
                                  right: 4,
                                  child: AnimatedOpacity(
                                    opacity: _hovering ? 1 : 0,
                                    duration: DesktopTokens.hoverDuration,
                                    curve: DesktopTokens.curve,
                                    child: IgnorePointer(
                                      ignoring: !_hovering,
                                      child: _buildSaveButton(widget.item),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (PlatformUtils.isDesktop) ...[
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 24,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: math.max(0, viewport.width - 32),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: _buildZoomControls(colorScheme, scale),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildSizePlaceholder(ColorScheme colorScheme) {
    return Stack(
      fit: StackFit.expand,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onDismiss,
          child: ColoredBox(color: desktopPreviewMaskColor),
        ),
        if (PlatformUtils.isDesktop)
          Positioned(
            top: 12,
            right: 12,
            child: _buildCloseButton(colorScheme),
          ),
        Center(
          child: _sizeError
              ? const Icon(Icons.broken_image_outlined, size: 42)
              : const CircularProgressIndicator(),
        ),
      ],
    );
  }

  Widget _hero(Widget child) {
    final tag = widget.heroTag;
    return tag == null ? child : Hero(tag: tag, child: child);
  }

  void _setHover(bool value) {
    if (_hovering == value) return;
    setState(() => _hovering = value);
  }

  Widget _buildControlIcon({
    required IconData icon,
    required String tooltip,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return SizedBox(
      width: 44,
      height: 44,
      child: IconButton(
        onPressed: enabled ? onTap : null,
        tooltip: tooltip,
        iconSize: 22,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 44, height: 44),
        style: IconButton.styleFrom(
          foregroundColor: Colors.white.withValues(alpha: 0.94),
          disabledForegroundColor: Colors.white.withValues(alpha: 0.32),
          padding: EdgeInsets.zero,
        ),
        icon: Icon(icon),
      ),
    );
  }

  Widget _controlDivider() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Container(
        width: 1,
        height: 26,
        color: Colors.white.withValues(alpha: 0.22),
      ),
    );
  }

  Widget _buildZoomControls(ColorScheme colorScheme, double scale) {
    final canOut = scale > _minScale + 0.0001;
    final canIn = scale < _maxScale - 0.0001;
    final percent = (scale * 100).round();
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xD92B2B2B),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            _buildControlIcon(
              icon: Icons.chevron_left,
              tooltip: '上一张',
              enabled: widget.index > 0,
              onTap: () => widget.onChangePage(-1),
            ),
            _controlDivider(),
            _buildControlIcon(
              icon: Icons.remove,
              tooltip: '缩小',
              enabled: canOut,
              onTap: () => _zoomStep(1 / _kZoomStep),
            ),
            _controlDivider(),
            _buildControlIcon(
              icon: Icons.add,
              tooltip: '放大',
              enabled: canIn,
              onTap: () => _zoomStep(_kZoomStep),
            ),
            _controlDivider(),
            _buildControlIcon(
              icon: Icons.fit_screen,
              tooltip: '适应窗口',
              enabled: true,
              onTap: _setFit,
            ),
            _controlDivider(),
            SizedBox(
              width: 56,
              child: Text(
                '$percent%',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                  letterSpacing: 0.2,
                ),
              ),
            ),
            _controlDivider(),
            _buildControlIcon(
              icon: Icons.chevron_right,
              tooltip: '下一张',
              enabled: widget.index < widget.total - 1,
              onTap: () => widget.onChangePage(1),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCloseButton(ColorScheme colorScheme) {
    return IconButton(
      tooltip: '关闭',
      onPressed: widget.onDismiss,
      icon: const Icon(Icons.close),
      style: IconButton.styleFrom(
        backgroundColor: colorScheme.surfaceContainerHighest.withValues(
          alpha: 0.86,
        ),
        foregroundColor: colorScheme.onSurfaceVariant,
      ),
    );
  }

  Widget _buildSaveButton(DesktopPreviewImage item) {
    final colorScheme = ColorScheme.of(context);
    return SizedBox(
      width: 32,
      height: 32,
      child: IconButton(
        padding: EdgeInsets.zero,
        iconSize: 18,
        tooltip: '保存图片',
        onPressed: () => ImageUtils.downloadImg([item.url]),
        icon: const Icon(Icons.download),
        style: IconButton.styleFrom(
          backgroundColor: colorScheme.secondaryContainer,
          foregroundColor: colorScheme.onSecondaryContainer,
        ),
      ),
    );
  }

  double _aspectOf(DesktopPreviewImage item) {
    final w = item.width?.toDouble();
    final h = item.height?.toDouble();
    if (w == null || h == null) return 1.0;
    if (!w.isFinite || !h.isFinite || w <= 0 || h <= 0) return 1.0;
    return w / h;
  }
}

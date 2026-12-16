import 'dart:async' show Completer, StreamSubscription, Timer, unawaited;
import 'dart:convert' show ascii, utf8;
import 'dart:io' show Platform;
import 'dart:math' show max, min;
import 'dart:ui' as ui;

import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/main.dart' show windowMinimumSize;
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/common/audio_normalization.dart';
import 'package:PiliPlus/models/common/super_resolution_type.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/models/user/danmaku_rule.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/models_new/video/video_shot/data.dart';
import 'package:PiliPlus/pages/danmaku/danmaku_model.dart';
import 'package:PiliPlus/pages/sponsor_block/block_mixin.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_status.dart';
import 'package:PiliPlus/plugin/pl_player/models/double_tap_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/duration.dart';
import 'package:PiliPlus/plugin/pl_player/models/fullscreen_mode.dart';
import 'package:PiliPlus/plugin/pl_player/models/heart_beat_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/plugin/pl_player/models/video_fit_type.dart';
import 'package:PiliPlus/plugin/pl_player/utils/fullscreen.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/abortable_long_press_recognizer.dart';
import 'package:PiliPlus/services/service_locator.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/android/android_helper.dart';
import 'package:PiliPlus/utils/android/bindings.g.dart';
import 'package:PiliPlus/utils/asset_utils.dart';
import 'package:PiliPlus/utils/device_utils.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/extension/box_ext.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/feed_back.dart';
import 'package:PiliPlus/utils/image_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:archive/archive.dart' show getCrc32;
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:easy_debounce/easy_throttle.dart';
import 'package:flutter/foundation.dart' show kDebugMode, visibleForTesting;
import 'package:flutter/services.dart' show HapticFeedback, DeviceOrientation;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_volume_controller/flutter_volume_controller.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:native_device_orientation/native_device_orientation.dart';
import 'package:path/path.dart' as path;
import 'package:screen_brightness_platform_interface/screen_brightness_platform_interface.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:window_manager/window_manager.dart';

typedef PlayCallback = Future<void>? Function();

class PlPlayerController
    with BlockConfigMixin, AudioNormalizationMixin, WindowListener {
  Player? _videoPlayerController;
  VideoController? _videoController;

  static PlPlayerController? _instance;

  PlayerStatus playerStatus = .paused;

  final Rx<DataStatus> dataStatus = Rx(.none);

  Duration? seekToPos;
  bool hasToasted = false;
  final RxBool isSeeking = false.obs;

  final RxInt position = RxInt(0);
  final RxInt seekPosition = RxInt(0);
  int get progress =>
      isSeeking.value && hoverDx == null ? seekPosition.value : position.value;

  int get positionInMilliseconds =>
      videoPlayerController?.state.position.inMilliseconds ?? 0;

  final RxInt buffered = RxInt(0);

  final RxInt duration = RxInt(0);

  int durationInMilliseconds = 0;

  void updateDuration(Duration value) {
    duration.value = value.inSeconds;
    durationInMilliseconds = value.inMilliseconds;
  }

  int _playerCount = 0;

  /// 是否已经进入最终销毁流程；销毁后不再提交倍速请求。
  bool _isDisposed = false;

  late double lastPlaybackSpeed = 1.0;
  final RxDouble _playbackSpeed = Pref.playSpeedDefault.obs;
  late final RxDouble _longPressSpeed = Pref.longPressSpeedDefault.obs;

  /// 最新请求的目标倍速；与已提交的 [_playbackSpeed] 分开，连续请求只保留最新值。
  late double _desiredPlaybackSpeed = _playbackSpeed.value;

  /// 当前播放器引擎最近一次成功写入的倍速；null 表示尚无播放器或引擎尚未同步。
  double? _enginePlaybackSpeed;

  /// 单飞 drain 正在运行时非 null；此时新请求只更新 [_desiredPlaybackSpeed]。
  Future<void>? _speedDrainFuture;

  static bool get _initialMuted =>
      PlatformUtils.isDesktop && (Pref.isMuted || Pref.desktopVolume <= 0);

  final RxDouble volume = RxDouble(
    PlatformUtils.isDesktop ? (_initialMuted ? 0.0 : Pref.desktopVolume) : 1.0,
  );

  /// 上次非零音量；静音时不清空，供恢复使用。
  double _lastVolume = Pref.desktopVolume > 0 ? Pref.desktopVolume : 1.0;

  final setSystemBrightness = Pref.setSystemBrightness;

  final RxDouble brightness = (-1.0).obs;

  final RxBool showControls = false.obs;

  final RxBool showBrightnessStatus = false.obs;

  final RxBool longPressStatus = false.obs;

  final RxBool controlsLock = false.obs;

  final RxBool isFullScreen = false.obs;
  bool isLive = false;

  bool _isVertical = false;

  final Rx<VideoFitType> videoFit = Rx(.contain);

  late final RxBool continuePlayInBackground =
      Pref.continuePlayInBackground.obs;

  bool _autoPlay = false;

  // 记录历史记录
  int? _aid;
  String? _bvid;
  int? cid;
  int? _epid;
  int? _seasonId;
  int? _pgcType;
  VideoType _videoType = VideoType.ugc;
  int _heartDuration = 0;
  int? width;
  int? height;

  late final tryLook = !Accounts.get(AccountType.video).isLogin && Pref.p1080;

  late DataSource dataSource;

  Timer? _timer;
  StreamSubscription? _subForSeek;

  Box setting = GStorage.setting;

  // final Durations durations;

  String get bvid => _bvid!;

  /// 视频播放速度
  double get playbackSpeed => _playbackSpeed.value;

  // 长按倍速
  double get longPressSpeed => _longPressSpeed.value;

  /// [videoPlayerController] instance of Player
  Player? get videoPlayerController => _videoPlayerController;

  /// [videoController] instance of Player
  VideoController? get videoController => _videoController;

  bool isMuted = _initialMuted;

  /// 听视频
  late final RxBool onlyPlayAudio = false.obs;

  /// 镜像
  late final RxBool flipX = false.obs;

  late final RxBool flipY = false.obs;

  final RxBool isBuffering = true.obs;

  /// 全屏方向
  // ignore: unnecessary_getters_setters
  bool get isVertical => _isVertical;

  set isVertical(bool value) {
    _isVertical = value;
  }

  /// 弹幕开关
  late final RxBool enableShowDanmaku = Pref.enableShowDanmaku.obs;
  late final RxBool enableShowLiveDanmaku = Pref.enableShowLiveDanmaku.obs;
  RxBool get enableShowDanmakuAdaptive =>
      isLive ? enableShowLiveDanmaku : enableShowDanmaku;

  late final bool autoPiP = Pref.autoPiP;
  bool get isPipMode =>
      (Platform.isAndroid && AndroidHelper.isPipMode) ||
      (PlatformUtils.isDesktop && isDesktopPip);
  late bool isDesktopPip = false;
  late Rect _lastWindowBounds;

  late final showWindowTitleBar = Pref.showWindowTitleBar;
  late final RxBool isAlwaysOnTop = false.obs;
  Future<void> setAlwaysOnTop(bool value) {
    isAlwaysOnTop.value = value;
    return windowManager.setAlwaysOnTop(value);
  }

  /// 进入 PiP 时记录的视频宽高比（PiP 期间恒按此比例约束窗口）。
  double _pipAspectRatio = 16 / 9;

  /// PiP 窗口短边基准（入场尺寸与最小尺寸共用）。
  static const double _kPipShortSide = 280.0;

  /// 按视频比例计算 PiP 尺寸（与入场尺寸同一短边基准）。
  static Size _pipSizeFor(double ratio) => ratio >= 1
      ? Size(_kPipShortSide * ratio, _kPipShortSide)
      : Size(_kPipShortSide, _kPipShortSide / ratio);

  // 说明：PiP 期间窗口比例恒定跟随视频比例（原生 WM_SIZING 实时约束、
  // 主导维度按拖动方向选择），不再提供"自由缩放"。
  // 设置键 `pipLockAspectRatio` 保留但不再生效，PiP 中无法解除比例约束。

  // ---- PiP：控制栏守卫（按下 / 菜单展开期间不自动隐藏）----
  //
  // 作用域限定 PiP：两个标记只会在 PiP 下被置位，因此主窗口行为不变。
  bool _pipPointerDown = false;
  bool _pipMenuShowing = false;

  /// PiP 下指针按下或弹出菜单展开：期间不自动隐藏控制栏。
  bool get controlsPinned => _pipPointerDown || _pipMenuShowing;

  /// 取消空闲隐藏并保持控制栏可见（PiP 顶栏拖动/按下/菜单展开时用）。
  void cancelAutoHide() {
    _timer?.cancel();
    _timer = null;
    showControls.value = true;
  }

  /// PiP：指针按下状态（由播放器指针回调维护）。
  void setPipPointerDown(bool val) {
    if (!isDesktopPip) return;
    _pipPointerDown = val;
    if (val) {
      cancelAutoHide();
    } else {
      hideTaskControls();
    }
  }

  /// PiP：弹出菜单展开状态（由各 PopupMenuButton 的 onOpened/onCanceled/
  /// onSelected 维护）。
  void setPipMenuShowing(bool val) {
    if (!isDesktopPip) return;
    if (_pipMenuShowing == val) return;
    _pipMenuShowing = val;
    if (val) {
      cancelAutoHide();
    } else if (showControls.value) {
      hideTaskControls();
    }
  }

  // ---- PiP：窗口边界保护（多显示器可见工作区）----

  /// PiP：视频流尺寸就绪/变化时刷新比例。
  ///
  /// 进入 PiP 时若流尺寸仍为 0，会退回兜底比例（16/9）；这里在真实尺寸到达后
  /// 修正窗口比例约束与**最小尺寸**（两者必须同比例，否则低端会被最小尺寸夹成
  /// 非等比）。只更新约束，不主动改变当前窗口尺寸（避免跳窗）。
  void _updatePipAspectRatio(int width, int height) {
    if (width <= 0 || height <= 0) return;
    final ratio = width / height;
    if ((ratio - _pipAspectRatio).abs() < 0.001) return;
    _pipAspectRatio = ratio;
    if (!isDesktopPip) return;
    windowManager
      ..setAspectRatio(ratio)
      ..setMinimumSize(_pipSizeFor(ratio));
  }

  bool _pipClamping = false;

  @override
  void onWindowMoved() {
    if (PlatformUtils.isDesktop && isDesktopPip) _afterPipWindowChange();
  }

  @override
  void onWindowResized() {
    if (PlatformUtils.isDesktop && isDesktopPip) _afterPipWindowChange();
  }

  /// 一次移动/缩放**结束后**（WM_EXITSIZEMOVE）：夹回可见工作区，并恢复空闲计时。
  Future<void> _afterPipWindowChange() async {
    if (_pipClamping) return;
    _pipClamping = true;
    try {
      await _clampPipToVisibleArea();
      // 拖动/缩放期间计时被 cancelAutoHide 取消，这里恢复（仍可见时才续期）
      if (showControls.value && !controlsPinned) {
        hideTaskControls();
      }
    } finally {
      _pipClamping = false;
    }
  }

  /// 把 PiP 窗口夹回「与之重叠面积最大的显示器」的可见工作区。
  ///
  /// 单位换算：`window_manager` 的 bounds 为**逻辑**像素，`screen_retriever`
  /// 的显示器坐标为**物理**像素，用当前视图的 devicePixelRatio 换算（与原生
  /// 插件 `pixel_ratio_` 同源，均来自 WM_DPICHANGED）。
  /// 跨不同 DPI 显示器时以窗口当前所在显示器的比例为近似。
  Future<void> _clampPipToVisibleArea() async {
    if (!PlatformUtils.isDesktop || !isDesktopPip) return;
    final displays = await screenRetriever.getAllDisplays();
    if (displays.isEmpty) return;
    final bounds = await windowManager.getBounds();
    final dpr = ui.PlatformDispatcher.instance.views.isEmpty
        ? 1.0
        : ui.PlatformDispatcher.instance.views.first.devicePixelRatio;
    final win = Rect.fromLTWH(
      bounds.left * dpr,
      bounds.top * dpr,
      bounds.width * dpr,
      bounds.height * dpr,
    );

    Display? target;
    double best = -1;
    for (final d in displays) {
      final p = d.visiblePosition ?? Offset.zero;
      final s = d.visibleSize ?? d.size;
      final r = Rect.fromLTWH(p.dx, p.dy, s.width, s.height);
      final i = r.intersect(win);
      final overlap = i.isEmpty ? 0.0 : i.width * i.height;
      if (overlap > best) {
        best = overlap;
        target = d;
      }
    }
    if (target == null) return;

    final p = target.visiblePosition ?? Offset.zero;
    final s = target.visibleSize ?? target.size;
    final left = win.width <= s.width
        ? win.left.clamp(p.dx, p.dx + s.width - win.width)
        : p.dx;
    final top = win.height <= s.height
        ? win.top.clamp(p.dy, p.dy + s.height - win.height)
        : p.dy;
    if ((left - win.left).abs() < 1 && (top - win.top).abs() < 1) return;
    await windowManager.setBounds(
      Rect.fromLTWH(left / dpr, top / dpr, bounds.width, bounds.height),
    );
  }

  Future<void> exitDesktopPip() {
    isDesktopPip = false;
    return Future.wait([
      if (showWindowTitleBar)
        windowManager.setTitleBarStyle(TitleBarStyle.normal),
      // 与启动时一致（kWindowMinimumSize = 960x640）：此前写死 400x700 会使
      // 退出 PiP 后主窗可被压到设计下限以下，并让 pages/main/view.dart 的
      // 「被最小尺寸夹住则不写回」判定（按 960x640）失效。
      windowManager.setMinimumSize(windowMinimumSize()),
      windowManager.setBounds(_lastWindowBounds),
      setAlwaysOnTop(false),
      windowManager.setAspectRatio(0),
    ]);
  }

  Future<void> enterDesktopPip() async {
    if (isFullScreen.value) return;

    isDesktopPip = true;

    _lastWindowBounds = await windowManager.getBounds();

    if (showWindowTitleBar) {
      windowManager.setTitleBarStyle(TitleBarStyle.hidden);
    }

    final state = videoPlayerController!.state;
    int width = state.width;
    int height = state.height;
    if (width == 0) {
      width = this.width ?? 16;
    }
    if (height == 0) {
      height = this.height ?? 9;
    }
    _pipAspectRatio = width / height;
    final size = _pipSizeFor(_pipAspectRatio);

    // 最小尺寸＝入场尺寸：不再使用固定 160 短边下限，
    // 进入 PiP 后只可放大、不可缩小（退出 PiP 仍恢复主窗最小尺寸）。
    await windowManager.setMinimumSize(size);
    setAlwaysOnTop(true);
    windowManager
      ..setSize(size)
      // PiP 期间窗口比例恒定跟随视频比例（原生 WM_SIZING 实时约束），
      // 不再提供"自由缩放"。
      ..setAspectRatio(_pipAspectRatio);

    // 入场即校正到可见工作区（主窗口靠边/多显示器场景）
    await _clampPipToVisibleArea();
  }

  void toggleDesktopPip() {
    if (isDesktopPip) {
      exitDesktopPip();
    } else {
      enterDesktopPip();
    }
  }

  late bool _isAutoEnterPip = false;
  bool get isAutoEnterPip => _isAutoEnterPip;

  static bool get _isCurrVideoPage {
    final routing = Get.routing;
    if (routing.route is! GetPageRoute) {
      return false;
    }
    return _isVideoPage(routing.current);
  }

  static bool _isVideoPage(String routeName) {
    return routeName == '/videoV' || routeName == '/liveRoom';
  }

  void enterPip({bool autoEnter = false}) {
    if (videoPlayerController case NativePlayer(:final state)) {
      PageUtils.enterPip(
        autoEnter: autoEnter,
        width: state.width == 0 ? width : state.width,
        height: state.height == 0 ? height : state.height,
        isLive: isLive,
        isPlaying: playerStatus.isPlaying,
      );
    }
  }

  void _disableAutoEnterPip() {
    if (_isAutoEnterPip) {
      PiliAndroidHelper.disableAutoEnterPip();
    }
  }

  // 弹幕相关配置
  late final enableTapDm = PlatformUtils.isMobile && Pref.enableTapDm;
  late RuleFilter filters = Pref.danmakuFilterRule;
  // 关联弹幕控制器
  DanmakuController<DanmakuExtra>? danmakuController;
  bool showDanmaku = true;
  Set<int> dmState = <int>{};
  late final mergeDanmaku = Pref.mergeDanmaku;
  late final String midHash = getCrc32(
    ascii.encode(Accounts.main.mid.toString()),
    0,
  ).toRadixString(16);
  late final RxDouble danmakuOpacity = Pref.danmakuOpacity.obs;

  late List<double> speedList = Pref.speedList;
  late bool enableAutoLongPressSpeed = Pref.enableAutoLongPressSpeed;
  late final showControlDuration = Pref.enableLongShowControl
      ? const Duration(seconds: 30)
      : const Duration(seconds: 3);
  // 字幕
  late double subtitleFontScale = Pref.subtitleFontScale;
  late double subtitleFontScaleFS = Pref.subtitleFontScaleFS;
  late int subtitlePaddingH = Pref.subtitlePaddingH;
  late int subtitlePaddingB = Pref.subtitlePaddingB;
  late double subtitleBgOpacity = Pref.subtitleBgOpacity;
  final bool showVipDanmaku = Pref.showVipDanmaku; // loop unswitching
  late double subtitleStrokeWidth = Pref.subtitleStrokeWidth;
  late int subtitleFontWeight = Pref.subtitleFontWeight;

  // settings
  late final showFSActionItem = Pref.showFSActionItem;
  late final enableShrinkVideoSize = Pref.enableShrinkVideoSize;
  late final darkVideoPage = Pref.darkVideoPage;
  late final enableSlideVolumeBrightness = Pref.enableSlideVolumeBrightness;
  late final enableSlideFS = Pref.enableSlideFS;
  late final enableDragSubtitle = Pref.enableDragSubtitle;
  late final fastForBackwardDuration = Duration(
    seconds: Pref.fastForBackwardDuration,
  );

  late final horizontalSeasonPanel = Pref.horizontalSeasonPanel;
  late final preInitPlayer = Pref.preInitPlayer;
  late final showRelatedVideo = Pref.showRelatedVideo;
  late final showVideoReply = Pref.showVideoReply;
  late final showBangumiReply = Pref.showBangumiReply;
  late final reverseFromFirst = Pref.reverseFromFirst;
  late final horizontalPreview = Pref.horizontalPreview;
  late final showDmChart = Pref.showDmChart;
  late final showViewPoints = Pref.showViewPoints;
  late final showFsScreenshotBtn = Pref.showFsScreenshotBtn;
  late final showFsLockBtn = Pref.showFsLockBtn;
  late final keyboardControl = Pref.keyboardControl;
  late final uiScale = Pref.uiScale;

  late final bool autoEnterFullScreen = Pref.autoEnterFullScreen;
  late final bool autoExitFullscreen = Pref.autoExitFullscreen;
  late final bool autoPlayEnable = Pref.autoPlayEnable;
  late final bool enableVerticalExpand = Pref.enableVerticalExpand;
  late final bool pipNoDanmaku = Pref.pipNoDanmaku;

  late final bool tempPlayerConf = Pref.tempPlayerConf;

  late int? cacheVideoQa = PlatformUtils.isMobile ? null : Pref.defaultVideoQa;
  late int cacheAudioQa = Pref.defaultAudioQa;
  bool enableHeart = true;
  late final String? hwdec = Pref.enableHA ? Pref.hardwareDecoding : null;

  late final progressType = Pref.btmProgressBehavior;
  late final enableQuickDouble = Pref.enableQuickDouble;
  late final fullScreenGestureReverse = Pref.fullScreenGestureReverse;

  late final isRelative = Pref.useRelativeSlide;
  late final offset = isRelative
      ? Pref.sliderDuration / 100
      : Pref.sliderDuration * 1000;

  num get sliderScale => isRelative ? durationInMilliseconds * offset : offset;

  // 播放顺序相关
  late PlayRepeat playRepeat = Pref.playRepeat;

  TextStyle get subTitleStyle => TextStyle(
    height: 1.5,
    fontSize:
        16 * (isFullScreen.value ? subtitleFontScaleFS : subtitleFontScale),
    letterSpacing: 0.1,
    wordSpacing: 0.1,
    color: Colors.white,
    fontWeight: FontWeight.values[subtitleFontWeight],
    backgroundColor: subtitleBgOpacity == 0
        ? null
        : Colors.black.withValues(alpha: subtitleBgOpacity),
  );

  late final Rx<SubtitleViewConfiguration> subtitleConfig = getSubConfig.obs;

  SubtitleViewConfiguration get getSubConfig {
    final subTitleStyle = this.subTitleStyle;
    return SubtitleViewConfiguration(
      style: subTitleStyle,
      strokeStyle: subtitleBgOpacity == 0
          ? subTitleStyle.copyWith(
              color: null,
              background: null,
              backgroundColor: null,
              foreground: Paint()
                ..color = Colors.black
                ..style = PaintingStyle.stroke
                ..strokeWidth = subtitleStrokeWidth,
            )
          : null,
      padding: EdgeInsets.only(
        left: subtitlePaddingH.toDouble(),
        right: subtitlePaddingH.toDouble(),
        bottom: subtitlePaddingB.toDouble(),
      ),
      textScaleFactor: 1,
    );
  }

  void updateSubtitleStyle() {
    subtitleConfig.value = getSubConfig;
  }

  void onUpdatePadding(EdgeInsets padding) {
    subtitlePaddingB = padding.bottom.round().clamp(0, 200);
    putSubtitleSettings();
  }

  static PlPlayerController? get instance => _instance;

  static bool instanceExists() {
    return _instance != null;
  }

  static void setPlayCallBack(PlayCallback? playCallBack) {
    _playCallBack = playCallBack;
  }

  static PlayCallback? _playCallBack;

  static Future<void>? playIfExists() {
    return _playCallBack?.call();
  }

  // try to get PlayerStatus
  static PlayerStatus? getPlayerStatusIfExists() {
    return _instance?.playerStatus;
  }

  static Future<void>? pauseIfExists({
    bool notify = true,
    bool isInterrupt = false,
  }) {
    if (_instance?.playerStatus.isPlaying ?? false) {
      return _instance?.pause(notify: notify, isInterrupt: isInterrupt);
    }
    return null;
  }

  static Future<void>? seekToIfExists(
    Duration position, {
    bool isSeek = true,
  }) {
    return _instance?.seekTo(position, isSeek: isSeek);
  }

  static double? getVolumeIfExists() {
    return _instance?.volume.value;
  }

  static Future<void>? setVolumeIfExists(
    double volumeNew, {
    bool showIndicator = true,
  }) {
    return _instance?.setVolume(volumeNew, showIndicator: showIndicator);
  }

  Box video = GStorage.video;

  bool visible = true;

  DeviceOrientation? _orientation;
  late final checkIsAutoRotate = Platform.isAndroid && mode != .gravity;
  StreamSubscription<OrientationParams>? _orientationListener;

  void _stopOrientationListener() {
    _orientationListener?.cancel();
    _orientationListener = null;
  }

  void _onOrientationChanged(OrientationParams param) {
    _orientation = param.orientation;
    if (Platform.isIOS && !visible) return;
    final orientation = param.orientation;
    final isFullScreen = this.isFullScreen.value;
    if (checkIsAutoRotate &&
        param.isAutoRotate != true &&
        (!isFullScreen ||
            _isVertical ||
            orientation == .portraitUp ||
            orientation == .portraitDown)) {
      return;
    }
    switch (orientation) {
      case .portraitUp:
        if (!_isVertical && controlsLock.value) return;
        if (!horizontalScreen && !_isVertical && isFullScreen) {
          if (!isManualFS) {
            triggerFullScreen(status: false, orientation: orientation);
          }
        } else {
          portraitUpMode();
        }
      case .portraitDown:
        if (!horizontalScreen) return;
        if (!_isVertical && controlsLock.value) return;
        portraitDownMode();
      case .landscapeLeft:
        if (!horizontalScreen && !isFullScreen) {
          triggerFullScreen(orientation: orientation, isManualFS: false);
        } else {
          landscapeLeftMode();
        }
      case .landscapeRight:
        if (!horizontalScreen && !isFullScreen) {
          triggerFullScreen(orientation: orientation, isManualFS: false);
        } else {
          landscapeRightMode();
        }
    }
  }

  // 添加一个私有构造函数
  PlPlayerController._() {
    if (PlatformUtils.isMobile) {
      _orientationListener = NativeDeviceOrientationPlatform.instance
          .onOrientationChanged(
            checkIsAutoRotate: checkIsAutoRotate,
            angleDegrees: Platform.isAndroid ? Pref.angleDegrees : null,
          )
          .listen(_onOrientationChanged);
    }

    if (!Accounts.heartbeat.isLogin || Pref.historyPause) {
      enableHeart = false;
    }

    if (Platform.isAndroid && autoPiP) {
      if (DeviceUtils.sdkInt < 31) {
        AndroidHelper$ToDart.onUserLeaveHint = Runnable.implement(
          $Runnable(run: _onUserLeaveHint),
        );
      } else {
        _isAutoEnterPip = true;
      }
    }

    // PiP 窗口边界保护需要窗口移动/缩放结束事件（WM_EXITSIZEMOVE）。
    if (PlatformUtils.isDesktop) {
      windowManager.addListener(this);
    }
  }

  void _onUserLeaveHint() {
    if (playerStatus.isPlaying && _isCurrVideoPage) {
      enterPip();
    }
  }

  // 获取实例 传参
  static PlPlayerController getInstance({bool isLive = false}) {
    // 如果实例尚未创建，则创建一个新实例
    return (_instance ??= PlPlayerController._())
      ..isLive = isLive
      .._playerCount += 1;
  }

  bool _processing = false;
  bool get processing => _processing;

  // offline
  bool get isFileSource => dataSource is FileSource;

  // 初始化资源
  Future<void> setDataSource(
    DataSource dataSource, {
    bool isLive = false,
    bool autoplay = true,
    // 初始化播放位置
    Duration? seekTo,
    // 初始化播放速度
    double speed = 1.0,
    int? width,
    int? height,
    Duration? duration,
    // 方向
    bool? isVertical,
    // 记录历史记录
    int? aid,
    String? bvid,
    int? cid,
    int? epid,
    int? seasonId,
    int? pgcType,
    VideoType? videoType,
    VoidCallback? onInit,
    Volume? volume,
    bool autoFullScreenFlag = false,
  }) async {
    try {
      _processing = true;
      this.isLive = isLive;
      _videoType = videoType ?? VideoType.ugc;
      this.width = width;
      this.height = height;
      this.dataSource = dataSource;
      _autoPlay = autoplay;
      // 初始化数据加载状态
      dataStatus.value = DataStatus.loading;
      // 初始化全屏方向
      _isVertical = isVertical ?? false;
      _aid = aid;
      _bvid = bvid;
      this.cid = cid;
      _epid = epid;
      _seasonId = seasonId;
      _pgcType = pgcType;

      if (showSeekPreview) {
        _clearPreview();
      }
      cancelLongPressTimer();
      if (_videoPlayerController != null &&
          _videoPlayerController!.state.playing) {
        await pause(notify: false);
      }

      if (_playerCount == 0) {
        return;
      }
      // 配置Player 音轨、字幕等等
      await _createVideoController(dataSource, seekTo, volume);

      if (_playerCount == 0) {
        _removeListeners();
        _videoPlayerController?.dispose();
        _videoPlayerController = null;
        _enginePlaybackSpeed = null;
        _videoController = null;
        return;
      }

      updateDuration(duration ?? _videoPlayerController!.state.duration);
      position.value = buffered.value = seekTo?.inSeconds ?? 0;

      dataStatus.value = .loaded;

      if (autoFullScreenFlag && autoEnterFullScreen) {
        triggerFullScreen(status: true);
      }

      await _initializePlayer();
      onInit?.call();
    } catch (err, stackTrace) {
      dataStatus.value = DataStatus.error;
      if (kDebugMode) {
        debugPrint(stackTrace.toString());
        debugPrint('plPlayer err:  $err');
      }
    } finally {
      _processing = false;
    }
  }

  String? shadersDirPath;
  Future<String> get copyShadersToExternalDirectory async {
    if (shadersDirPath != null) {
      return shadersDirPath!;
    }

    return shadersDirPath = await AssetUtils.getOrCopy(
      'assets/shaders',
      Assets.mpvAnime4KShaders.followedBy(Assets.mpvAnime4KShadersLite),
      path.join(appSupportDirPath, 'anime_shaders'),
    );
  }

  late final isAnim = _pgcType == 1 || _pgcType == 4;
  late final Rx<SuperResolutionType> superResolutionType =
      (isAnim ? Pref.superResolutionType : SuperResolutionType.disable).obs;
  Future<void> setShader([SuperResolutionType? type, NativePlayer? pp]) async {
    if (type == null) {
      type = superResolutionType.value;
    } else {
      superResolutionType.value = type;
      if (isAnim && !tempPlayerConf) {
        setting.put(SettingBoxKey.superResolutionType, type.index);
      }
    }
    pp ??= _videoPlayerController!;
    switch (type) {
      case SuperResolutionType.disable:
        return pp.command(const ['change-list', 'glsl-shaders', 'clr', '']);
      case SuperResolutionType.efficiency:
        return pp.command([
          'change-list',
          'glsl-shaders',
          'set',
          PathUtils.buildShadersAbsolutePath(
            await copyShadersToExternalDirectory,
            Assets.mpvAnime4KShadersLite,
          ),
        ]);
      case SuperResolutionType.quality:
        return pp.command([
          'change-list',
          'glsl-shaders',
          'set',
          PathUtils.buildShadersAbsolutePath(
            await copyShadersToExternalDirectory,
            Assets.mpvAnime4KShaders,
          ),
        ]);
    }
  }

  Future<Player> _initPlayer() async {
    assert(_videoPlayerController == null);
    final opt = {
      'video-sync': Pref.videoSync,
      if (Platform.isAndroid) 'ao': Pref.audioOutput,
      'volume':
          (PlatformUtils.isMobile ? Pref.playerVolume : volume.value * 100)
              .toString(),
    };
    final autosync = Pref.autosync;
    if (autosync != '0') {
      opt['autosync'] = autosync;
    }

    final player = await Player.create(
      configuration: PlayerConfiguration(
        logLevel: kDebugMode ? .warn : .error,
        options: opt,
      ),
    );

    assert(_videoController == null);

    _videoController = await VideoController.create(
      player,
      configuration: VideoControllerConfiguration(
        enableHardwareAcceleration: hwdec != null,
        androidAttachSurfaceAfterVideoParameters: false,
        hwdec: hwdec,
      ),
    );

    player.setMediaHeader(userAgent: BrowserUa.pc, referer: HttpString.baseUrl);

    _startListeners(player);

    return player;
  }

  late final buffer = Pref.initBuffer(_playbackSpeed.value);
  late final liveBuffer = Pref.initLiveBuffer();

  // 配置播放器
  Future<void> _createVideoController(
    DataSource dataSource,
    Duration? seekTo,
    Volume? volume,
  ) async {
    isBuffering.value = false;
    _heartDuration = 0;
    danmakuController?.clear();

    var player = _videoPlayerController;

    if (player == null) {
      player = await _initPlayer();
      if (_playerCount == 0) {
        _removeListeners();
        player.dispose();
        player = null;
        _videoController = null;
        return;
      }
      _videoPlayerController = player;
      _enginePlaybackSpeed = null;
      if (isAnim && superResolutionType.value != .disable) {
        await setShader();
      }
    }

    final Map<String, String> extras = {
      if (dataSource is FileSource)
        'cache': 'no'
      else if (isLive)
        ...liveBuffer
      else
        ...buffer,
    };

    String video = dataSource.videoSource;
    if (dataSource.audioSource case final audio? when (audio.isNotEmpty)) {
      if (onlyPlayAudio.value) {
        video = audio;
      } else {
        // dely_open need provide length
        video =
            ('edl://'
            '!no_chapters;'
            // '!delay_open,media_type=video;'
            '%${isFileSource ? utf8.encode(video).length : video.length}%$video;'
            '!new_stream;!no_chapters;'
            // '!delay_open,media_type=audio;'
            '%${isFileSource ? utf8.encode(audio).length : audio.length}%$audio');
      }
      audioFilterExtras(volume, map: extras);
    }

    assert(!isLive || seekTo == null);
    await player.open(
      Media(
        video,
        start: seekTo,
        extras: extras.isEmpty ? null : extras,
      ),
      play: false,
    );
  }

  Future<void>? refreshPlayer() {
    if (dataSource is FileSource) {
      return null;
    }
    if (_videoPlayerController case final ctr? when (ctr.current.isNotEmpty)) {
      var media = ctr.current.last;
      if (!isLive) media = media.copyWith(start: ctr.state.position);
      return ctr.open(media, play: true);
    }
    return null;
  }

  // 开始播放
  Future<void> _initializePlayer() async {
    if (_instance == null) return;
    // 设置倍速
    if (_videoPlayerController != null) {
      final speed = isLive ? 1.0 : _desiredPlaybackSpeed;
      await setPlaybackSpeed(speed);
    }
    _initVideoFit();

    // 自动播放
    if (_autoPlay) {
      playIfExists();
    }
  }

  List<StreamSubscription>? _subscriptions;
  final Set<ValueChanged<Duration>> _positionListeners = {};
  final Set<ValueChanged<PlayerStatus>> _statusListeners = {};

  Timer? _wakeLockTimer;

  void _startWakeLockTimer() {
    _wakeLockTimer?.cancel();
    _wakeLockTimer = Timer(
      const Duration(milliseconds: 500),
      _stopWakeLock,
    );
  }

  void _stopWakeLockTimer() {
    _wakeLockTimer?.cancel();
    _wakeLockTimer = null;
  }

  void _stopWakeLock() {
    WakelockPlus.disable();
    _updatePlaybackState(debugLabel: 'onVideoPaused');
  }

  void _updatePlaybackState({Duration? position, String? debugLabel}) {
    videoPlayerServiceHandler?.onUpdateState(
      playerStatus,
      isBuffering.value,
      isLive,
      position: position ?? _videoPlayerController!.state.position,
      speed: playbackSpeed,
      debugLabel: debugLabel,
    );
  }

  /// 播放事件监听
  void _startListeners(NativePlayer player) {
    assert(_subscriptions == null);
    final stream = player.stream;
    _subscriptions = [
      /// playing
      stream.playing.listen((bool playing) {
        if (playing) {
          playerStatus = .playing;
          _stopWakeLockTimer();
          _updatePlaybackState();
          WakelockPlus.enable();

          if (_isAutoEnterPip) {
            if (_isCurrVideoPage) {
              enterPip(autoEnter: true);
            } else {
              _disableAutoEnterPip();
            }
          }
        } else {
          playerStatus = .paused;
          _startWakeLockTimer();
          _disableAutoEnterPip();
        }

        for (final element in _statusListeners) {
          element(playing ? .playing : .paused);
        }

        final seconds = videoPlayerController!.state.position.inSeconds;
        if (seconds != 0) {
          makeHeartBeat(seconds, type: .status);
        }
      }),

      ///completed
      stream.completed.listen((bool completed) {
        if (completed) {
          playerStatus = .completed;
          _startWakeLockTimer();

          for (final element in _statusListeners) {
            element(.completed);
          }

          makeHeartBeat(-1, type: .completed);
        }
      }),

      /// position
      stream.position.listen((Duration position) {
        final posInSeconds = position.inSeconds;

        if (posInSeconds != this.position.value) {
          if (posInSeconds == 0 && playerStatus.isPlaying) {
            _updatePlaybackState(position: position);
          }

          this.position.value = posInSeconds;

          makeHeartBeat(posInSeconds);
        }

        for (final element in _positionListeners) {
          element(position);
        }
      }),
      stream.duration.listen(updateDuration),
      stream.buffer.listen((Duration buffer) {
        buffered.value = buffer.inSeconds;
      }),
      stream.buffering.listen((bool buffering) {
        isBuffering.value = buffering;
        if (!playerStatus.isCompleted) {
          _stopWakeLockTimer();
          _updatePlaybackState();
        }
      }),

      /// size（PiP：流尺寸就绪后修正比例，锁定态下同步窗口比例约束）
      stream.size.listen((size) => _updatePipAspectRatio(size.$1, size.$2)),
      if (kDebugMode)
        stream.log.listen(((PlayerLog log) {
          if (log.level == 'error' || log.level == 'fatal') {
            Utils.reportError(
              '${log.level}: ${log.prefix}: ${log.text}\n${player.state.playlist}',
              null,
            );
          } else {
            debugPrint(log.toString());
          }
        })),
      stream.error.listen((String event) {
        if (dataSource is FileSource &&
            event.startsWith("Failed to open file")) {
          return;
        }
        if (isLive) {
          if (event.startsWith('tcp: ffurl_read returned ') ||
              event.startsWith("Failed to open https://") ||
              event.startsWith("Can not open external file https://")) {
            Timer(const Duration(milliseconds: 3000), refreshPlayer);
          }
          return;
        }
        if (event.startsWith("Failed to open https://") ||
            event.startsWith("Can not open external file https://") ||
            //tcp: ffurl_read returned 0xdfb9b0bb
            //tcp: ffurl_read returned 0xffffff99
            event.startsWith('tcp: ffurl_read returned ')) {
          EasyThrottle.throttle(
            'controllerStream.error.listen',
            const Duration(milliseconds: 10000),
            () {
              Timer(const Duration(milliseconds: 3000), () {
                // if (kDebugMode) {
                //   debugPrint("isBuffering.value: ${isBuffering.value}");
                // }
                // if (kDebugMode) {
                //   debugPrint("_buffered.value: ${_buffered.value}");
                // }
                if (isBuffering.value && buffered.value == 0) {
                  SmartDialog.showToast(
                    '视频链接打开失败，重试中',
                    displayTime: const Duration(milliseconds: 500),
                  );
                  refreshPlayer();
                }
              });
            },
          );
        } else if (event.startsWith('Could not open codec')) {
          SmartDialog.showToast('无法加载解码器, $event，可能会切换至软解');
        } else if (!onlyPlayAudio.value) {
          if (event.startsWith("error running") ||
              event.startsWith("Failed to open .") ||
              event.startsWith("Cannot open") ||
              event.startsWith("Can not open")) {
            return;
          }
          if (!kDebugMode) {
            Utils.reportError('$event\n${player.state.playlist}');
          }
          // SmartDialog.showToast('视频加载错误, $event');
        }
      }),
    ];
  }

  /// 移除事件监听
  void _removeListeners() {
    _subscriptions?.forEach((e) => e.cancel());
    _subscriptions?.clear();
    _subscriptions = null;
  }

  void _cancelSubForSeek() {
    if (_subForSeek != null) {
      _subForSeek!.cancel();
      _subForSeek = null;
    }
  }

  Future<void> seek(Duration position, {bool isSeek = false}) async {
    if (isSeek) {
      /// 拖动进度条调节时，不等待第一帧，防止抖动
      await _videoPlayerController?.stream.buffer.first;
    }
    danmakuController?.clear();
    try {
      await _videoPlayerController?.seek(position);
    } catch (e) {
      if (kDebugMode) debugPrint('seek failed: $e');
    }
  }

  /// 跳转至指定位置
  Future<void> seekTo(Duration position, {bool isSeek = true}) async {
    if (_playerCount == 0) {
      return;
    }
    if (position < Duration.zero) {
      position = Duration.zero;
    }
    _heartDuration = position.inSeconds;

    if (duration.value != 0) {
      seek(position, isSeek: isSeek);
    } else {
      // if (kDebugMode) debugPrint('seek duration else');
      _subForSeek?.cancel();
      _subForSeek = duration.listen((_) {
        seek(position, isSeek: isSeek);
        _cancelSubForSeek();
      });
    }
  }

  /// 长按倍速前的「正常速度」。
  ///
  /// 只在进入长按（[setLongPressStatus]）与长按期间手动改速（[setPlaybackSpeed]）
  /// 时写入，长按收尾读它恢复并置空。进入长按时取最新正常目标速度
  /// [_desiredPlaybackSpeed] 作为基线，避免读取尚未提交的 [_playbackSpeed]。
  /// 与 [lastPlaybackSpeed]（供提示与兜底）分开存放；收尾是**幂等**的：
  /// 重复收尾也只会回到正常速度。
  double? _speedBeforeLongPress;

  // ---- 窗口输入稳定期 ----
  //
  // 实测（speed-diagnostic2 取证）：Windows 最大化/还原后约 39ms / 57ms，引擎会向
  // 播放器投递 kind=mouse、buttons=1、synthesized=false 的 PointerDown，而该次 down
  // 的 up 会被窗口状态切换吞掉（日志中该 pointer 永无 PU/PC）。这种 down 一旦 arm
  // 长按，500ms 后 deadline 会照常触发（Flutter 侧 `didExceedDeadline` 无状态守卫），
  // 于是把播放速度改成长按倍速（3×）——即「没有真实长按却 3×」的真实根因。
  //
  // 因此把「窗口状态/尺寸变化的时刻」作为**单一来源**，在其后的短暂输入不稳定窗口内，
  // 新进入播放器的 PointerDown 不再作为长按手势（点击/双击/缩放等其它手势不受影响，
  // 正常鼠标长按也不受影响，只是需要晚于窗口变化 100ms 再按下）。

  /// 单调时钟：窗口状态变化的计时基准。
  static final Stopwatch _windowClock = Stopwatch()..start();

  /// 窗口状态变化后的输入稳定期。
  static const Duration windowInputSettleDuration = Duration(milliseconds: 100);

  /// 最近一次窗口状态/尺寸变化的单调时刻。
  Duration? _lastWindowChangeAt;

  /// 记录一次窗口状态/尺寸变化。
  ///
  /// 调用点：`onWindowMaximize` / `onWindowUnmaximize` / `onWindowResized`
  /// 以及播放器视口尺寸变化（`didChangeDependencies`）。
  void markWindowChanged() {
    _lastWindowChangeAt = _windowClock.elapsed;
  }

  /// 当前 PointerDown 是否落在窗口输入稳定期内（为 true 时不得 arm 长按）。
  bool isWithinWindowInputSettle() {
    final last = _lastWindowChangeAt;
    if (last == null) {
      return false;
    }
    return _windowClock.elapsed - last < windowInputSettleDuration;
  }

  // ---- 长按倍速的手势生命周期 ----
  //
  // 拒绝「失效长按」的正确做法是**取消 recognizer 自己的 deadline 定时器**，
  // 而不是在业务层拦结果：`LongPressGestureRecognizer` 的 deadline 只在
  // up/cancel（`didStopTrackingLastPointer`）、`rejectGesture`、`acceptGesture`
  // 或 `dispose` 时被取消，窗口 resize 不在其中（实测：resize 之后
  // `didExceedDeadline()` 仍会执行并进入长按倍速）。
  // 因此这里登记「当前持有 deadline 的 recognizer」，在窗口尺寸变化等手势边界
  // 上调用 [AbortableLongPressRecognizer.abort] 真正终止这次 pointer tracking。
  // 即使播放器 State 在窗口变化中被重建（旧 recognizer 尚未 dispose），
  // 这里登记的仍是**实际持有定时器的那一个**。

  /// 当前登记的长按识别器（播放器 arm 长按时登记）。
  AbortableLongPressRecognizer? _activeSpeedRecognizer;

  /// 登记当前长按识别器（播放器 arm 长按时调用）。
  void registerSpeedRecognizer(AbortableLongPressRecognizer recognizer) {
    _activeSpeedRecognizer = recognizer;
  }

  /// 注销长按识别器（播放器 dispose 时调用）。
  void unregisterSpeedRecognizer(AbortableLongPressRecognizer recognizer) {
    if (identical(_activeSpeedRecognizer, recognizer)) {
      _activeSpeedRecognizer = null;
    }
  }

  /// 中止当前登记的长按跟踪（幂等；无登记/无 active pointer 时无副作用）。
  void abortSpeedRecognizer() {
    final recognizer = _activeSpeedRecognizer;
    if (recognizer == null) {
      return;
    }
    recognizer.abort();
    if (!recognizer.hasActivePointer) {
      _activeSpeedRecognizer = null;
    }
  }

  /// 播放器 Listener：指针抬起/取消 → 幂等收尾
  /// （识别器自身也会收到 up 并触发 `onLongPressEnd`，这里只是兜底）。
  Future<void> notifySpeedPointerUpOrCancel() async {
    if (longPressStatus.value) {
      await setLongPressStatus(false);
    }
  }

  /// 指针离开播放器区域 → 中止本次长按并幂等收尾
  Future<void> notifySpeedPointerExited() async {
    abortSpeedRecognizer();
    if (longPressStatus.value) {
      await setLongPressStatus(false);
    }
  }

  /// 视口尺寸变化（窗口最大化 / 还原 / 缩放）→ 中止本次长按并幂等收尾。
  ///
  /// 这是拒绝失效长按的主路径：resize 本身就是取消手势的边界，
  /// 不要求 pointer-up 必须补发给 recognizer。
  Future<void> notifySpeedViewSizeChanged() async {
    abortSpeedRecognizer();
    if (longPressStatus.value) {
      await setLongPressStatus(false);
    }
  }

  /// 设置倍速（倍速菜单 / 快捷键 / 初始化恢复等外部入口）
  Future<void> setPlaybackSpeed(double speed) async {
    if (_isDisposed) {
      return;
    }
    // 长按进行中手动改速：这是用户新的正常速度，长按收尾应恢复到它
    if (longPressStatus.value) {
      _speedBeforeLongPress = speed;
    }
    await _applyPlaybackSpeed(speed);
  }

  /// 真正写引擎倍速：外部入口 [setPlaybackSpeed] 与长按倍速都经这里。
  ///
  /// 连续请求只保留最新目标（[_desiredPlaybackSpeed]），由单飞 drain 依次写入。
  /// 因此不能因为当前引擎/已提交速度与目标相同就丢弃请求：旧请求可能仍在排队
  /// 或执行中，跳过会导致旧倍速在之后覆盖新目标。
  Future<void> _applyPlaybackSpeed(double speed) {
    if (_isDisposed) {
      return Future.value();
    }
    _desiredPlaybackSpeed = speed;
    final draining = _speedDrainFuture;
    if (draining != null) {
      return draining;
    }
    if (_videoPlayerController == null) {
      // 没有播放器时只提交逻辑状态；等播放器创建后由 _initializePlayer 重新写入。
      _commitPlaybackSpeedWithoutEngine(speed);
      return Future.value();
    }
    if (_enginePlaybackSpeed == speed) {
      return Future.value();
    }
    final completer = Completer<void>();
    _speedDrainFuture = completer.future;
    unawaited(_drainPlaybackSpeed(completer));
    return completer.future;
  }

  /// 单飞 drain：反复写入直到当前引擎追上最新目标。
  Future<void> _drainPlaybackSpeed(Completer<void> completer) async {
    try {
      while (true) {
        if (_isDisposed) {
          _enginePlaybackSpeed = null;
          break;
        }
        final player = _videoPlayerController;
        if (player == null) {
          _commitPlaybackSpeedWithoutEngine(_desiredPlaybackSpeed);
          break;
        }
        final speed = _desiredPlaybackSpeed;
        if (_enginePlaybackSpeed == speed) {
          break;
        }
        final previousSpeed = _playbackSpeed.value;
        try {
          await player.setRate(speed);
        } catch (_) {
          // 写入失败后引擎是否已按目标生效未知，先标记为未同步。
          _enginePlaybackSpeed = null;
          if (_isDisposed) {
            break;
          }
          if (!identical(_videoPlayerController, player)) {
            if (_videoPlayerController == null) {
              _commitPlaybackSpeedWithoutEngine(_desiredPlaybackSpeed);
              break;
            }
            continue;
          }
          // 失败期间已出现更新的目标请求：本次失败不计入最新目标，继续处理。
          // 若目标仍是本轮失败值，则保留异常传播，避免对同一失败目标无限重试。
          if (_desiredPlaybackSpeed != speed) {
            continue;
          }
          rethrow;
        }
        if (_isDisposed) {
          _enginePlaybackSpeed = null;
          break;
        }
        if (!identical(_videoPlayerController, player)) {
          _enginePlaybackSpeed = null;
          if (_videoPlayerController == null) {
            _commitPlaybackSpeedWithoutEngine(_desiredPlaybackSpeed);
            break;
          }
          // 播放器已被替换：不要把旧播放器的结果提交到新播放器，直接继续下一轮。
          continue;
        }
        _enginePlaybackSpeed = speed;
        _playbackSpeed.value = speed;
        lastPlaybackSpeed = previousSpeed;
        _updatePlaybackState();
        _updateDanmakuSpeed(previousSpeed, speed);
      }
      if (!completer.isCompleted) {
        completer.complete();
      }
    } catch (err, stackTrace) {
      _enginePlaybackSpeed = null;
      if (!completer.isCompleted) {
        if (_isDisposed) {
          // 销毁期间的在途写入失败不应再向调用方抛异步异常。
          completer.complete();
        } else {
          completer.completeError(err, stackTrace);
        }
      }
    } finally {
      _speedDrainFuture = null;
    }
  }

  /// 播放器不存在时只提交逻辑倍速；引擎写入留待播放器创建后的初始化恢复。
  void _commitPlaybackSpeedWithoutEngine(double speed) {
    if (_isDisposed) {
      return;
    }
    final previousSpeed = _playbackSpeed.value;
    _enginePlaybackSpeed = null;
    if (previousSpeed == speed) {
      return;
    }
    _playbackSpeed.value = speed;
    lastPlaybackSpeed = previousSpeed;
    _updateDanmakuSpeed(previousSpeed, speed);
  }

  /// 用本次 drain 的局部旧速度快照换算弹幕时长，避免读取被并发改写的字段。
  void _updateDanmakuSpeed(double previousSpeed, double speed) {
    if (danmakuController == null) {
      return;
    }
    try {
      final currentOption = danmakuController!.option;
      final defaultDuration = currentOption.duration * previousSpeed;
      final defaultStaticDuration =
          currentOption.staticDuration * previousSpeed;
      final updatedOption = currentOption.copyWith(
        duration: defaultDuration / speed,
        staticDuration: defaultStaticDuration / speed,
      );
      danmakuController!.updateOption(updatedOption);
    } catch (_) {}
  }

  // 还原默认速度
  double playSpeedDefault = Pref.playSpeedDefault;
  Future<void> setDefaultSpeed() async {
    await setPlaybackSpeed(playSpeedDefault);
  }

  @visibleForTesting
  void debugSetVideoPlayerController(Player? player) {
    _videoPlayerController = player;
    _enginePlaybackSpeed = null;
  }

  @visibleForTesting
  Future<void> debugInitializePlayer() => _initializePlayer();

  @visibleForTesting
  double get debugDesiredPlaybackSpeed => _desiredPlaybackSpeed;

  @visibleForTesting
  double? get debugEnginePlaybackSpeed => _enginePlaybackSpeed;

  @visibleForTesting
  bool get debugSpeedDrainActive => _speedDrainFuture != null;

  @visibleForTesting
  double? get debugSpeedBeforeLongPress => _speedBeforeLongPress;

  /// 播放视频
  Future<void> play({bool repeat = false, bool hideControls = true}) async {
    if (_playerCount == 0) return;
    // 播放时自动隐藏控制条（PiP 下不立即隐藏：交由空闲计时与交互守卫处理）
    if (!isDesktopPip) controls = !hideControls;
    // repeat为true，将从头播放
    if (repeat) {
      await seekTo(Duration.zero, isSeek: false);
    }

    await _videoPlayerController?.play();

    audioSessionHandler?.setActive(true);

    playerStatus = .playing;
  }

  /// 暂停播放
  Future<void> pause({bool notify = true, bool isInterrupt = false}) async {
    await _videoPlayerController?.pause();
    playerStatus = .paused;

    // 主动暂停时让出音频焦点
    if (!isInterrupt) {
      audioSessionHandler?.setActive(false);
    }
  }

  bool tripling = false;

  /// 隐藏控制条
  void hideTaskControls() {
    _timer?.cancel();
    _timer = Timer(showControlDuration, () {
      if (!isSeeking.value &&
          !tripling &&
          hoverDx == null &&
          !_volumePanelShowing &&
          !controlsPinned) {
        controls = false;
      }
      _timer = null;
    });
  }

  void onSeekStart(int seekFrom) {
    seekPosition.value = seekFrom;
    isSeeking.value = true;
  }

  void onSeekEnd() {
    hidePreviewIfNeeded();
    hasToasted = false;
    isSeeking.value = false;
    hideTaskControls();
  }

  final RxBool volumeIndicator = false.obs;
  Timer? volumeTimer;
  bool volumeInterceptEventStream = false;

  final double maxVolume = PlatformUtils.isDesktop ? Pref.maxVolume : 1.0;

  /// 统一静音入口：M 键、音量图标共用。
  /// [showIndicator] 为 false 时不显示音量 OSD（M 键使用）。
  Future<void> toggleMute({bool showIndicator = true}) async {
    if (isMuted || volume.value <= 0) {
      isMuted = false;
      await setVolume(
        _lastVolume > 0 ? _lastVolume : 1.0,
        showIndicator: showIndicator,
      );
    } else {
      _lastVolume = volume.value;
      isMuted = true;
      await setVolume(0, showIndicator: showIndicator);
    }
  }

  Future<void> setVolume(double volume, {bool showIndicator = true}) async {
    if (volume > 0) {
      _lastVolume = volume;
    }
    isMuted = volume <= 0;
    if (this.volume.value != volume) {
      this.volume.value = volume;
      try {
        if (PlatformUtils.isDesktop) {
          await _videoPlayerController!.setVolume(volume * 100);
        } else {
          FlutterVolumeController.updateShowSystemUI(false);
          await FlutterVolumeController.setVolume(volume);
        }
      } catch (err) {
        if (kDebugMode) debugPrint(err.toString());
      }
    }
    if (showIndicator) {
      volumeIndicator.value = true;
    }
    volumeInterceptEventStream = true;
    volumeTimer?.cancel();
    volumeTimer = Timer(const Duration(milliseconds: 200), () {
      volumeIndicator.value = false;
      volumeInterceptEventStream = false;
      if (PlatformUtils.isDesktop) {
        // 静音时保留上次非零音量，绝不把 0 写进 desktopVolume。
        if (volume > 0) {
          setting.put(SettingBoxKey.desktopVolume, volume.toPrecision(3));
        }
        setting.put(SettingBoxKey.isMuted, volume <= 0);
      }
    });
  }

  /// Toggle Change the videofit accordingly
  void toggleVideoFit(VideoFitType value) {
    _prefFit = videoFit.value = value;
    video.put(VideoBoxKey.cacheVideoFit, value.index);
  }

  /// 读取fit
  var _prefFit = VideoFitType.values[Pref.cacheVideoFit];
  void _initVideoFit() {
    if (_prefFit == .fill && _isVertical) {
      videoFit.value = .contain;
    } else {
      videoFit.value = _prefFit;
    }
  }

  /// 设置后台播放
  void setBackgroundPlay(bool val) {
    videoPlayerServiceHandler?.enableBackgroundPlay = val;
    if (!tempPlayerConf) {
      setting.put(SettingBoxKey.enableBackgroundPlay, val);
    }
  }

  set controls(bool visible) {
    // 音量调节状态下禁止隐藏控制栏
    if (!visible && _volumePanelShowing) return;
    showControls.value = visible;
    _timer?.cancel();
    if (visible) {
      hideTaskControls();
    }
  }

  /// 音量浮层展开期间为 true：底部控制栏常驻，不参与自动隐藏
  bool _volumePanelShowing = false;

  /// 点击播放器空白区域时收起音量滑块（由音量控件注册）
  VoidCallback? volumePanelCloser;

  set volumePanelShowing(bool val) {
    if (_volumePanelShowing == val) return;
    _volumePanelShowing = val;
    if (val) {
      _timer?.cancel();
      _timer = null;
      showControls.value = true;
    } else if (showControls.value) {
      hideTaskControls();
    }
  }

  Timer? longPressTimer;
  void cancelLongPressTimer() {
    longPressTimer?.cancel();
    longPressTimer = null;
  }

  /// 设置长按倍速状态 live模式下禁用
  Future<void> setLongPressStatus(bool val) async {
    if (_isDisposed || isLive) {
      return;
    }
    // 只拦「进入长按」；收尾（val == false）永远执行：松手事件一旦在窗口状态
    // 变化（最大化/还原）、指针离开播放器等情况下丢失，速度就会永久停在长按
    // 倍速上，必须保证任何一次收尾调用都能把速度恢复正常。
    if (val && controlsLock.value) {
      return;
    }
    if (longPressStatus.value == val) {
      return;
    }
    if (val) {
      if (playerStatus.isPlaying) {
        longPressStatus.value = val;
        // 记录最新正常目标速度（只在进入时记录一次）；长按倍速由它推算，
        // 这样即使「进入」被重复执行也不会累乘（1.5×→3×→6×）。
        final normalSpeed = _desiredPlaybackSpeed;
        _speedBeforeLongPress = normalSpeed;
        HapticFeedback.lightImpact();
        await _applyPlaybackSpeed(
          enableAutoLongPressSpeed ? normalSpeed * 2 : longPressSpeed,
        );
      }
    } else {
      longPressStatus.value = val;
      final speed = _speedBeforeLongPress;
      _speedBeforeLongPress = null;
      // 幂等收尾：永远恢复到「长按前的正常速度」
      await _applyPlaybackSpeed(speed ?? lastPlaybackSpeed);
    }
  }

  bool get isCompleted =>
      videoPlayerController!.state.completed ||
      durationInMilliseconds - positionInMilliseconds <= 50;

  // 双击播放、暂停
  Future<void> onDoubleTapCenter() async {
    if (!isLive && isCompleted) {
      await videoPlayerController!.seek(Duration.zero);
      videoPlayerController!.play();
    } else {
      videoPlayerController!.playOrPause();
    }
  }

  final RxBool mountSeekBackwardButton = false.obs;
  final RxBool mountSeekForwardButton = false.obs;

  void onDoubleTapSeekBackward() {
    mountSeekBackwardButton.value = true;
  }

  void onDoubleTapSeekForward() {
    mountSeekForwardButton.value = true;
  }

  void onForward(Duration duration) {
    onForwardBackward(videoPlayerController!.state.position + duration);
  }

  void onBackward(Duration duration) {
    onForwardBackward(videoPlayerController!.state.position - duration);
  }

  void onForwardBackward(Duration duration) {
    seekTo(
      duration.clamp(Duration.zero, videoPlayerController!.state.duration),
      isSeek: false,
    ).whenComplete(play);
  }

  void doubleTapFuc(DoubleTapType type) {
    if (!enableQuickDouble) {
      onDoubleTapCenter();
      return;
    }
    switch (type) {
      case DoubleTapType.left:
        // 双击左边区域 👈
        onDoubleTapSeekBackward();
        break;
      case DoubleTapType.center:
        onDoubleTapCenter();
        break;
      case DoubleTapType.right:
        // 双击右边区域 👈
        onDoubleTapSeekForward();
        break;
    }
  }

  /// 关闭控制栏
  void onLockControl(bool val) {
    feedBack();
    controlsLock.value = val;
    if (!val && showControls.value) {
      showControls.refresh();
    }
    controls = !val;
  }

  void _setFullScreen(bool val) {
    isFullScreen.value = val;
    updateSubtitleStyle();
  }

  double screenRatio = 0.0;
  bool isManualFS = true;
  late final FullScreenMode mode = Pref.fullScreenMode;
  late final horizontalScreen = Pref.horizontalScreen;
  late final removeSafeArea = Pref.removeSafeArea;

  Future<void>? changeOrientation({
    required bool isVertical,
    DeviceOrientation? orientation,
  }) {
    if (orientation == null && (mode == .none || mode == .gravity)) {
      return null;
    }
    if (orientation == null &&
        (mode == .vertical ||
            (mode == .auto && isVertical) ||
            (mode == .ratio && (isVertical || screenRatio < kScreenRatio)))) {
      return portraitUpMode();
    } else {
      // https://github.com/flutter/flutter/issues/73651
      // https://github.com/flutter/flutter/issues/183708
      if (Platform.isAndroid) {
        if ((orientation ?? _orientation) == .landscapeRight) {
          return landscapeRightMode();
        } else {
          return landscapeLeftMode();
        }
      } else {
        if (orientation == .landscapeLeft) {
          return landscapeLeftMode();
        } else {
          return landscapeRightMode();
        }
      }
    }
  }

  // 全屏
  bool _fsProcessing = false;
  Future<void> triggerFullScreen({
    bool status = true,
    bool inAppFullScreen = false,
    DeviceOrientation? orientation,
    bool isManualFS = true,
  }) async {
    if (isDesktopPip) return;
    if (isFullScreen.value == status) return;

    if (_fsProcessing) return;
    _fsProcessing = true;
    this.isManualFS = isManualFS;
    try {
      if (status) {
        if (PlatformUtils.isMobile) {
          hideSystemBar();
          await changeOrientation(
            isVertical: isVertical,
            orientation: orientation,
          );
        } else {
          await enterDesktopFullScreen(inAppFullScreen: inAppFullScreen);
        }
      } else {
        if (PlatformUtils.isMobile) {
          if (!removeSafeArea) {
            showSystemBar();
          }
          if (orientation == null && mode == .none) {
            return;
          }
          await resetScreenRotation();
        } else {
          await exitDesktopFullScreen();
        }
      }
    } finally {
      _setFullScreen(status);
      _fsProcessing = false;
    }
  }

  void addPositionListener(ValueChanged<Duration> listener) {
    if (_playerCount == 0) return;
    _positionListeners.add(listener);
  }

  void removePositionListener(ValueChanged<Duration> listener) =>
      _positionListeners.remove(listener);

  void addStatusLister(ValueChanged<PlayerStatus> listener) {
    if (_playerCount == 0) return;
    _statusListeners.add(listener);
  }

  void removeStatusLister(ValueChanged<PlayerStatus> listener) =>
      _statusListeners.remove(listener);

  // 记录播放记录
  Future<void>? makeHeartBeat(
    int progress, {
    HeartBeatType type = .playing,
    bool isManual = false,
    dynamic aid,
    dynamic bvid,
    dynamic cid,
    dynamic epid,
    dynamic seasonId,
    dynamic pgcType,
    VideoType? videoType,
  }) {
    if (isLive ||
        !enableHeart ||
        progress == 0 ||
        (playerStatus.isPaused && !isManual)) {
      return null;
    }

    Future<void> send() {
      return VideoHttp.heartBeat(
        aid: aid ?? _aid,
        bvid: bvid ?? _bvid,
        cid: cid ?? this.cid,
        progress: progress,
        epid: epid ?? _epid,
        seasonId: seasonId ?? _seasonId,
        subType: pgcType ?? _pgcType,
        videoType: videoType ?? _videoType,
      );
    }

    switch (type) {
      case .playing:
        if (progress - _heartDuration >= 5) {
          _heartDuration = progress;
          return send();
        }
      case .status:
        if (progress - _heartDuration >= 2) {
          _heartDuration = progress;
          return send();
        }
      case .completed:
        if (playerStatus.isCompleted &&
            (durationInMilliseconds - positionInMilliseconds) <= 1000) {
          progress = -1;
        }
        return send();
    }
    return null;
  }

  void setPlayRepeat(PlayRepeat type) {
    playRepeat = type;
    if (!tempPlayerConf) video.put(VideoBoxKey.playRepeat, type.index);
  }

  void putSubtitleSettings() {
    setting.putAllNE({
      SettingBoxKey.subtitleFontScale: subtitleFontScale,
      SettingBoxKey.subtitleFontScaleFS: subtitleFontScaleFS,
      SettingBoxKey.subtitlePaddingH: subtitlePaddingH,
      SettingBoxKey.subtitlePaddingB: subtitlePaddingB,
      SettingBoxKey.subtitleBgOpacity: subtitleBgOpacity,
      SettingBoxKey.subtitleStrokeWidth: subtitleStrokeWidth,
      SettingBoxKey.subtitleFontWeight: subtitleFontWeight,
    });
  }

  bool _isCloseAll = false;
  bool get isCloseAll => _isCloseAll;

  Future<void>? resetScreenRotation() {
    if (horizontalScreen) {
      return fullMode();
    } else {
      return portraitUpMode();
    }
  }

  void onCloseAll() {
    _isCloseAll = true;
    if (PlatformUtils.isDesktop) exitDesktopFullScreen();
    dispose();
    Get.until((route) => route.isFirst);
  }

  void dispose() {
    // 每次减1，最后销毁
    resetScreenRotation();
    cancelLongPressTimer();
    _cancelSubForSeek();
    if (!_isCloseAll && _playerCount > 1) {
      _playerCount -= 1;
      _heartDuration = 0;
      return;
    }

    _playerCount = 0;
    _isDisposed = true;
    if (removeSafeArea) {
      showSystemBar();
    }
    danmakuController = null;
    _stopOrientationListener();
    _disableAutoEnterPip();
    setPlayCallBack(null);
    dmState.clear();
    if (showSeekPreview) {
      _clearPreview();
    }
    if (Platform.isAndroid) {
      AndroidHelper$ToDart.onUserLeaveHint?.release();
      AndroidHelper$ToDart.onUserLeaveHint = null;
    }
    _timer?.cancel();
    if (PlatformUtils.isDesktop) {
      windowManager.removeListener(this);
    }
    // _position.close();
    // _playerEventSubs?.cancel();
    // _sliderPosition.close();
    // _sliderTempPosition.close();
    // _isSliderMoving.close();
    // _duration.close();
    // _buffered.close();
    // _showControls.close();
    // _controlsLock.close();

    // playerStatus.close();
    // dataStatus.close();

    if (PlatformUtils.isDesktop && isAlwaysOnTop.value) {
      windowManager.setAlwaysOnTop(false);
    }

    _removeListeners();
    _positionListeners.clear();
    _statusListeners.clear();
    _stopWakeLockTimer();
    WakelockPlus.disable();
    if (kDebugMode) {
      debugPrint('dispose player');
    }
    _videoPlayerController?.dispose();
    _videoPlayerController = null;
    _enginePlaybackSpeed = null;
    _videoController = null;
    _instance = null;
    videoPlayerServiceHandler?.clear();
  }

  static void updatePlayCount() {
    if (_instance?._playerCount == 1) {
      _instance?.dispose();
    } else {
      _instance?._playerCount -= 1;
    }
  }

  void setContinuePlayInBackground() {
    continuePlayInBackground.toggle();
    if (!tempPlayerConf) {
      setting.put(
        SettingBoxKey.continuePlayInBackground,
        continuePlayInBackground.value,
      );
    }
  }

  int videoShotPage = 1;

  late final Map<String, ui.Image?> previewCache = {};
  LoadingState<VideoShotData>? videoShot;
  double? hoverDx;
  late final RxBool showPreview = false.obs;
  late final showSeekPreview = Pref.showSeekPreview;
  late final previewIndex = RxnInt();

  void updatePreviewIndex(int seconds) {
    if (videoShot == null) {
      videoShot = LoadingState.loading();
      getVideoShot();
      return;
    }
    if (videoShot case Success(:final response)) {
      showPreview.value = true;
      final index = max(
        0,
        (response.index.where((item) => item <= seconds).length - 2),
      );
      if (previewIndex.value != index) {
        previewIndex.value = index;
      } else if (hoverDx != null) {
        previewIndex.refresh();
      }
    }
  }

  void hidePreviewIfNeeded() {
    if (showSeekPreview) {
      hidePreview();
    }
  }

  void hidePreview() {
    hoverDx = null;
    showPreview.value = false;
  }

  void _clearPreview() {
    hidePreview();
    previewIndex.value = null;
    videoShot = null;
    for (final i in previewCache.values) {
      i?.dispose();
    }
    previewCache.clear();
  }

  Future<void> getVideoShot() async {
    videoShot = await VideoHttp.videoshot(
      bvid: bvid,
      cid: cid!,
      index: videoShotPage,
    );
  }

  Future<void> takeScreenshot() async {
    SmartDialog.showToast('截图中');
    final image = await videoPlayerController?.screenshot();
    if (image != null) {
      SmartDialog.showToast('点击弹窗保存截图');
      final dispose = await showDialog<bool>(
        context: Get.context!,
        builder: (context) => GestureDetector(
          onTap: () async {
            Get.back(result: false);
            final bytes = await image.toByteData(format: .png);
            image.dispose();
            if (bytes != null) {
              final time = DurationUtils.formatDuration(
                positionInMilliseconds / 1000,
              ).replaceAll(':', '-');
              ImageUtils.saveByteImg(
                bytes: bytes.buffer.asUint8List(),
                fileName: 'screenshot_${cid}_$time',
              );
            } else {
              SmartDialog.showToast('保存失败');
            }
          },
          child: Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.only(right: 12),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: min(MediaQuery.widthOf(context) / 3, 350),
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(
                      width: 5,
                      color: ColorScheme.of(context).surface,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(5),
                    child: RawImage(image: image),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      if (dispose ?? true) image.dispose();
    } else {
      SmartDialog.showToast('截图失败');
    }
  }

  void onPopInvokedWithResult(bool didPop, Object? result) {
    if (didPop) {
      if (playerStatus.isPlaying) {
        pause();
      }

      setPlayCallBack(null);

      if (Platform.isAndroid && _playerCount <= 1) {
        _disableAutoEnterPip();
        if (!setSystemBrightness) {
          ScreenBrightnessPlatform.instance.resetApplicationScreenBrightness();
        }
      }

      return;
    }

    if (controlsLock.value) {
      onLockControl(false);
      return;
    }
    if (isDesktopPip) {
      exitDesktopPip();
      return;
    }
    if (isFullScreen.value) {
      triggerFullScreen(status: false);
      return;
    }
    Get.back();
  }
}

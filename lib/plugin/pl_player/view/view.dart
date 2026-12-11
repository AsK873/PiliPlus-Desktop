import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/common/motion.dart';
import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/cropped_image.dart';
import 'package:PiliPlus/common/widgets/custom_icon.dart';
import 'package:PiliPlus/common/widgets/disabled_icon.dart';
import 'package:PiliPlus/common/widgets/gesture/immediate_tap_gesture_recognizer.dart';
import 'package:PiliPlus/common/widgets/gesture/mouse_interactive_viewer.dart';
import 'package:PiliPlus/common/widgets/gesture/player_gesture_recognizer.dart';
import 'package:PiliPlus/common/widgets/loading_widget.dart';
import 'package:PiliPlus/common/widgets/pair.dart';
import 'package:PiliPlus/common/widgets/player_bar.dart';
import 'package:PiliPlus/common/widgets/progress_bar/audio_video_progress_bar.dart';
import 'package:PiliPlus/common/widgets/progress_bar/segment_progress_bar.dart';
import 'package:PiliPlus/common/widgets/view_safe_area.dart';
import 'package:PiliPlus/models/common/sponsor_block/action_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/post_segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/models/common/super_resolution_type.dart';
import 'package:PiliPlus/models/common/video/video_quality.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/models_new/video/video_detail/episode.dart' as ugc;
import 'package:PiliPlus/models_new/video/video_detail/ugc_season.dart';
import 'package:PiliPlus/pages/common/common_intro_controller.dart';
import 'package:PiliPlus/pages/danmaku/danmaku_model.dart';
import 'package:PiliPlus/pages/live_room/widgets/bottom_control.dart'
    as live_bottom;
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/pages/video/introduction/pgc/controller.dart';
import 'package:PiliPlus/pages/video/post_panel/popup_menu_text.dart';
import 'package:PiliPlus/pages/video/post_panel/view.dart';
import 'package:PiliPlus/pages/video/widgets/header_control.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/bottom_control_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_status.dart';
import 'package:PiliPlus/plugin/pl_player/models/double_tap_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/fullscreen_mode.dart';
import 'package:PiliPlus/plugin/pl_player/models/gesture_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/video_fit_type.dart';
import 'package:PiliPlus/plugin/pl_player/utils/fullscreen.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/app_bar_ani.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/abortable_long_press_recognizer.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/backward_seek.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/bottom_control.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/common_btn.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/forward_seek.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/mpv_convert_webp.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/play_pause_btn.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/player_colors.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/volume_control.dart';
import 'package:PiliPlus/utils/android/bindings.g.dart';
import 'package:PiliPlus/utils/cache_manager.dart';
import 'package:PiliPlus/utils/connectivity_utils.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/extension/theme_ext.dart';
import 'package:PiliPlus/utils/feed_back.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/image_utils.dart';
import 'package:PiliPlus/utils/mobile_observer.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:collection/collection.dart';
import 'package:easy_debounce/easy_throttle.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart'
    show RenderProxyBox, SemanticsConfiguration;
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_volume_controller/flutter_volume_controller.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:screen_brightness_platform_interface/screen_brightness_platform_interface.dart';
import 'package:window_manager/window_manager.dart';

part 'widgets.dart';

class PLVideoPlayer extends StatefulWidget {
  const PLVideoPlayer({
    required this.maxWidth,
    required this.maxHeight,
    required this.plPlayerController,
    this.videoDetailController,
    this.introController,
    required this.headerControl,
    this.bottomControl,
    this.danmuWidget,
    this.showEpisodes,
    this.showViewPoints,
    this.fill = Colors.black,
    this.alignment = Alignment.center,
    super.key,
  });

  final double maxWidth;
  final double maxHeight;
  final PlPlayerController plPlayerController;
  final VideoDetailController? videoDetailController;
  final CommonIntroController? introController;
  final Widget headerControl;
  final Widget? bottomControl;
  final Widget? danmuWidget;
  final void Function([
    int?,
    UgcSeason?,
    List<ugc.BaseEpisodeItem>?,
    String?,
    int?,
    int?,
  ])?
  showEpisodes;
  final VoidCallback? showViewPoints;
  final Color fill;
  final Alignment alignment;

  @override
  State<PLVideoPlayer> createState() => _PLVideoPlayerState();
}

class _PLVideoPlayerState extends State<PLVideoPlayer>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  late AnimationController _animationController;
  late VideoController videoController;
  late final CommonIntroController introController = widget.introController!;
  late final VideoDetailController videoDetailController =
      widget.videoDetailController!;

  final _playerKey = GlobalKey();
  final _videoKey = GlobalKey();

  final RxDouble _brightnessValue = 0.0.obs;
  final RxBool _brightnessIndicator = false.obs;
  Timer? _brightnessTimer;

  late FullScreenMode mode;

  late final RxBool showRestoreScaleBtn = false.obs;

  GestureType? _gestureType;
  Offset? _initialFocalPoint;

  bool _pauseDueToPauseUponEnteringBackgroundMode = false;

  StreamSubscription? _brightnessListener;
  void _onBrightnessChanged(double value) {
    if (mounted && _gestureType != .left) {
      _brightnessValue.value = value;
    }
  }

  void _getSystemBrightness() {
    ScreenBrightnessPlatform.instance.system.then((res) {
      if (mounted) {
        _brightnessValue.value = res;
      }
    });
  }

  void _getAppBrightness() {
    ScreenBrightnessPlatform.instance.application.then((res) {
      if (mounted) {
        _brightnessValue.value = res;
      }
    });
  }

  void _onVolumeChanged(double value) {
    if (mounted && !plPlayerController.volumeInterceptEventStream) {
      plPlayerController.volume.value = value;
      if (Platform.isIOS && !FlutterVolumeController.showSystemUI) {
        plPlayerController
          ..volumeIndicator.value = true
          ..volumeTimer?.cancel()
          ..volumeTimer = Timer(
            const Duration(milliseconds: 800),
            () {
              if (mounted) {
                plPlayerController.volumeIndicator.value = false;
              }
            },
          );
      }
    }
  }

  void _getCurrVolume() {
    FlutterVolumeController.getVolume().then((res) {
      if (mounted) {
        plPlayerController.volume.value = res!;
      }
    });
  }

  int? tmpSubtitlePaddingB;
  StreamSubscription? _controlsListener;
  void _onControlChanged(bool val) {
    final visible = val && !plPlayerController.controlsLock.value;

    if ((widget.headerControl.key as GlobalKey<TimeBatteryMixin>).currentState
        case final state?) {
      if (state.mounted) {
        state.getBatteryLevelIfNeeded();
        state.provider
          ?..startIfNeeded()
          ..muted = !visible;
        if (visible) {
          state.startClock();
        } else {
          state.stopClock();
        }
      }
    }

    if (visible) {
      _animationController.forward();
    } else {
      _animationController.reverse();
    }

    if (widget.videoDetailController case final controller?) {
      if (controller.vttSubtitlesIndex.value != 0) {
        if (visible) {
          const int minPadding = 70;
          if (plPlayerController.subtitlePaddingB < minPadding) {
            tmpSubtitlePaddingB = plPlayerController.subtitlePaddingB;
            plPlayerController
              ..subtitlePaddingB = minPadding
              ..subtitleConfig.value = plPlayerController.getSubConfig;
          }
        } else {
          if (tmpSubtitlePaddingB != null) {
            plPlayerController
              ..subtitlePaddingB = tmpSubtitlePaddingB!
              ..subtitleConfig.value = plPlayerController.getSubConfig;
            tmpSubtitlePaddingB = null;
          }
        }
      }
    }
  }

  @override
  void initState() {
    super.initState();
    addObserverMobile(this);

    _controlsListener = plPlayerController.showControls.listen(
      _onControlChanged,
    );

    _transformationController = TransformationController();

    _animationController = AnimationController(
      vsync: this,
      duration: MotionTokens.reduceMotionFromPlatform()
          ? Duration.zero
          : const Duration(milliseconds: 100),
    );
    videoController = plPlayerController.videoController!;

    if (PlatformUtils.isMobile) {
      Future.microtask(() {
        try {
          FlutterVolumeController.updateShowSystemUI(true);
          _getCurrVolume();
          FlutterVolumeController.addListener(
            _onVolumeChanged,
            // The plugin defaults to ambient and overwrites AVAudioSession.
            // Keep media playback audible regardless of listener/mpv init order.
            category: AudioSessionCategory.playback,
            emitOnStart: false,
          );
        } catch (_) {}

        try {
          if (Platform.isIOS || plPlayerController.setSystemBrightness) {
            _getSystemBrightness();
            _brightnessListener = ScreenBrightnessPlatform
                .instance
                .onSystemScreenBrightnessChanged
                .listen(_onBrightnessChanged);
          } else {
            _getAppBrightness();
            _brightnessListener = ScreenBrightnessPlatform
                .instance
                .onApplicationScreenBrightnessChanged
                .listen(_onBrightnessChanged);
          }
        } catch (_) {}
      });
    }

    if (plPlayerController.enableTapDm) {
      _tapGestureRecognizer = ImmediateTapGestureRecognizer(
        onTapDown: plPlayerController.enableShowDanmaku.value
            ? _onTapDown
            : null,
        onTapUp: _onTapUp,
        onTapCancel: _removeDmAction,
      );

      _danmakuListener = plPlayerController.enableShowDanmaku.listen((value) {
        if (!value) _removeDmAction();
        _tapGestureRecognizer.onTapDown = value ? _onTapDown : null;
      });
    } else {
      _tapGestureRecognizer = ImmediateTapGestureRecognizer(onTapUp: _onTapUp);
    }

    _doubleTapGestureRecognizer = DoubleTapGestureRecognizer()
      ..onDoubleTapDown = _onDoubleTapDown;

    _scaleGestureRecognizer = PlayerScaleGestureRecognizer(
      debugOwner: this,
      dragStartBehavior: .start,
      allowedButtonsFilter: (buttons) => buttons == kPrimaryButton,
      trackpadScrollToScaleFactor: const Offset(
        0,
        -1 / kDefaultMouseScrollToScaleFactor,
      ),
      trackpadScrollCausesScale: false,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!plPlayerController.continuePlayInBackground.value) {
      late final player = plPlayerController.videoPlayerController;
      if (const <AppLifecycleState>[.paused, .detached].contains(state)) {
        if (player != null && player.state.playing) {
          _pauseDueToPauseUponEnteringBackgroundMode = true;
          player.pause();
        }
      } else {
        if (_pauseDueToPauseUponEnteringBackgroundMode) {
          _pauseDueToPauseUponEnteringBackgroundMode = false;
          player?.play();
        }
      }
    }
  }

  Future<void> setBrightness(double value) async {
    _brightnessValue.value = value;
    try {
      if (Platform.isIOS || plPlayerController.setSystemBrightness) {
        await ScreenBrightnessPlatform.instance.setSystemScreenBrightness(
          value,
        );
      } else {
        await ScreenBrightnessPlatform.instance.setApplicationScreenBrightness(
          value,
        );
      }
    } catch (_) {}
    _brightnessIndicator.value = true;
    _brightnessTimer?.cancel();
    _brightnessTimer = Timer(const Duration(milliseconds: 200), () {
      if (mounted) {
        _brightnessIndicator.value = false;
      }
    });
    plPlayerController.brightness.value = value;
  }

  @override
  void dispose() {
    removeObserverMobile(this);
    _danmakuListener?.cancel();
    _tapGestureRecognizer.dispose();
    final longPressRecognizer = _longPressRecognizer;
    if (longPressRecognizer != null) {
      // 先注销：避免控制器仍持有已 dispose 的识别器
      plPlayerController.unregisterSpeedRecognizer(longPressRecognizer);
      // dispose 会取消 deadline 定时器，旧 State 不会留下 active pointer
      longPressRecognizer.dispose();
    }
    _doubleTapGestureRecognizer.dispose();
    _scaleGestureRecognizer.dispose();
    _brightnessListener?.cancel();
    _controlsListener?.cancel();
    _animationController.dispose();
    _transformationController.dispose();
    _removeDmAction();
    if (PlatformUtils.isMobile) {
      FlutterVolumeController.removeListener();
    }
    super.dispose();
  }

  // 动态构建底部控制条
  Widget buildBottomControl(
    VideoDetailController videoDetailController,
    bool isLandscape,
  ) {
    final videoDetail = introController.videoDetail.value;
    final isSeason = videoDetail.ugcSeason != null;
    final isPart = videoDetail.pages != null && videoDetail.pages!.length > 1;
    final isPgc = !videoDetailController.isUgc;
    final isPlayAll = videoDetailController.isPlayAll;
    final anySeason = isSeason || isPart || isPgc || isPlayAll;
    final isFullScreen = this.isFullScreen;
    final double widgetWidth = isLandscape && isFullScreen ? 42 : 35;

    Widget progressWidget(
      BottomControlType bottomControl,
    ) => switch (bottomControl) {
      /// 播放暂停
      BottomControlType.playOrPause => PlayOrPauseButton(
        plPlayerController: plPlayerController,
      ),

      /// 上一集
      BottomControlType.pre => ComBtn(
        width: widgetWidth,
        height: 30,
        tooltip: '上一集',
        icon: const Icon(
          Icons.skip_previous,
          size: 22,
          color: PlayerColors.icon,
        ),
        onTap: () {
          if (!introController.prevPlay()) {
            SmartDialog.showToast('已经是第一集了');
          }
        },
      ),

      /// 下一集
      BottomControlType.next => ComBtn(
        width: widgetWidth,
        height: 30,
        tooltip: '下一集',
        icon: const Icon(
          Icons.skip_next,
          size: 22,
          color: PlayerColors.icon,
        ),
        onTap: () {
          if (!introController.nextPlay()) {
            SmartDialog.showToast('已经是最后一集了');
          }
        },
      ),

      /// 时间进度
      BottomControlType.time => Obx(
        () => _VideoTime(
          position: DurationUtils.formatDuration(
            plPlayerController.position.value,
          ),
          duration: DurationUtils.formatDuration(
            plPlayerController.duration.value,
          ),
        ),
      ),

      /// 高能进度条
      BottomControlType.dmChart => Obx(
        () {
          final list = videoDetailController.dmTrend.value?.dataOrNull;
          if (list != null && list.isNotEmpty) {
            final show = videoDetailController.showDmTrendChart.value;
            return ComBtn(
              width: widgetWidth,
              height: 30,
              tooltip: '高能进度条',
              icon: DisabledIcon(
                disable: !show,
                child: const Icon(
                  Icons.show_chart,
                  size: 22,
                  color: PlayerColors.icon,
                ),
              ),
              onTap: () => videoDetailController.showDmTrendChart.value = !show,
            );
          }
          return const SizedBox.shrink();
        },
      ),

      /// 超分辨率
      BottomControlType.superResolution => Obx(
        () {
          final type = plPlayerController.superResolutionType.value;
          return PopupMenuButton<SuperResolutionType>(
            onOpened: () => plPlayerController.setPipMenuShowing(true),
            onCanceled: () => plPlayerController.setPipMenuShowing(false),
            onSelected: (_) => plPlayerController.setPipMenuShowing(false),
            tooltip: '超分辨率',
            requestFocus: false,
            initialValue: type,
            color: Colors.black.withValues(alpha: 0.8),
            itemBuilder: (context) {
              return SuperResolutionType.values
                  .map(
                    (type) => PopupMenuItem<SuperResolutionType>(
                      height: 35,
                      padding: const EdgeInsets.only(left: 30),
                      value: type,
                      onTap: () => plPlayerController.setShader(type),
                      child: Text(
                        type.label,
                        style: const TextStyle(
                          color: PlayerColors.icon,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  )
                  .toList();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                type.label,
                style: const TextStyle(color: PlayerColors.icon, fontSize: 13),
              ),
            ),
          );
        },
      ),

      /// 分段信息
      BottomControlType.viewPoints => Obx(
        () {
          if (videoDetailController.viewPointList.isNotEmpty) {
            return ComBtn(
              width: widgetWidth,
              height: 30,
              tooltip: '分段信息',
              icon: DisabledIcon(
                disable: !videoDetailController.showVP.value,
                child: const Icon(
                  CustomIcons.view_headline_rotate_90,
                  size: 22,
                  color: PlayerColors.icon,
                ),
              ),
              onTap: widget.showViewPoints,
              onLongPress: () {
                Feedback.forLongPress(context);
                videoDetailController.showVP.toggle();
              },
              onSecondaryTap: PlatformUtils.isMobile
                  ? null
                  : () => videoDetailController.showVP.toggle(),
            );
          }
          return const SizedBox.shrink();
        },
      ),

      /// 选集
      BottomControlType.episode => ComBtn(
        width: widgetWidth,
        height: 30,
        tooltip: '选集',
        icon: const Icon(
          Icons.list,
          size: 22,
          color: PlayerColors.icon,
        ),
        onTap: () {
          if (videoDetailController.isFileSource) {
            // TODO
            return;
          }
          // part -> playAll -> season(pgc)
          if (isPlayAll && !isPart) {
            widget.showEpisodes?.call();
            return;
          }
          int? index;
          int currentCid = plPlayerController.cid!;
          String bvid = plPlayerController.bvid;
          List<ugc.BaseEpisodeItem> episodes = [];
          if (isSeason) {
            final sections = videoDetail.ugcSeason!.sections!;
            for (int i = 0; i < sections.length; i++) {
              final episodesList = sections[i].episodes!;
              for (final item in episodesList) {
                if (item.cid == currentCid) {
                  index = i;
                  episodes = episodesList;
                  break;
                }
              }
            }
          } else if (isPart) {
            episodes = videoDetail.pages!;
          } else if (isPgc) {
            episodes =
                (introController as PgcIntroController).pgcItem.episodes!;
          }
          widget.showEpisodes?.call(
            index,
            isSeason ? videoDetail.ugcSeason! : null,
            isSeason ? null : episodes,
            bvid,
            IdUtils.bv2av(bvid),
            isSeason && isPart
                ? videoDetailController.seasonCid ?? currentCid
                : currentCid,
          );
        },
      ),

      /// 画面比例
      BottomControlType.fit => Obx(
        () {
          final fit = plPlayerController.videoFit.value;
          return PopupMenuButton<VideoFitType>(
            onOpened: () => plPlayerController.setPipMenuShowing(true),
            onCanceled: () => plPlayerController.setPipMenuShowing(false),
            onSelected: (_) => plPlayerController.setPipMenuShowing(false),
            tooltip: '画面比例',
            requestFocus: false,
            initialValue: fit,
            color: Colors.black.withValues(alpha: 0.8),
            itemBuilder: (context) {
              return VideoFitType.values
                  .map(
                    (boxFit) => PopupMenuItem<VideoFitType>(
                      height: 35,
                      padding: const EdgeInsets.only(left: 30),
                      value: boxFit,
                      onTap: () => plPlayerController.toggleVideoFit(boxFit),
                      child: Text(
                        boxFit.desc,
                        style: const TextStyle(
                          color: PlayerColors.icon,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  )
                  .toList();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                fit.desc,
                style: const TextStyle(color: PlayerColors.icon, fontSize: 13),
              ),
            ),
          );
        },
      ),

      BottomControlType.aiTranslate => Obx(
        () {
          final list = videoDetailController.languages.value;
          if (list != null && list.isNotEmpty) {
            return PopupMenuButton<String>(
              onOpened: () => plPlayerController.setPipMenuShowing(true),
              onCanceled: () => plPlayerController.setPipMenuShowing(false),
              tooltip: '翻译',
              requestFocus: false,
              initialValue: videoDetailController.currLang.value,
              onSelected: (value) {
                plPlayerController.setPipMenuShowing(false);
                videoDetailController.setLanguage(value);
              },
              color: Colors.black.withValues(alpha: 0.8),
              itemBuilder: (context) => [
                const PopupMenuItem<String>(
                  height: 35,
                  value: '',
                  child: Text(
                    "关闭翻译",
                    style: TextStyle(color: PlayerColors.icon, fontSize: 13),
                  ),
                ),
                ...list.map(
                  (e) => PopupMenuItem<String>(
                    height: 35,
                    value: e.lang,
                    child: Text(
                      e.title!,
                      style: const TextStyle(
                        color: PlayerColors.icon,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
              ],
              child: SizedBox(
                width: widgetWidth,
                height: 30,
                child: const Icon(
                  Icons.translate,
                  size: 18,
                  color: PlayerColors.icon,
                ),
              ),
            );
          }
          return const SizedBox.shrink();
        },
      ),

      /// 字幕
      BottomControlType.subtitle => Obx(
        () {
          if (videoDetailController.subtitles.isNotEmpty) {
            final val = videoDetailController.vttSubtitlesIndex.value;
            return PopupMenuButton<int>(
              tooltip: '字幕',
              onOpened: () => plPlayerController.setPipMenuShowing(true),
              onCanceled: () => plPlayerController.setPipMenuShowing(false),
              onSelected: (_) => plPlayerController.setPipMenuShowing(false),
              requestFocus: false,
              initialValue: val,
              color: Colors.black.withValues(alpha: 0.8),
              itemBuilder: (context) {
                return [
                  PopupMenuItem<int>(
                    value: 0,
                    height: 35,
                    onTap: () => videoDetailController.setSubtitle(0),
                    child: const Text(
                      "关闭字幕",
                      style: TextStyle(
                        color: PlayerColors.icon,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  ...videoDetailController.subtitles.mapIndexed((i, e) {
                    return PopupMenuItem<int>(
                      value: i + 1,
                      height: 35,
                      onTap: () => videoDetailController.setSubtitle(i + 1),
                      child: Text(
                        e.lanDoc ?? e.lan,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const .new(
                          color: PlayerColors.icon,
                          fontSize: 13,
                        ),
                      ),
                    );
                  }),
                ];
              },
              child: SizedBox(
                width: widgetWidth,
                height: 30,
                child: val == 0
                    ? const Icon(
                        Icons.closed_caption_off_outlined,
                        size: 22,
                        color: PlayerColors.icon,
                      )
                    : const Icon(
                        Icons.closed_caption_off_rounded,
                        size: 22,
                        color: PlayerColors.icon,
                      ),
              ),
            );
          }
          return const SizedBox.shrink();
        },
      ),

      /// 播放速度
      BottomControlType.speed => Obx(
        () => PopupMenuButton<double>(
          onOpened: () => plPlayerController.setPipMenuShowing(true),
          onCanceled: () => plPlayerController.setPipMenuShowing(false),
          onSelected: (_) => plPlayerController.setPipMenuShowing(false),
          tooltip: '倍速',
          requestFocus: false,
          initialValue: plPlayerController.playbackSpeed,
          color: Colors.black.withValues(alpha: 0.8),
          itemBuilder: (context) {
            return plPlayerController.speedList
                .map(
                  (double speed) => PopupMenuItem<double>(
                    height: 35,
                    padding: const EdgeInsets.only(left: 30),
                    value: speed,
                    onTap: () => plPlayerController.setPlaybackSpeed(speed),
                    child: Text(
                      "${speed}X",
                      style: const TextStyle(
                        color: PlayerColors.icon,
                        fontSize: 13,
                      ),
                      semanticsLabel: "$speed倍速",
                    ),
                  ),
                )
                .toList();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              "${plPlayerController.playbackSpeed}X",
              style: const TextStyle(color: PlayerColors.icon, fontSize: 13),
              semanticsLabel: "${plPlayerController.playbackSpeed}倍速",
            ),
          ),
        ),
      ),

      BottomControlType.qa => Obx(
        () {
          final VideoQuality? currentVideoQa =
              videoDetailController.currentVideoQa.value;
          if (currentVideoQa == null) {
            return const SizedBox.shrink();
          }
          final PlayUrlModel videoInfo = videoDetailController.data;
          if (videoInfo.dash == null) {
            return const SizedBox.shrink();
          }
          final videoFormat = videoInfo.supportFormats!;
          final availableQa = videoInfo.dash!.video!.availableVideoQualities;
          return PopupMenuButton<int>(
            tooltip: '画质',
            onOpened: () => plPlayerController.setPipMenuShowing(true),
            onCanceled: () => plPlayerController.setPipMenuShowing(false),
            onSelected: (_) => plPlayerController.setPipMenuShowing(false),
            requestFocus: false,
            initialValue: currentVideoQa.code,
            color: Colors.black.withValues(alpha: 0.8),
            itemBuilder: (context) {
              return List.generate(
                videoFormat.length,
                (index) {
                  final item = videoFormat[index];
                  final enabled = availableQa.contains(item.quality);
                  return PopupMenuItem<int>(
                    enabled: enabled,
                    height: 35,
                    padding: const EdgeInsets.only(left: 15, right: 10),
                    value: item.quality,
                    onTap: () async {
                      if (currentVideoQa.code == item.quality) {
                        return;
                      }
                      final int quality = item.quality!;
                      final newQa = VideoQuality.fromCode(quality);
                      videoDetailController
                        ..plPlayerController.cacheVideoQa = newQa.code
                        ..currentVideoQa.value = newQa
                        ..updatePlayer();

                      SmartDialog.showToast("画质已变为：${newQa.desc}");

                      // update
                      if (!plPlayerController.tempPlayerConf) {
                        GStorage.setting.put(
                          await ConnectivityUtils.isWiFi
                              ? SettingBoxKey.defaultVideoQa
                              : SettingBoxKey.defaultVideoQaCellular,
                          quality,
                        );
                      }
                    },
                    child: Text(
                      item.newDesc ?? '',
                      style: enabled
                          ? const TextStyle(
                              color: PlayerColors.icon,
                              fontSize: 13,
                            )
                          : const TextStyle(
                              color: Color(0x62FFFFFF),
                              fontSize: 13,
                            ),
                    ),
                  );
                },
              );
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                currentVideoQa.shortDesc,
                style: const TextStyle(color: PlayerColors.icon, fontSize: 13),
              ),
            ),
          );
        },
      ),

      /// 全屏
      BottomControlType.fullscreen => ComBtn(
        width: widgetWidth,
        height: 30,
        tooltip: isFullScreen ? '退出全屏' : '全屏',
        icon: isFullScreen
            ? const Icon(
                Icons.fullscreen_exit,
                size: 24,
                color: PlayerColors.icon,
              )
            : const Icon(Icons.fullscreen, size: 24, color: PlayerColors.icon),
        onTap: () =>
            plPlayerController.triggerFullScreen(status: !isFullScreen),
        onSecondaryTap: () => plPlayerController.triggerFullScreen(
          status: !isFullScreen,
          inAppFullScreen: true,
        ),
      ),

      /// 音量：桌面端内联图标 + 自适应宽度滑块；极窄窗口/PiP 仅图标。
      /// 左右键均为静音/取消静音，拖动期间控制栏常驻。
      BottomControlType.volume => VolumeControl(
        plPlayerController: plPlayerController,
        width: widgetWidth,
        sliderWidth: _volumeSliderWidth,
      ),

      /// 弹幕显示开关：与顶栏开关共用 HeaderControlState.toggleDanmaku()。
      BottomControlType.danmakuToggle => Obx(() {
        final enable = plPlayerController.enableShowDanmaku.value;
        return ComBtn(
          width: widgetWidth,
          height: 30,
          tooltip: enable ? '关闭弹幕' : '开启弹幕',
          icon: Icon(
            enable ? CustomIcons.dm_on : CustomIcons.dm_off,
            size: 22,
            color: PlayerColors.icon,
          ),
          onTap: () {
            _headerControlState?.toggleDanmaku();
          },
        );
      }),

      /// 弹幕设置：复用顶栏的 HeaderControlState.showSetDanmaku()。
      BottomControlType.danmakuSettings => ComBtn(
        width: widgetWidth,
        height: 30,
        tooltip: '弹幕设置',
        icon: const Icon(
          CustomIcons.dm_settings,
          size: 22,
          color: PlayerColors.icon,
        ),
        onTap: () {
          _headerControlState?.showSetDanmaku();
        },
      ),

      /// 网页全屏：播放器铺满当前程序窗口，不进入系统级全屏；再次点击恢复原布局
      /// 尺寸/图标大小与「全屏」按钮完全一致
      BottomControlType.webFullScreen => ComBtn(
        width: widgetWidth,
        height: 30,
        tooltip: isFullScreen ? '退出全屏' : '网页全屏',
        icon: isFullScreen
            ? const Icon(
                Icons.close_fullscreen,
                size: 24,
                color: PlayerColors.icon,
              )
            : const Icon(Icons.fit_screen, size: 24, color: PlayerColors.icon),
        onTap: () => plPlayerController.triggerFullScreen(
          status: !isFullScreen,
          inAppFullScreen: true,
        ),
      ),
    };

    final isNotFileSource = !plPlayerController.isFileSource;

    // 竖屏 PiP 可用宽度过窄：底栏不再加弹幕开关/设置，避免整行被明显压缩；
    // 该形态下顶栏仍保留弹幕设置入口，二者互补、不会重复。
    final showBottomDanmaku =
        PlatformUtils.isDesktop &&
        (!plPlayerController.isDesktopPip || isLandscape);

    List<BottomControlType> userSpecifyItemLeft = [
      .playOrPause,
      .time,
      if (!isNotFileSource || anySeason) ...[.pre, .next],
      // 原音量位置：桌面端改为弹幕开关 + 弹幕设置入口。
      if (showBottomDanmaku) ...[.danmakuToggle, .danmakuSettings],
    ];

    final flag =
        isFullScreen || plPlayerController.isDesktopPip || maxWidth >= 500;
    final List<BottomControlType> userSpecifyItemRight = [
      // 1) 播放列表
      if (isNotFileSource && anySeason) .episode,
      // 2) 音量：内联图标 + 滑块，宽度按播放器宽度自适应
      if (PlatformUtils.isDesktop) .volume,
      // 条件项：分段信息 / 高能进度条
      if (plPlayerController.showViewPoints) .viewPoints,
      if (isNotFileSource && plPlayerController.showDmChart) .dmChart,
      // 3) 自动（画面比例，显示当前值）
      if (flag) .fit,
      if (isNotFileSource) .aiTranslate,
      .subtitle,
      // 4) 倍速
      .speed,
      // 5) 画质
      if (isNotFileSource && flag) .qa,
      if (plPlayerController.isAnim) .superResolution,
      // 6) 画面模式（网页全屏）
      if (PlatformUtils.isDesktop && !plPlayerController.isDesktopPip)
        .webFullScreen,
      // 7) 全屏
      if (!plPlayerController.isDesktopPip) .fullscreen,
    ];
    return PlayerBar(
      children: [
        Row(
          mainAxisSize: .min,
          children: userSpecifyItemLeft.map(progressWidget).toList(),
        ),
        Row(
          mainAxisSize: .min,
          children: userSpecifyItemRight.map(progressWidget).toList(),
        ),
      ],
    );
  }

  PlPlayerController get plPlayerController => widget.plPlayerController;

  /// 顶栏状态：桌面底栏的弹幕开关/设置入口复用它，避免重复实现逻辑。
  HeaderControlState? get _headerControlState {
    final state = videoDetailController.headerCtrKey.currentState;
    return state is HeaderControlState ? state : null;
  }

  bool get isFullScreen => plPlayerController.isFullScreen.value;

  /// 音量滑块自适应宽度：宽屏 72、普通窗口 56、极窄/PiP 0（仅图标）。
  double get _volumeSliderWidth {
    if (!PlatformUtils.isDesktop || plPlayerController.isDesktopPip) {
      return 0;
    }
    if (maxWidth >= 1100) {
      return 72;
    }
    if (maxWidth >= 620) {
      return 56;
    }
    return 0;
  }

  /// 桌面「系统全屏」下播放器 UI 控制层的放大倍率。
  ///
  /// 基准 1280×720：`clamp(min(w / 1280, h / 720), 1.0, 1.5)`，量化到 0.05 步进。
  /// 只读 [build] 里已算好的 [maxWidth]/[maxHeight]，不读 MediaQuery；
  /// 普通窗口（含最大化）、网页全屏、PiP、移动端恒为 1.0。
  double get _playerUiScale {
    if (!PlatformUtils.isDesktop || !isDesktopSystemFullScreen) {
      return 1.0;
    }
    final scale = math.min(maxWidth / 1280.0, maxHeight / 720.0);
    return (scale.clamp(1.0, 1.5) * 20).round() / 20;
  }

  /// 把播放器「UI 控制层」交给 [_PlayerUiScale]。
  ///
  /// 仅桌面系统全屏且 [_playerUiScale] > 1.0 时才以虚拟视口放大，
  /// 其余情况 [_PlayerUiScale] 原样返回 child（不增加任何层）。
  Widget _playerUiScaled(
    Widget child, [
    Alignment alignment = Alignment.topLeft,
  ]) {
    return _PlayerUiScale(
      scale: _playerUiScale,
      viewport: Size(maxWidth, maxHeight),
      alignment: alignment,
      child: child,
    );
  }

  late final TransformationController _transformationController;

  late ColorScheme colorScheme;
  late double maxWidth;
  late double maxHeight;

  /// 上一次 MediaQuery 尺寸：用于在 [didChangeDependencies] 里识别「窗口尺寸/最大化变化」。
  Size? _lastViewSize;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    colorScheme = ColorScheme.of(context);
    // 窗口尺寸 / 最大化状态变化会让 MediaQuery 变化并重建播放器。
    // 长按倍速（长按 = 临时加速）不允许跨越窗口尺寸变化继续生效：一旦松开事件
    // 在窗口状态切换（最大化 / 还原）中丢失，播放速度会永久停在长按倍速上
    // （实测：长按 3× 后丢失松手 ⇒ 一直 3×）。这里做一次幂等收尾，
    // 恢复到「长按前的正常速度」；不在长按中时该调用无任何副作用。
    final size = MediaQuery.sizeOf(context);
    if (size != _lastViewSize) {
      _lastViewSize = size;
      // 窗口尺寸变化（最大化/还原/缩放）是手势边界：
      // 1) 记录给「窗口输入稳定期」——紧随其后的合成 PointerDown 不再 arm 长按；
      // 2) 交由控制器真正中止本次长按（取消 deadline 定时器），并幂等收尾
      plPlayerController
        ..markWindowChanged()
        ..notifySpeedViewSizeChanged();
    }
  }

  @override
  void didUpdateWidget(covariant PLVideoPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (Platform.isAndroid && AndroidHelper.isPipMode) {
      plPlayerController.controls = false;
    }
  }

  void _onPanStart(ScaleStartDetails details) {
    _gestureType = null;
    _initialFocalPoint = details.localFocalPoint;
  }

  void _onScaleUpdate(double scale) {
    showRestoreScaleBtn.value = scale != 1.0;
  }

  void _onHorizontalDragStart() {
    plPlayerController.onSeekStart(plPlayerController.position.value);
  }

  void _onHorizontalDragUpdate(double dx) {
    final curPos =
        plPlayerController.seekToPos?.inMilliseconds ??
        plPlayerController.seekPosition.value * 1000;
    final posDelta = (plPlayerController.sliderScale * dx / maxWidth).round();
    final newPos = (curPos + posDelta).clamp(
      0,
      plPlayerController.durationInMilliseconds,
    );
    final seconds = newPos ~/ 1000;
    plPlayerController
      ..seekToPos = Duration(milliseconds: newPos)
      ..seekPosition.value = seconds;
    if (!plPlayerController.isFileSource &&
        plPlayerController.showSeekPreview) {
      plPlayerController.updatePreviewIndex(seconds);
    }
  }

  void _onHorizontalDragEnd() {
    if (plPlayerController.seekToPos case final seekToPos?) {
      feedBack();
      plPlayerController
        ..position.value = seekToPos.inSeconds
        ..seekTo(seekToPos, isSeek: false)
        ..seekToPos = null;
    } else {
      plPlayerController.position.value =
          plPlayerController.videoPlayerController?.state.position.inSeconds ??
          0;
    }
    plPlayerController.onSeekEnd();
  }

  void _onPanUpdate(ScaleUpdateDetails details) {
    // PiP 下拖动已用于移动窗口，不再进入快进/亮度/音量分支。
    if (plPlayerController.isDesktopPip) return;
    if (_gestureType == null) {
      final cumulativeDelta = details.localFocalPoint - _initialFocalPoint!;
      if (cumulativeDelta.distanceSquared < 1) return;
      final dx = cumulativeDelta.dx.abs();
      final dy = cumulativeDelta.dy.abs();
      if (dx > 3 * dy) {
        _onHorizontalDragStart();
        _gestureType = .horizontal;
      } else if (dy > 3 * dx) {
        if (!plPlayerController.enableSlideVolumeBrightness &&
            !plPlayerController.enableSlideFS) {
          return;
        }

        final double tapPosition = details.localFocalPoint.dx;
        final double sectionWidth = maxWidth / 3;
        if (tapPosition < sectionWidth) {
          if (!plPlayerController.enableSlideVolumeBrightness) {
            return;
          }
          // 左边区域
          if (PlatformUtils.isDesktop) {
            _gestureType = .right;
          } else {
            _gestureType = .left;
          }
        } else if (tapPosition < sectionWidth * 2) {
          if (!plPlayerController.enableSlideFS) {
            return;
          }
          // 全屏
          _gestureType = .center;
        } else {
          if (!plPlayerController.enableSlideVolumeBrightness) {
            return;
          }
          // 右边区域
          _gestureType = .right;
        }
      }
      return;
    }

    Offset delta = details.focalPointDelta;

    if (_gestureType == .horizontal) {
      // live模式下禁用
      if (plPlayerController.isLive) return;

      final height = maxHeight * 0.125;
      if (details.localFocalPoint.dy <= height &&
          (details.localFocalPoint.dx >= maxWidth * 0.875 ||
              details.localFocalPoint.dx <= maxWidth * 0.125)) {
        if (!plPlayerController.hasToasted) {
          plPlayerController
            ..seekToPos = null
            ..hasToasted = true
            ..hidePreviewIfNeeded();
          SmartDialog.showAttach(
            targetContext: context,
            alignment: .center,
            usePenetrate: true,
            animationType: .fade,
            maskColor: Colors.transparent,
            displayTime: const Duration(milliseconds: 1500),
            animationTime: const Duration(milliseconds: 200),
            builder: (context) => Container(
              padding: const .symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                borderRadius: const .all(.circular(6)),
                color: colorScheme.secondaryContainer,
              ),
              child: Text(
                '松开手指，取消进退',
                style: TextStyle(color: colorScheme.onSecondaryContainer),
              ),
            ),
          );
        }
        return;
      } else if (plPlayerController.hasToasted) {
        plPlayerController.hasToasted = false;
      }

      _onHorizontalDragUpdate(delta.dx);
    } else if (_gestureType == .left) {
      // 左边区域 👈
      final double level = maxHeight * 3;
      final double brightness = (_brightnessValue.value - delta.dy / level)
          .clamp(0.0, 1.0);
      setBrightness(brightness);
    } else if (_gestureType == .center) {
      // 全屏
      const double threshold = 2.5; // 滑动阈值
      double cumulativeDy = details.localFocalPoint.dy - _initialFocalPoint!.dy;

      void fullScreenTrigger(bool status) {
        plPlayerController.triggerFullScreen(status: status);
      }

      if (cumulativeDy > threshold) {
        _gestureType = .center_down;
        if (isFullScreen ^ plPlayerController.fullScreenGestureReverse) {
          fullScreenTrigger(
            plPlayerController.fullScreenGestureReverse,
          );
        }
      } else if (cumulativeDy < -threshold) {
        _gestureType = .center_up;
        if (!isFullScreen ^ plPlayerController.fullScreenGestureReverse) {
          fullScreenTrigger(
            !plPlayerController.fullScreenGestureReverse,
          );
        }
      }
    } else if (_gestureType == .right) {
      // 右边区域
      final double level = maxHeight * 0.5;
      EasyThrottle.throttle(
        'setVolume',
        const Duration(milliseconds: 20),
        () {
          final double volume = clampDouble(
            plPlayerController.volume.value - delta.dy / level,
            0.0,
            plPlayerController.maxVolume,
          );
          plPlayerController.setVolume(volume);
        },
      );
    }
  }

  void _onPanEnd(ScaleEndDetails details) {
    if (_gestureType == .horizontal) {
      _onHorizontalDragEnd();
    }
    _initialFocalPoint = null;
    _gestureType = null;
  }

  void onDoubleTapDownMobile(TapDownDetails details) {
    if (plPlayerController.isLive || plPlayerController.controlsLock.value) {
      return;
    }
    final double tapPosition = details.localPosition.dx;
    final double sectionWidth = maxWidth / 4;
    DoubleTapType type;
    if (tapPosition < sectionWidth) {
      type = DoubleTapType.left;
    } else if (tapPosition < sectionWidth * 3) {
      type = DoubleTapType.center;
    } else {
      type = DoubleTapType.right;
    }
    plPlayerController.doubleTapFuc(type);
  }

  void _onTapUp(TapUpDetails details) {
    // 点击播放器空白区域时收起音量浮层
    plPlayerController.volumePanelCloser?.call();
    switch (details.kind) {
      case ui.PointerDeviceKind.mouse when PlatformUtils.isDesktop:
        plPlayerController.onDoubleTapCenter();
      default:
        if (_suspendedDm == null) {
          plPlayerController.controls = !plPlayerController.showControls.value;
        } else if (_suspendedDm!.suspend) {
          _dmOffset.value = details.localPosition;
        } else {
          _suspendedDm = null;
        }
    }
  }

  void _onTapDown(TapDownDetails details) {
    final ctr = plPlayerController.danmakuController;
    if (ctr != null) {
      final pos = details.localPosition;
      final res = ctr.findSingleDanmaku(pos);
      if (res != null) {
        final (dy, item) = res;
        if (item != _suspendedDm) {
          _suspendedDm?.suspend = false;
          if (item.content.extra == null) {
            _dmOffset.value = null;
            return;
          }
          _suspendedDm = item..suspend = true;
          this.dy = dy;
        }
      } else {
        _suspendedDm?.suspend = false;
        _dmOffset.value = null;
      }
    }
  }

  void _onDoubleTapDown(TapDownDetails details) {
    switch (details.kind) {
      case ui.PointerDeviceKind.mouse when PlatformUtils.isDesktop:
        plPlayerController.triggerFullScreen(status: !isFullScreen);
      default:
        onDoubleTapDownMobile(details);
    }
  }

  AbortableLongPressRecognizer? _longPressRecognizer;
  AbortableLongPressRecognizer get longPressRecognizer =>
      _longPressRecognizer ??=
          AbortableLongPressRecognizer(
              duration: plPlayerController.enableTapDm
                  ? const Duration(milliseconds: 300)
                  : null,
            )
            ..onLongPressStart = ((_) =>
                plPlayerController.setLongPressStatus(true))
            ..onLongPressEnd = ((_) =>
                plPlayerController.setLongPressStatus(false))
            ..onLongPressCancel = (() =>
                plPlayerController.setLongPressStatus(false));
  late final ImmediateTapGestureRecognizer _tapGestureRecognizer;
  late final DoubleTapGestureRecognizer _doubleTapGestureRecognizer;
  late final PlayerScaleGestureRecognizer _scaleGestureRecognizer;

  StreamSubscription<bool>? _danmakuListener;

  static const _kOffsetThreshold = 25.0;
  bool _isPositionAllowed(Offset offset) {
    if (offset.dx < _kOffsetThreshold ||
        offset.dy < _kOffsetThreshold ||
        offset.dx > maxWidth - _kOffsetThreshold ||
        offset.dy > maxHeight - _kOffsetThreshold) {
      return false;
    }
    return true;
  }

  /// 鼠标中键/右键全屏切换的挂起项：(进入全屏, 应用内全屏)。
  /// 在鼠标按下时启动原生全屏过渡会与本次点击重叠，窗口可能卡在半过渡状态
  /// 导致鼠标事件失效，因此延后到抬起后执行。
  (bool, bool)? _pendingFullScreenToggle;

  void _onPointerDown(PointerDownEvent event) {
    // PiP：按下期间不自动隐藏控制栏（setPipPointerDown 内部限定 PiP）
    plPlayerController.setPipPointerDown(event.buttons == kPrimaryButton);
    if (PlatformUtils.isDesktop) {
      final buttons = event.buttons;
      final isSecondaryBtn = buttons == kSecondaryMouseButton;
      if (isSecondaryBtn || buttons == kMiddleMouseButton) {
        _pendingFullScreenToggle = (!isFullScreen, isSecondaryBtn);
        return;
      }
    }

    final windowSettle = plPlayerController.isWithinWindowInputSettle();
    final controlsUnlock = !plPlayerController.controlsLock.value;
    if (PlatformUtils.isMobile) {
      _tapGestureRecognizer.addPointer(event);
      if (controlsUnlock) {
        if (!plPlayerController.isLive) {
          _doubleTapGestureRecognizer.addPointer(event);
          // 窗口状态刚变化时（输入稳定期内）不 arm 长按：这类 down 的 up 会被
          // 窗口状态切换吞掉，arm 后 500ms deadline 必然误触发（实测 3×）
          if (!windowSettle) {
            // 登记：窗口尺寸变化时按手势边界中止这次长按（取消 deadline 定时器）
            plPlayerController.registerSpeedRecognizer(longPressRecognizer);
            longPressRecognizer.addPointer(event);
          }
        }
        _scaleGestureRecognizer
          ..isPosAllowed = _isPositionAllowed(event.localPosition)
          ..addPointer(event);
      }
    } else if (controlsUnlock) {
      if (plPlayerController.isLive) {
        _doubleTapGestureRecognizer.addPointer(event);
      } else {
        _tapGestureRecognizer.addPointer(event);
        _doubleTapGestureRecognizer.addPointer(event);
        // 窗口状态刚变化时（输入稳定期内）不 arm 长按（同上）
        if (!windowSettle) {
          // 登记：窗口尺寸变化时按手势边界中止这次长按（取消 deadline 定时器）
          plPlayerController.registerSpeedRecognizer(longPressRecognizer);
          longPressRecognizer.addPointer(event);
        }
      }
      _scaleGestureRecognizer.addPointer(event);
    }
  }

  void _onPointerUp(PointerUpEvent event) {
    plPlayerController
      ..setPipPointerDown(false)
      ..notifySpeedPointerUpOrCancel();
    final pending = _pendingFullScreenToggle;
    if (pending == null || event.buttons != 0) {
      return;
    }
    _pendingFullScreenToggle = null;
    if (isFullScreen && plPlayerController.controlsLock.value) {
      plPlayerController
        ..controlsLock.value = false
        ..showControls.value = false;
    }
    plPlayerController.triggerFullScreen(
      status: pending.$1,
      inAppFullScreen: pending.$2,
    );
  }

  void _onPointerCancel(PointerCancelEvent event) {
    plPlayerController
      ..setPipPointerDown(false)
      ..notifySpeedPointerUpOrCancel();
    _pendingFullScreenToggle = null;
  }

  void _onPointerPanZoomUpdate(PointerPanZoomUpdateEvent event) {
    if (plPlayerController.controlsLock.value) return;
    if (_gestureType == null) {
      final pan = event.pan;
      if (pan.distanceSquared < 1) return;
      final dx = pan.dx.abs();
      final dy = pan.dy.abs();
      if (dx > 3 * dy) {
        _onHorizontalDragStart();
        _gestureType = .horizontal;
      } else if (dy > 3 * dx) {
        _gestureType = .right;
      }
      return;
    }

    if (_gestureType == .horizontal) {
      if (plPlayerController.isLive) return;

      _onHorizontalDragUpdate(event.localPanDelta.dx);
    } else if (_gestureType == .right) {
      if (!plPlayerController.enableSlideVolumeBrightness) {
        return;
      }

      final double level = maxHeight * 0.5;
      EasyThrottle.throttle(
        'setVolume',
        const Duration(milliseconds: 20),
        () {
          final double volume = clampDouble(
            plPlayerController.volume.value - event.localPanDelta.dy / level,
            0.0,
            plPlayerController.maxVolume,
          );
          plPlayerController.setVolume(volume);
        },
      );
    }
  }

  void _onPointerPanZoomEnd(PointerPanZoomEndEvent event) {
    if (_gestureType == .horizontal) {
      _onHorizontalDragEnd();
    }
    _gestureType = null;
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent) {
      final offset = -event.scrollDelta.dy / 4000;
      final volume = clampDouble(
        plPlayerController.volume.value + offset,
        0.0,
        plPlayerController.maxVolume,
      );
      plPlayerController.setVolume(volume);
    }
  }

  @override
  Widget build(BuildContext context) {
    maxWidth = widget.maxWidth;
    maxHeight = widget.maxHeight;
    final isFullScreen = this.isFullScreen;
    final primary = isFullScreen && colorScheme.isLight
        ? colorScheme.inversePrimary
        : colorScheme.primary;
    const TextStyle textStyle = TextStyle(
      color: Colors.white,
      fontSize: 12,
    );
    final isLive = plPlayerController.isLive;

    final child = Stack(
      fit: StackFit.passthrough,
      key: _playerKey,
      children: <Widget>[
        _videoWidget,

        if (widget.danmuWidget case final danmaku?)
          Positioned.fill(top: 4, child: danmaku),

        if (!isLive)
          Positioned.fill(
            child: IgnorePointer(
              ignoring: !plPlayerController.enableDragSubtitle,
              child: Obx(
                () => SubtitleView(
                  controller: videoController,
                  configuration: plPlayerController.subtitleConfig.value,
                  enableDragSubtitle: plPlayerController.enableDragSubtitle,
                  onUpdatePadding: plPlayerController.onUpdatePadding,
                ),
              ),
            ),
          ),

        if (plPlayerController.enableTapDm)
          Obx(
            () {
              if (!plPlayerController.enableShowDanmaku.value) {
                return const SizedBox.shrink();
              }
              final dmOffset = _dmOffset.value;
              if (dmOffset != null && _suspendedDm != null) {
                return _buildDmAction(_suspendedDm!, dmOffset);
              }
              return const SizedBox.shrink();
            },
          ),

        /// 长按倍速 toast
        if (!isLive)
          _playerUiScaled(
            IgnorePointer(
              ignoring: true,
              child: Align(
                alignment: Alignment.topCenter,
                child: FractionalTranslation(
                  translation: isFullScreen
                      ? const Offset(0.0, 1.2)
                      : const Offset(0.0, 0.8),
                  child: Obx(
                    () => AnimatedOpacity(
                      curve: Curves.easeInOut,
                      opacity: plPlayerController.longPressStatus.value
                          ? 1.0
                          : 0.0,
                      duration: MotionTokens.durationOf(
                        context,
                        MotionTokens.control,
                      ),
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: const BoxDecoration(
                          color: Color(0x88000000),
                          borderRadius: BorderRadius.all(Radius.circular(16)),
                        ),
                        child: Obx(
                          () => Text(
                            '${plPlayerController.enableAutoLongPressSpeed ? (plPlayerController.longPressStatus.value ? plPlayerController.lastPlaybackSpeed : plPlayerController.playbackSpeed) * 2 : plPlayerController.longPressSpeed}倍速中',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),

        /// 时间进度 toast
        if (!isLive)
          _playerUiScaled(
            IgnorePointer(
              ignoring: true,
              child: Align(
                alignment: Alignment.topCenter,
                child: FractionalTranslation(
                  translation: isFullScreen
                      ? const Offset(0.0, 1.2)
                      : const Offset(0.0, 0.8),
                  child: Obx(
                    () => AnimatedOpacity(
                      curve: Curves.easeInOut,
                      opacity:
                          plPlayerController.isSeeking.value &&
                              plPlayerController.hoverDx == null
                          ? 1.0
                          : 0.0,
                      duration: MotionTokens.durationOf(
                        context,
                        MotionTokens.control,
                      ),
                      child: Container(
                        decoration: const BoxDecoration(
                          color: Color(0x88000000),
                          borderRadius: BorderRadius.all(Radius.circular(64)),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        child: Row(
                          spacing: 2,
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Obx(
                              () => Text(
                                DurationUtils.formatDuration(
                                  plPlayerController.seekPosition.value,
                                ),
                                style: textStyle,
                              ),
                            ),
                            const Text('/', style: textStyle),
                            Obx(
                              () => Text(
                                DurationUtils.formatDuration(
                                  plPlayerController.duration.value,
                                ),
                                style: textStyle,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),

        /// 音量🔊 控制条展示
        _playerUiScaled(
          IgnorePointer(
            ignoring: true,
            child: Align(
              alignment: Alignment.center,
              child: Obx(
                () {
                  final volume = plPlayerController.volume.value;
                  return AnimatedOpacity(
                    curve: Curves.easeInOut,
                    opacity: plPlayerController.volumeIndicator.value
                        ? 1.0
                        : 0.0,
                    duration: const Duration(milliseconds: 150),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      decoration: const BoxDecoration(
                        color: Color(0x88000000),
                        borderRadius: BorderRadius.all(Radius.circular(64)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          Icon(
                            volume == 0.0
                                ? Icons.volume_off
                                : volume < 0.5
                                ? Icons.volume_down
                                : Icons.volume_up,
                            color: Colors.white,
                            size: 20.0,
                          ),
                          const SizedBox(width: 2.0),
                          Text(
                            '${(volume / plPlayerController.maxVolume * 100.0).round()}%',
                            style: const TextStyle(
                              fontSize: 13.0,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),

        /// 亮度🌞 控制条展示
        _playerUiScaled(
          IgnorePointer(
            ignoring: true,
            child: Align(
              alignment: Alignment.center,
              child: Obx(
                () => AnimatedOpacity(
                  curve: Curves.easeInOut,
                  opacity: _brightnessIndicator.value ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 150),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    decoration: const BoxDecoration(
                      color: Color(0x88000000),
                      borderRadius: BorderRadius.all(Radius.circular(64)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        Icon(
                          _brightnessValue.value < 1.0 / 3.0
                              ? Icons.brightness_low
                              : _brightnessValue.value < 2.0 / 3.0
                              ? Icons.brightness_medium
                              : Icons.brightness_high,
                          color: Colors.white,
                          size: 18.0,
                        ),
                        const SizedBox(width: 2.0),
                        Text(
                          '${(_brightnessValue.value * 100.0).round()}%',
                          style: const TextStyle(
                            fontSize: 13.0,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),

        // 头部、底部控制条
        Positioned.fill(
          top: -1,
          bottom: -1,
          child: _playerUiScaled(
            ClipRect(
              child: RepaintBoundary(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    AppBarAni(
                      isTop: true,
                      controller: _animationController,
                      isFullScreen: isFullScreen,
                      removeSafeArea: plPlayerController.removeSafeArea,
                      child: plPlayerController.isDesktopPip
                          ? GestureDetector(
                              behavior: HitTestBehavior.translucent,
                              onPanStart: (_) {
                                // PiP：拖动期间保持控制栏可见（结束时由窗口事件恢复计时）
                                plPlayerController.cancelAutoHide();
                                windowManager.startDragging();
                              },
                              child: widget.headerControl,
                            )
                          : widget.headerControl,
                    ),
                    AppBarAni(
                      isTop: false,
                      controller: _animationController,
                      isFullScreen: isFullScreen,
                      removeSafeArea: plPlayerController.removeSafeArea,
                      child:
                          widget.bottomControl ??
                          BottomControl(
                            maxWidth: maxWidth,
                            isFullScreen: isFullScreen,
                            animCtr: _animationController,
                            uiScale: _playerUiScale,
                            controller: plPlayerController,
                            videoDetailController: videoDetailController,
                            buildBottomControl: () => buildBottomControl(
                              videoDetailController,
                              maxWidth > maxHeight,
                            ),
                          ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),

        // Positioned(
        //   right: 25,
        //   top: 125,
        //   child: FilledButton.tonal(
        //     onPressed: () {
        //       transformationController.value = Matrix4.identity()
        //         ..translate(0.5, 0.5)
        //         ..scale(0.5)
        //         ..translate(-0.5, -0.5);

        //       showRestoreScaleBtn.value = true;
        //     },
        //     child: const Text('scale'),
        //   ),
        // ),
        _playerUiScaled(
          Obx(
            () =>
                showRestoreScaleBtn.value &&
                    plPlayerController.showControls.value
                ? Align(
                    alignment: Alignment.bottomCenter,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 95),
                      child: FilledButton.tonal(
                        style: FilledButton.styleFrom(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          backgroundColor: colorScheme.secondaryContainer
                              .withValues(alpha: 0.8),
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.all(15),
                          shape: const RoundedRectangleBorder(
                            borderRadius: BorderRadius.all(
                              Radius.circular(6),
                            ),
                          ),
                        ),
                        onPressed: () async {
                          showRestoreScaleBtn.value = false;
                          final animController = AnimationController(
                            vsync: this,
                            duration: const Duration(milliseconds: 255),
                          );
                          final anim = animController.drive(
                            Matrix4Tween(
                              begin: _transformationController.value,
                              end: Matrix4.identity(),
                            ).chain(CurveTween(curve: Curves.easeOut)),
                          );
                          void listener() {
                            _transformationController.value = anim.value;
                          }

                          animController.addListener(listener);
                          await animController.forward(from: 0);
                          animController
                            ..removeListener(listener)
                            ..dispose();
                        },
                        child: const Text('还原屏幕'),
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ),

        /// 进度条 live模式下禁用
        if (!isLive)
          Positioned(
            bottom: -2.2,
            left: 0,
            right: 0,
            child: _playerUiScaled(
              Obx(
                () {
                  final showControls = plPlayerController.showControls.value;
                  final bool offstage;
                  switch (plPlayerController.progressType) {
                    case .alwaysShow:
                      offstage = showControls;
                    case .alwaysHide:
                      if (!plPlayerController.isSeeking.value) {
                        return const SizedBox.shrink();
                      }
                      offstage = showControls;
                    case .onlyShowFullScreen:
                      offstage =
                          showControls ||
                          (!isFullScreen &&
                              !plPlayerController.isSeeking.value);
                    case .onlyHideFullScreen:
                      offstage =
                          showControls ||
                          (isFullScreen && !plPlayerController.isSeeking.value);
                  }
                  return Offstage(
                    offstage: offstage,
                    child: Stack(
                      clipBehavior: Clip.none,
                      alignment: Alignment.bottomCenter,
                      children: [
                        Obx(
                          () => ProgressBar(
                            progress: plPlayerController.progress,
                            buffered: plPlayerController.buffered.value,
                            total: plPlayerController.duration.value,
                            progressBarColor: PlayerColors.progressPlayed,
                            baseBarColor: PlayerColors.progressBase,
                            bufferedBarColor: PlayerColors.progressBuffered,
                            thumbColor: PlayerColors.thumb,
                            thumbGlowColor: PlayerColors.thumbGlow,
                            barHeight: 3.5,
                            thumbRadius: 2.5,
                          ),
                        ),
                        if (plPlayerController.enableBlock &&
                            videoDetailController
                                .segmentProgressList
                                .isNotEmpty)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0.75,
                            child: SegmentProgressBar(
                              segments:
                                  videoDetailController.segmentProgressList,
                            ),
                          ),
                        if (plPlayerController.showViewPoints &&
                            videoDetailController.viewPointList.isNotEmpty &&
                            videoDetailController.showVP.value)
                          Padding(
                            padding: const .only(bottom: 4.25),
                            child: ViewPointSegmentProgressBar(
                              segments: videoDetailController.viewPointList,
                              onSeek: PlatformUtils.isMobile
                                  ? (position) {
                                      if (!plPlayerController
                                          .controlsLock
                                          .value) {
                                        plPlayerController.seekTo(
                                          position,
                                          isSeek: false,
                                        );
                                      }
                                    }
                                  : null,
                            ),
                          ),
                        if (plPlayerController.showDmChart &&
                            videoDetailController.showDmTrendChart.value)
                          if (videoDetailController.dmTrend.value?.dataOrNull
                              case final list?)
                            buildDmChart(primary, list, videoDetailController),
                      ],
                    ),
                  );
                },
              ),
              Alignment.bottomCenter,
            ),
          ),

        if (!isLive && plPlayerController.showSeekPreview)
          buildSeekPreviewWidget(
            plPlayerController,
            maxWidth,
            maxHeight,
            () => mounted,
          ),

        if (isFullScreen || plPlayerController.isDesktopPip) ...[
          // 锁
          if (plPlayerController.showFsLockBtn)
            _playerUiScaled(
              ViewSafeArea(
                right: false,
                left: !plPlayerController.removeSafeArea,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FractionalTranslation(
                    translation: const Offset(1, -0.4),
                    child: Obx(
                      () => Offstage(
                        offstage: !plPlayerController.showControls.value,
                        child: DecoratedBox(
                          decoration: const BoxDecoration(
                            color: Color(0x45000000),
                            borderRadius: BorderRadius.all(Radius.circular(8)),
                          ),
                          child: Obx(() {
                            final controlsLock =
                                plPlayerController.controlsLock.value;
                            return ComBtn(
                              tooltip: controlsLock ? '解锁' : '锁定',
                              icon: controlsLock
                                  ? const Icon(
                                      FontAwesomeIcons.lock,
                                      size: 15,
                                      color: Colors.white,
                                    )
                                  : const Icon(
                                      FontAwesomeIcons.lockOpen,
                                      size: 15,
                                      color: Colors.white,
                                    ),
                              onTap: () => plPlayerController.onLockControl(
                                !controlsLock,
                              ),
                            );
                          }),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),

          // 截图
          if (plPlayerController.showFsScreenshotBtn)
            _playerUiScaled(
              ViewSafeArea(
                left: false,
                right: !plPlayerController.removeSafeArea,
                child: Obx(
                  () => Align(
                    alignment: Alignment.centerRight,
                    child: FractionalTranslation(
                      translation: const Offset(-1, -0.4),
                      child: Offstage(
                        offstage: !plPlayerController.showControls.value,
                        child: DecoratedBox(
                          decoration: const BoxDecoration(
                            color: Color(0x45000000),
                            borderRadius: BorderRadius.all(Radius.circular(8)),
                          ),
                          child: ComBtn(
                            tooltip: '截图',
                            icon: const Icon(
                              Icons.photo_camera,
                              size: 20,
                              color: Colors.white,
                            ),
                            onLongPress:
                                (Platform.isAndroid || kDebugMode) && !isLive
                                ? _screenshotWebp
                                : null,
                            onTap: plPlayerController.takeScreenshot,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],

        _playerUiScaled(
          Obx(() {
            if (plPlayerController.dataStatus.loading ||
                (plPlayerController.isBuffering.value &&
                    plPlayerController.playerStatus.isPlaying)) {
              return Center(
                child: GestureDetector(
                  onTap: plPlayerController.refreshPlayer,
                  child: Container(
                    padding: const EdgeInsets.all(20),
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [Colors.black26, Colors.transparent],
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Image.asset(
                          Assets.buffering,
                          height: 25,
                          cacheHeight: 25.cacheSize(context),
                          semanticLabel: "加载中",
                          color: Colors.white,
                        ),
                        if (plPlayerController.isBuffering.value)
                          Obx(() {
                            final buffered = plPlayerController.buffered.value;
                            if (buffered == 0) {
                              return const Text(
                                '加载中...',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                ),
                              );
                            }
                            return Text(
                              DurationUtils.formatDuration(buffered),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                              ),
                            );
                          }),
                      ],
                    ),
                  ),
                ),
              );
            } else {
              return const SizedBox.shrink();
            }
          }),
        ),

        /// 点击 快进/快退
        if (!isLive)
          Obx(() {
            final mountSeekBackwardButton =
                plPlayerController.mountSeekBackwardButton.value;
            final mountSeekForwardButton =
                plPlayerController.mountSeekForwardButton.value;
            return mountSeekBackwardButton || mountSeekForwardButton
                ? Positioned.fill(
                    child: Row(
                      children: [
                        if (mountSeekBackwardButton)
                          Expanded(
                            child: TweenAnimationBuilder<double>(
                              tween: Tween<double>(begin: 0.0, end: 1.0),
                              duration: MotionTokens.control,
                              curve: MotionTokens.enter,
                              builder: (context, value, child) => Opacity(
                                opacity: value,
                                child: child,
                              ),
                              child: BackwardSeekIndicator(
                                duration:
                                    plPlayerController.fastForBackwardDuration,
                                onSubmitted: (Duration value) {
                                  plPlayerController
                                    ..mountSeekBackwardButton.value = false
                                    ..onBackward(value);
                                },
                              ),
                            ),
                          ),
                        const Spacer(flex: 2),
                        if (mountSeekForwardButton)
                          Expanded(
                            child: TweenAnimationBuilder<double>(
                              tween: Tween<double>(begin: 0.0, end: 1.0),
                              duration: MotionTokens.control,
                              curve: MotionTokens.enter,
                              builder: (context, value, child) => Opacity(
                                opacity: value,
                                child: child,
                              ),
                              child: ForwardSeekIndicator(
                                duration:
                                    plPlayerController.fastForBackwardDuration,
                                onSubmitted: (Duration value) {
                                  plPlayerController
                                    ..mountSeekForwardButton.value = false
                                    ..onForward(value);
                                },
                              ),
                            ),
                          ),
                      ],
                    ),
                  )
                : const SizedBox.shrink();
          }),
      ],
    );
    if (PlatformUtils.isDesktop) {
      return Obx(
        () => MouseRegion(
          cursor: !plPlayerController.showControls.value && isFullScreen
              ? SystemMouseCursors.none
              : MouseCursor.defer,
          onEnter: (_) => plPlayerController.controls = true,
          onHover: (_) => plPlayerController.controls = true,
          onExit: (_) {
            plPlayerController.controls =
                plPlayerController.controlsPinned ||
                (widget.videoDetailController?.showSteinEdgeInfo.value ??
                    false);
            // 指针离开播放器区域：长按不可能继续，作废并幂等收尾，
            // 避免「指针移出窗口后才松开」导致的速度停留在长按倍速上
            plPlayerController.notifySpeedPointerExited();
          },
          child: child,
        ),
      );
    }
    return child;
  }

  Widget get _videoWidget {
    return Container(
      clipBehavior: .none,
      width: maxWidth,
      height: maxHeight,
      color: widget.fill,
      child: Obx(
        () => MouseInteractiveViewer(
          scaleEnabled: !plPlayerController.controlsLock.value,
          pointerSignalFallback: _onPointerSignal,
          onPointerPanZoomUpdate: _onPointerPanZoomUpdate,
          onPointerPanZoomEnd: _onPointerPanZoomEnd,
          onPointerDown: _onPointerDown,
          onPointerUp: _onPointerUp,
          onPointerCancel: _onPointerCancel,
          onPanStart: _onPanStart,
          onPanUpdate: _onPanUpdate,
          onPanEnd: _onPanEnd,
          onScaleUpdate: _onScaleUpdate,
          scaleGestureRecognizer: _scaleGestureRecognizer,
          panEnabled: false,
          minScale: plPlayerController.enableShrinkVideoSize ? 0.75 : 1,
          maxScale: 2.0,
          boundaryMargin: plPlayerController.enableShrinkVideoSize
              ? const .all(double.infinity)
              : .zero,
          panAxis: .aligned,
          transformationController: _transformationController,
          childKey: _videoKey,
          child: RepaintBoundary(
            key: _videoKey,
            child: Obx(
              () {
                final videoFit = plPlayerController.videoFit.value;
                // PiP：窗口可自由缩放 ⇒ 画面必须保持原始宽高比。
                // 仅把"会拉伸"的档位降级为 contain：fill 与强制比例档
                // （ratio_4x3 / ratio_16x9）；cover/none/scaleDown 等无损档位保留。
                final pipKeepRatio =
                    plPlayerController.isDesktopPip &&
                    (videoFit.boxFit == BoxFit.fill ||
                        videoFit.aspectRatio != null);
                final fit = pipKeepRatio ? BoxFit.contain : videoFit.boxFit;
                final aspectRatio = pipKeepRatio ? null : videoFit.aspectRatio;
                return Transform.flip(
                  flipX: plPlayerController.flipX.value,
                  flipY: plPlayerController.flipY.value,
                  child: FittedBox(
                    fit: fit,
                    alignment: widget.alignment,
                    child: SimpleVideo(
                      controller: plPlayerController.videoController!,
                      fill: widget.fill,
                      aspectRatio: aspectRatio,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _screenshotWebp() async {
    final videoInfo = videoDetailController.data;
    final ids = videoInfo.dash!.video!.availableVideoQualities;
    final video = videoDetailController.findVideoByQa(ids.min);

    String? url = video.baseUrl;
    if (url == null) return;
    VideoQuality qa = video.quality;

    final ctr = plPlayerController;
    final theme = Theme.of(context);
    final currentPos = ctr.positionInMilliseconds / 1000.0;
    final duration = ctr.durationInMilliseconds / 1000.0;
    final segment = Pair(first: currentPos, second: currentPos);
    final model = PostSegmentModel(
      segment: segment,
      category: SegmentType.sponsor,
      actionType: ActionType.skip,
    );
    final isPlay = ctr.playerStatus.isPlaying;
    if (isPlay) ctr.pause();

    WebpPreset preset = WebpPreset.def;

    final success =
        await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('动态截图'),
            content: Column(
              spacing: 12,
              mainAxisSize: MainAxisSize.min,
              children: [
                PostPanel.segmentWidget(
                  theme,
                  item: model,
                  currentPos: () => currentPos,
                  videoDuration: duration,
                ),
                PopupMenuText(
                  title: '选择画质',
                  value: () => qa.code,
                  onSelected: (value) {
                    final video = videoDetailController.findVideoByQa(value);
                    url = video.baseUrl;
                    qa = video.quality;
                    return false;
                  },
                  itemBuilder: (context) => videoInfo.supportFormats!
                      .map(
                        (i) => PopupMenuItem(
                          enabled: ids.contains(i.quality),
                          value: i.quality,
                          child: Text(i.newDesc ?? ''),
                        ),
                      )
                      .toList(),
                  getSelectTitle: (_) => qa.shortDesc,
                ),
                PopupMenuText(
                  title: 'webp预设',
                  value: () => preset,
                  onSelected: (value) {
                    preset = value;
                    return false;
                  },
                  itemBuilder: (context) => WebpPreset.values
                      .map((i) => PopupMenuItem(value: i, child: Text(i.name)))
                      .toList(),
                  getSelectTitle: (i) => '${i.name}(${i.desc})',
                ),
                Text(
                  '*转码使用CPU，速度可能慢于播放，请不要选择过长的时间段或过高画质',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: Get.back,
                child: Text(
                  '取消',
                  style: TextStyle(
                    color: theme.colorScheme.outline,
                  ),
                ),
              ),
              TextButton(
                onPressed: () {
                  if (segment.first < segment.second) {
                    Get.back(result: true);
                  }
                },
                child: const Text('确定'),
              ),
            ],
          ),
        ) ??
        false;
    if (!success) return;

    final progress = 0.0.obs;
    final name =
        '${ctr.cid}-${segment.first.toStringAsFixed(3)}_${segment.second.toStringAsFixed(3)}.webp';
    final file = '$tmpDirPath/$name';

    final mpv = MpvConvertWebp(
      url!,
      file,
      segment.first,
      segment.second,
      progress: progress,
      preset: preset,
    );
    final future = mpv.convert().whenComplete(
      () => SmartDialog.dismiss(status: SmartStatus.loading),
    );

    SmartDialog.showLoading(
      backType: SmartBackType.normal,
      builder: (_) => LoadingWidget(progress: progress, msg: '正在保存，可能需要较长时间'),
      onDismiss: () async {
        if (progress.value < 1.0) {
          mpv.dispose();
        }
        if (await future) {
          await ImageUtils.saveFileImg(
            filePath: file,
            fileName: name,
            needToast: true,
          );
        } else {
          SmartDialog.showToast('转码出现错误或已取消');
        }
        if (isPlay) ctr.play();
      },
    );
  }

  static const _overlaySpacing = 5.0;
  static const _actionItemWidth = 40.0;
  static const _actionItemHeight = 35.0 - _triangleHeight;

  DanmakuItem<DanmakuExtra>? _suspendedDm;
  late double dy = 0;
  late final Rxn<Offset> _dmOffset = Rxn<Offset>();

  void _removeDmAction() {
    if (_suspendedDm != null) {
      _suspendedDm?.suspend = false;
      _suspendedDm = null;
      _dmOffset.value = null;
    }
  }

  Widget _dmActionItem(
    Widget child, {
    required Future<void>? Function() onTap,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () async {
        await onTap();
        _removeDmAction();
      },
      child: SizedBox(
        width: _actionItemWidth,
        height: _actionItemHeight,
        child: Center(
          child: child,
        ),
      ),
    );
  }

  static final _timeRegExp = RegExp(r'(?:\d+[:：])?\d+[:：][0-5]?\d(?!\d)');

  int? _getValidOffset(String data) {
    if (_timeRegExp.firstMatch(data) case final timeStr?) {
      final offset = DurationUtils.parseDuration(timeStr.group(0));
      if (0 < offset &&
          offset * 1000 < videoDetailController.data.timeLength!) {
        return offset;
      }
    }
    return null;
  }

  Widget _buildDmAction(
    DanmakuItem<DanmakuExtra> item,
    Offset offset,
  ) {
    final dx = offset.dx;
    // fullscreen
    if (dx > maxWidth) {
      _removeDmAction();
      return const SizedBox.shrink();
    }

    final seekOffset = _getValidOffset(item.content.text);

    final overlayWidth = _actionItemWidth * (seekOffset == null ? 3 : 4);

    final top = dy + item.height + _triangleHeight + 2;

    final realLeft = dx + overlayWidth / 2;

    final left = realLeft.clamp(
      _overlaySpacing + overlayWidth,
      maxWidth - _overlaySpacing,
    );

    final right = maxWidth - left;
    final triangleOffset = realLeft - left;

    if (right > (maxWidth - item.xPosition)) {
      _removeDmAction();
      return const SizedBox.shrink();
    }

    final extra = item.content.extra;

    return Positioned(
      right: right,
      top: top,
      child: _DanmakuTip(
        offset: triangleOffset,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: switch (extra) {
            null => throw UnimplementedError(),
            VideoDanmaku() => [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  _dmActionItem(
                    extra.isLike
                        ? const Icon(
                            size: 20,
                            CustomIcons.player_dm_tip_like_solid,
                            color: Colors.white,
                          )
                        : const Icon(
                            size: 20,
                            CustomIcons.player_dm_tip_like,
                            color: Colors.white,
                          ),
                    onTap: () => HeaderControl.likeDanmaku(
                      extra,
                      plPlayerController.cid!,
                    ),
                  ),
                  if (extra.like > 0)
                    Positioned(
                      left: _actionItemWidth - 10.5,
                      top: 0,
                      child: Text(
                        extra.like.toString(),
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: Colors.white,
                        ),
                      ),
                    ),
                ],
              ),

              _dmActionItem(
                const Icon(
                  size: 19,
                  CustomIcons.player_dm_tip_copy,
                  color: Colors.white,
                ),
                onTap: () => Utils.copyText(item.content.text),
              ),
              if (item.content.selfSend)
                _dmActionItem(
                  const Icon(
                    size: 20,
                    CustomIcons.player_dm_tip_recall,
                    color: Colors.white,
                  ),
                  onTap: () => HeaderControl.deleteDanmaku(
                    extra.id,
                    plPlayerController.cid!,
                  ),
                )
              else
                _dmActionItem(
                  const Icon(
                    size: 20,
                    CustomIcons.player_dm_tip_back,
                    color: Colors.white,
                  ),
                  onTap: () => HeaderControl.reportDanmaku(
                    context,
                    extra: extra,
                    ctr: plPlayerController,
                  ),
                ),
              if (seekOffset != null)
                _dmActionItem(
                  const Icon(
                    size: 18,
                    Icons.gps_fixed_outlined,
                    color: Colors.white,
                  ),
                  onTap: () => plPlayerController.seekTo(
                    Duration(seconds: seekOffset),
                    isSeek: false,
                  ),
                ),
            ],
            LiveDanmaku() => [
              _dmActionItem(
                const Icon(
                  size: 20,
                  MdiIcons.accountOutline,
                  color: Colors.white,
                ),
                onTap: () => Get.toNamed('/member?mid=${extra.mid}'),
              ),
              _dmActionItem(
                const Icon(
                  size: 19,
                  CustomIcons.player_dm_tip_copy,
                  color: Colors.white,
                ),
                onTap: () => Utils.copyText(item.content.text),
              ),
              _dmActionItem(
                const Icon(
                  size: 20,
                  CustomIcons.player_dm_tip_back,
                  color: Colors.white,
                ),
                onTap: () => HeaderControl.reportLiveDanmaku(
                  context,
                  roomId: (widget.bottomControl as live_bottom.BottomControl)
                      .liveRoomCtr
                      .roomId,
                  msg: item.content.text,
                  extra: extra,
                ),
              ),
            ],
          },
        ),
      ),
    );
  }
}

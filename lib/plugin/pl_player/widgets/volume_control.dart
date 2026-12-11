import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/common_btn.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/player_colors.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// 桌面底部控制栏音量控件。
///
/// 图标与水平滑块始终作为右侧控制组的真实布局子项：
/// - 宽屏 / 普通窗口：图标 + 常驻滑块；
/// - 极窄窗口 / 桌面 PiP：仅图标，由调用方传入 `sliderWidth = 0`。
///
/// 左键、右键图标均为静音/取消静音；滑块拖动期间固定控制栏，避免自动隐藏。
class VolumeControl extends StatefulWidget {
  const VolumeControl({
    super.key,
    required this.plPlayerController,
    required this.width,
    required this.sliderWidth,
  });

  final PlPlayerController plPlayerController;

  /// 图标命中区宽度（视觉图标固定 18）。
  final double width;

  /// 滑块宽度；0 表示当前形态不显示滑块。
  final double sliderWidth;

  @override
  State<VolumeControl> createState() => _VolumeControlState();
}

class _VolumeControlState extends State<VolumeControl> {
  bool _hovering = false;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    // 旧版浮层可能注册过关闭回调；内联滑块不再需要。
    widget.plPlayerController.volumePanelCloser = null;
  }

  void _toggleMute() {
    widget.plPlayerController.toggleMute();
  }

  void _onChangeStart(double value) {
    _dragging = true;
    widget.plPlayerController.volumePanelShowing = true;
    setState(() {});
  }

  void _onChangeEnd(double value) {
    _dragging = false;
    widget.plPlayerController.volumePanelShowing = false;
    setState(() {});
  }

  void _setHovering(bool value) {
    if (_hovering == value) return;
    setState(() => _hovering = value);
  }

  @override
  void dispose() {
    widget.plPlayerController.volumePanelShowing = false;
    widget.plPlayerController.volumePanelCloser = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ctr = widget.plPlayerController;
    final emphasized = _hovering || _dragging;
    final activeColor = emphasized
        ? PlayerColors.icon
        : PlayerColors.secondaryText;
    final thumbColor = emphasized
        ? PlayerColors.thumb
        : PlayerColors.secondaryText;

    return MouseRegion(
      onEnter: (_) => _setHovering(true),
      onExit: (_) => _setHovering(false),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Obx(() {
            final volume = ctr.volume.value;
            return ComBtn(
              width: widget.width,
              height: 30,
              tooltip: volume <= 0 ? '取消静音' : '静音',
              icon: Icon(
                volume <= 0
                    ? Icons.volume_off
                    : volume / ctr.maxVolume < 0.5
                    ? Icons.volume_down
                    : Icons.volume_up,
                size: 18,
                color: PlayerColors.icon,
              ),
              onTap: _toggleMute,
              onSecondaryTap: _toggleMute,
            );
          }),
          if (widget.sliderWidth > 0) ...[
            const SizedBox(width: 8),
            SizedBox(
              width: widget.sliderWidth,
              height: 30,
              child: SliderTheme(
                data: SliderThemeData(
                  trackHeight: 3,
                  activeTrackColor: activeColor,
                  inactiveTrackColor: PlayerColors.progressBase,
                  thumbColor: thumbColor,
                  overlayColor: PlayerColors.hover,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 4.5,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 10,
                  ),
                ),
                child: Obx(() {
                  final volume = ctr.volume.value
                      .clamp(0.0, ctr.maxVolume)
                      .toDouble();
                  return Slider(
                    padding: EdgeInsets.zero,
                    value: volume,
                    min: 0.0,
                    max: ctr.maxVolume,
                    onChangeStart: _onChangeStart,
                    onChanged: ctr.setVolume,
                    onChangeEnd: _onChangeEnd,
                  );
                }),
              ),
            ),
            const SizedBox(width: 12),
          ],
        ],
      ),
    );
  }
}

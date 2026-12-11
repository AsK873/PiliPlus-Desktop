import 'package:PiliPlus/common/widgets/image_viewer/desktop_image_preview.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('comment preview image size keeps aspect and fits viewport', () {
    final landscape = desktopPreviewImageSize(
      viewportWidth: 1200,
      viewportHeight: 800,
      aspectRatio: 16 / 9,
    );
    expect(landscape.width / landscape.height, closeTo(16 / 9, 1e-6));
    expect(landscape.width, lessThanOrEqualTo(1200 - 24 * 2));
    expect(landscape.height, lessThanOrEqualTo(800 - 24 * 2));
    expect(
      landscape.width * landscape.height,
      closeTo(1200 * 800 * 0.5, 1),
    );

    final portrait = desktopPreviewImageSize(
      viewportWidth: 1200,
      viewportHeight: 800,
      aspectRatio: 9 / 16,
    );
    expect(portrait.width / portrait.height, closeTo(9 / 16, 1e-6));
    expect(portrait.height, lessThanOrEqualTo(800 - 24 * 2));
  });

  test('comment preview wheel maps to page by default and zoom with Ctrl', () {
    expect(
      desktopPreviewWheelAction(false),
      DesktopPreviewWheelAction.page,
    );
    expect(
      desktopPreviewWheelAction(true),
      DesktopPreviewWheelAction.zoom,
    );
  });

  test('double tap target is 100% only when Fit is below 100%', () {
    expect(desktopPreviewDoubleTapScale(0.4), 1.0);
    expect(desktopPreviewDoubleTapScale(0.99), 1.0);
    expect(desktopPreviewDoubleTapScale(1.0), 1.0);
    expect(desktopPreviewDoubleTapScale(1.25), 1.25);
  });

  test('comment preview translation clamps/centers at image bounds', () {
    final landscape = desktopPreviewClampTranslation(
      displayWidth: 500,
      displayHeight: 500,
      imageWidth: 1000,
      imageHeight: 300,
      scale: 1,
      dx: 200,
      dy: 999,
    );
    expect(landscape.dx, 0);
    expect(landscape.dy, (500 - 300) / 2);

    final centered = desktopPreviewClampTranslation(
      displayWidth: 500,
      displayHeight: 500,
      imageWidth: 300,
      imageHeight: 300,
      scale: 1,
      dx: 10,
      dy: -10,
    );
    expect(centered.dx, 100);
    expect(centered.dy, 100);
  });

  test('comment preview initial scale fits width and caps at 100%', () {
    expect(
      desktopPreviewInitialScale(displayWidth: 500, imageWidth: 1000),
      0.5,
    );
    expect(
      desktopPreviewInitialScale(displayWidth: 1000, imageWidth: 500),
      1.0,
    );
    expect(
      desktopPreviewInitialScale(displayWidth: 500, imageWidth: 500),
      1.0,
    );
  });

  test('comment preview min allows fit/initial/100%', () {
    expect(desktopPreviewMinScale(0.65, 0.65), 0.65);
    expect(desktopPreviewMinScale(0.20, 0.65), 0.20);
    expect(desktopPreviewMinScale(1.20, 1.0), 1.0);
    expect(desktopPreviewClampZoom(0.5, minScale: 1.0), 1.0);
    expect(desktopPreviewClampZoom(1.0, minScale: 0.65), 1.0);
  });

  test('comment preview zoom clamps to dynamic fit minimum and 1000%', () {
    // 初始适应窗口 65% 时，最小缩放为 65%，不能回到 10%。
    expect(desktopPreviewClampZoom(0.30, minScale: 0.65), 0.65);
    expect(desktopPreviewClampZoom(0.65, minScale: 0.65), 0.65);
    expect(desktopPreviewClampZoom(1, minScale: 0.65), 1);
    expect(desktopPreviewClampZoom(10, minScale: 0.65), 10);
    expect(desktopPreviewClampZoom(20, minScale: 0.65), 10);
  });
}

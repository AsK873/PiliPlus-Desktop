import 'dart:io';
import 'dart:math' as math;

import 'package:PiliPlus/common/widgets/image_viewer/desktop_image_preview.dart';
import 'package:PiliPlus/models/user/info.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('piliplus_preview_test');
    Hive.init(tempDir.path);
    GStorage.regAdapter();
    GStorage.userInfo = await Hive.openBox<UserInfoData>('userInfo');
    GStorage.historyWord = await Hive.openBox('historyWord');
    GStorage.localCache = await Hive.openBox('localCache');
    GStorage.setting = await Hive.openBox('setting');
    GStorage.video = await Hive.openBox('video');
    GStorage.watchProgress = await Hive.openBox<int>('watchProgress');
  });

  const images = [
    DesktopPreviewImage(
      url: 'https://example.invalid/a.png',
      width: 1000,
      height: 1000,
    ),
    DesktopPreviewImage(
      url: 'https://example.invalid/b.png',
      width: 1000,
      height: 1000,
    ),
  ];

  Future<void> pumpPreview(
    WidgetTester tester, {
    ValueChanged<int>? onPageChanged,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: DesktopImagePreviewView(
          images: images,
          initialIndex: 0,
          onPageChanged: onPageChanged,
          onDismiss: () {},
          animateEntrance: false,
        ),
      ),
    );
    await tester.pump();
  }

  InteractiveViewer viewer(WidgetTester tester) =>
      tester.widget<InteractiveViewer>(find.byType(InteractiveViewer));

  double scaleOf(WidgetTester tester) =>
      viewer(tester).transformationController!.value.getMaxScaleOnAxis();

  testWidgets('desktop preview starts Fit and normal wheel pages once', (
    tester,
  ) async {
    var pages = 0;
    await pumpPreview(tester, onPageChanged: (_) => pages++);
    final display = tester.getSize(find.byType(InteractiveViewer));
    expect(scaleOf(tester), closeTo(display.width / 1000, 1e-4));

    tester.binding.handlePointerEvent(
      PointerScrollEvent(
        position: tester.getCenter(find.byType(InteractiveViewer)),
        scrollDelta: const Offset(0, 20),
        kind: PointerDeviceKind.mouse,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(pages, 1);

    await tester.pump();
    expect(scaleOf(tester), closeTo(display.width / 1000, 1e-4));

    tester.binding.handlePointerEvent(
      PointerScrollEvent(
        position: tester.getCenter(find.byType(InteractiveViewer)),
        scrollDelta: const Offset(0, -20),
        kind: PointerDeviceKind.mouse,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(pages, 2);
    expect(scaleOf(tester), closeTo(display.width / 1000, 1e-4));
  });

  testWidgets('desktop preview Ctrl wheel zooms and does not page', (tester) async {
    var pages = 0;
    await pumpPreview(tester, onPageChanged: (_) => pages++);
    final before = scaleOf(tester);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    tester.binding.handlePointerEvent(
      PointerScrollEvent(
        position: tester.getCenter(find.byType(InteractiveViewer)),
        scrollDelta: const Offset(0, -20),
        kind: PointerDeviceKind.mouse,
      ),
    );
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);

    expect(pages, 0);
    final after = scaleOf(tester);
    expect(after, greaterThan(before));
    expect(after / before, closeTo(math.exp(20 / 200), 1e-4));
  });

  testWidgets('desktop preview resets to Fit after viewport resize', (tester) async {
    await pumpPreview(tester);
    await tester.binding.setSurfaceSize(const Size(1000, 800));
    await tester.pump();
    final display = tester.getSize(find.byType(InteractiveViewer));
    expect(scaleOf(tester), closeTo(display.width / 1000, 1e-4));
  });

  testWidgets('desktop preview double tap is pointer-centered and restores Fit', (
    tester,
  ) async {
    await pumpPreview(tester);
    final finder = find.byType(InteractiveViewer);
    final local = const Offset(20, 20);
    final target = tester.getTopLeft(finder) + local;
    final controller = viewer(tester).transformationController!;
    final before = controller.value;

    await tester.tapAt(target);
    await tester.pump(const Duration(milliseconds: 40));
    await tester.tapAt(target);
    await tester.pump(const Duration(milliseconds: 300));

    final after = controller.value;
    final sceneBefore = MatrixUtils.transformPoint(
      Matrix4.inverted(before),
      local,
    );
    final sceneAfter = MatrixUtils.transformPoint(
      Matrix4.inverted(after),
      local,
    );
    expect(sceneAfter.dx, closeTo(sceneBefore.dx, 0.5));
    expect(sceneAfter.dy, closeTo(sceneBefore.dy, 0.5));

    await tester.tapAt(target);
    await tester.pump(const Duration(milliseconds: 40));
    await tester.tapAt(target);
    await tester.pump(const Duration(milliseconds: 300));
    final display = tester.getSize(finder);
    expect(scaleOf(tester), closeTo(display.width / 1000, 1e-4));
  });

  testWidgets('desktop preview edge double tap keeps scene point bounded', (
    tester,
  ) async {
    await pumpPreview(tester);
    final finder = find.byType(InteractiveViewer);
    final local = const Offset(2, 2);
    final target = tester.getTopLeft(finder) + local;
    final controller = viewer(tester).transformationController!;
    final before = controller.value;

    await tester.tapAt(target);
    await tester.pump(const Duration(milliseconds: 40));
    await tester.tapAt(target);
    await tester.pump(const Duration(milliseconds: 300));

    final after = controller.value;
    final sceneBefore = MatrixUtils.transformPoint(
      Matrix4.inverted(before),
      local,
    );
    final sceneAfter = MatrixUtils.transformPoint(
      Matrix4.inverted(after),
      local,
    );
    expect(sceneAfter.dx, closeTo(sceneBefore.dx, 72));
    expect(sceneAfter.dy, closeTo(sceneBefore.dy, 72));
    final translation = after.getTranslation();
    expect(translation.x, lessThanOrEqualTo(0));
    expect(translation.y, lessThanOrEqualTo(0));
  });

  testWidgets('desktop preview small image is upscaled to strict Fit', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: DesktopImagePreviewView(
          images: const [
            DesktopPreviewImage(
              url: 'https://example.invalid/small.png',
              width: 100,
              height: 100,
            ),
          ],
          onDismiss: () {},
          animateEntrance: false,
        ),
      ),
    );
    await tester.pump();
    final display = tester.getSize(find.byType(InteractiveViewer));
    expect(scaleOf(tester), closeTo(display.width / 100, 1e-4));
    expect(scaleOf(tester), greaterThan(1.0));
  });

  testWidgets('desktop preview zoomed normal wheel still pages to Fit', (
    tester,
  ) async {
    var pages = 0;
    await pumpPreview(tester, onPageChanged: (_) => pages++);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    tester.binding.handlePointerEvent(
      PointerScrollEvent(
        position: tester.getCenter(find.byType(InteractiveViewer)),
        scrollDelta: const Offset(0, -20),
        kind: PointerDeviceKind.mouse,
      ),
    );
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);

    tester.binding.handlePointerEvent(
      PointerScrollEvent(
        position: tester.getCenter(find.byType(InteractiveViewer)),
        scrollDelta: const Offset(0, 20),
        kind: PointerDeviceKind.mouse,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(pages, 1);
    final display = tester.getSize(find.byType(InteractiveViewer));
    expect(scaleOf(tester), closeTo(display.width / 1000, 1e-4));
  });
}

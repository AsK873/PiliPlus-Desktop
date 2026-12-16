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

InteractiveViewer _viewer(WidgetTester tester) =>
    tester.widget<InteractiveViewer>(find.byType(InteractiveViewer));

double _scaleOf(WidgetTester tester) {
  return _viewer(
    tester,
  ).transformationController!.value.getMaxScaleOnAxis();
}

({double x, double y}) _translationOf(WidgetTester tester) {
  final translation = _viewer(
    tester,
  ).transformationController!.value.getTranslation();
  return (x: translation.x, y: translation.y);
}

Future<void> _pumpPreview(
  WidgetTester tester, {
  required List<DesktopPreviewImage> images,
  int initialIndex = 0,
  ValueChanged<int>? onPageChanged,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: DesktopImagePreviewView(
        images: images,
        initialIndex: initialIndex,
        onPageChanged: onPageChanged,
        onDismiss: () {},
        animateEntrance: false,
      ),
    ),
  );
  await tester.pump();
}

Future<void> _doubleTapAt(WidgetTester tester, Offset target) async {
  await tester.tapAt(target);
  await tester.pump(const Duration(milliseconds: 40));
  await tester.tapAt(target);
  await tester.pump(const Duration(milliseconds: 300));
}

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

  tearDownAll(() async {
    await Hive.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  testWidgets('empty desktop preview does not create an active session', (
    tester,
  ) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) {
            context = ctx;
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    final session = showDesktopImagePreview(
      context,
      images: const <DesktopPreviewImage>[],
      initialIndex: 99,
    );

    expect(session.isOpen, isFalse);
    session.close();
  });

  test('long image detection uses height / width >= 2.0', () {
    expect(desktopPreviewIsLongImage(width: 1000, height: 1990), isFalse);
    expect(desktopPreviewIsLongImage(width: 1000, height: 2000), isTrue);
    expect(desktopPreviewIsLongImage(width: 1000, height: 2500), isTrue);

    expect(desktopPreviewIsLongImage(width: 0, height: 2000), isFalse);
    expect(desktopPreviewIsLongImage(width: -1, height: 2000), isFalse);
    expect(desktopPreviewIsLongImage(width: 1000, height: 0), isFalse);
    expect(desktopPreviewIsLongImage(width: 1000, height: -1), isFalse);
    expect(
      desktopPreviewIsLongImage(width: double.nan, height: 2000),
      isFalse,
    );
    expect(
      desktopPreviewIsLongImage(width: 1000, height: double.infinity),
      isFalse,
    );
  });

  test('long image initial scale fits width and caps at 100%', () {
    expect(
      desktopPreviewInitialScale(displayWidth: 752, imageWidth: 1000),
      closeTo(0.752, 1e-9),
    );
    expect(
      desktopPreviewInitialScale(displayWidth: 752, imageWidth: 400),
      1.0,
    );
  });

  test('long image translation allows full vertical range and clamps edges', () {
    final top = desktopPreviewClampTranslation(
      displayWidth: 752,
      displayHeight: 460,
      imageWidth: 1000,
      imageHeight: 2500,
      scale: 0.752,
      dx: 0,
      dy: 100,
    );
    expect(top.dy, 0);

    final bottom = desktopPreviewClampTranslation(
      displayWidth: 752,
      displayHeight: 460,
      imageWidth: 1000,
      imageHeight: 2500,
      scale: 0.752,
      dx: 0,
      dy: -5000,
    );
    expect(bottom.dy, closeTo(460 - 2500 * 0.752, 1e-6));
    expect(bottom.dx, 0);
  });

  testWidgets(
    'normal images keep strict Fit (landscape, portrait, ultra-wide, 1.99)',
    (tester) async {
      const images = [
        DesktopPreviewImage(
          url: 'test://landscape',
          displayUrl: '',
          width: 1600,
          height: 900,
        ),
        DesktopPreviewImage(
          url: 'test://portrait',
          displayUrl: '',
          width: 900,
          height: 1600,
        ),
        DesktopPreviewImage(
          url: 'test://wide',
          displayUrl: '',
          width: 3000,
          height: 500,
        ),
        DesktopPreviewImage(
          url: 'test://borderline',
          displayUrl: '',
          width: 1000,
          height: 1990,
        ),
      ];

      for (final image in images) {
        await _pumpPreview(tester, images: [image]);
        final display = tester.getSize(find.byType(InteractiveViewer));
        final width = image.width!.toDouble();
        final height = image.height!.toDouble();
        final fit = math.min(display.width / width, display.height / height);
        expect(
          _scaleOf(tester),
          closeTo(fit, 1e-4),
          reason: '${image.width}x${image.height}',
        );
        final translation = _translationOf(tester);
        expect(
          translation.x,
          closeTo((display.width - width * fit) / 2, 1e-4),
          reason: '${image.width}x${image.height} x',
        );
        expect(
          translation.y,
          closeTo((display.height - height * fit) / 2, 1e-4),
          reason: '${image.width}x${image.height} y',
        );
        expect(_viewer(tester).panEnabled, isFalse);
      }
    },
  );

  testWidgets('long image initial scale uses width and starts at top', (
    tester,
  ) async {
    const image = DesktopPreviewImage(
      url: 'test://long',
      displayUrl: '',
      width: 1000,
      height: 2000,
    );
    await _pumpPreview(tester, images: [image]);
    final display = tester.getSize(find.byType(InteractiveViewer));
    final fit = math.min(display.width / 1000, display.height / 2000);
    final expectedScale = math.min(1.0, display.width / 1000);

    expect(_scaleOf(tester), closeTo(expectedScale, 1e-4));
    expect(_scaleOf(tester), greaterThan(fit));
    final translation = _translationOf(tester);
    expect(
      translation.x,
      closeTo((display.width - 1000 * expectedScale) / 2, 1e-4),
    );
    expect(translation.y, closeTo(0, 1e-4));
    expect(_viewer(tester).panEnabled, isTrue);
  });

  testWidgets('long image width cap stays at 100% and keeps top alignment', (
    tester,
  ) async {
    const image = DesktopPreviewImage(
      url: 'test://capped-long',
      displayUrl: '',
      width: 400,
      height: 1000,
    );
    await _pumpPreview(tester, images: [image]);
    final display = tester.getSize(find.byType(InteractiveViewer));
    final fit = math.min(display.width / 400, display.height / 1000);

    expect(_scaleOf(tester), closeTo(1.0, 1e-4));
    expect(_scaleOf(tester), greaterThan(fit));
    final translation = _translationOf(tester);
    expect(translation.x, closeTo((display.width - 400) / 2, 1e-4));
    expect(translation.y, closeTo(0, 1e-4));
    expect(_viewer(tester).panEnabled, isTrue);
  });

  testWidgets('long image vertical drag reaches bottom and clamps edges', (
    tester,
  ) async {
    const image = DesktopPreviewImage(
      url: 'test://tall',
      displayUrl: '',
      width: 1000,
      height: 2500,
    );
    await _pumpPreview(tester, images: [image]);
    final finder = find.byType(InteractiveViewer);
    final display = tester.getSize(finder);
    final scale = _scaleOf(tester);
    final minY = display.height - 2500 * scale;

    await tester.drag(finder, const Offset(0, -5000));
    await tester.pump();
    expect(_translationOf(tester).y, closeTo(minY, 0.5));

    await tester.drag(finder, const Offset(0, 5000));
    await tester.pump();
    expect(_translationOf(tester).y, closeTo(0, 0.5));
    // 清掉拖拽触发的双击识别器计时器，避免测试结束时仍有 FakeTimer。
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('long image double tap toggles initial width fit and 100%', (
    tester,
  ) async {
    const image = DesktopPreviewImage(
      url: 'test://double-tap-long',
      displayUrl: '',
      width: 1000,
      height: 2000,
    );
    await _pumpPreview(tester, images: [image]);
    final finder = find.byType(InteractiveViewer);
    final display = tester.getSize(finder);
    final initialScale = math.min(1.0, display.width / 1000);
    expect(_scaleOf(tester), closeTo(initialScale, 1e-4));

    final target = tester.getTopLeft(finder) + const Offset(40, 40);
    await _doubleTapAt(tester, target);
    expect(_scaleOf(tester), closeTo(1.0, 1e-4));

    await _doubleTapAt(tester, target);
    expect(_scaleOf(tester), closeTo(initialScale, 1e-4));
    expect(_translationOf(tester).y, closeTo(0, 1e-4));
  });

  testWidgets('long image Fit button restores strict Fit', (tester) async {
    const image = DesktopPreviewImage(
      url: 'test://fit-long',
      displayUrl: '',
      width: 1000,
      height: 2000,
    );
    await _pumpPreview(tester, images: [image]);
    final display = tester.getSize(find.byType(InteractiveViewer));
    final fit = math.min(display.width / 1000, display.height / 2000);
    expect(_scaleOf(tester), greaterThan(fit));

    await tester.tap(find.byTooltip('适应窗口'));
    await tester.pump();

    expect(_scaleOf(tester), closeTo(fit, 1e-4));
    final translation = _translationOf(tester);
    expect(
      translation.x,
      closeTo((display.width - 1000 * fit) / 2, 1e-4),
    );
    expect(
      translation.y,
      closeTo((display.height - 2000 * fit) / 2, 1e-4),
    );
    expect(_viewer(tester).panEnabled, isFalse);
  });

  testWidgets('long image viewport resize recalculates and resets initial', (
    tester,
  ) async {
    addTearDown(() async {
      await tester.binding.setSurfaceSize(null);
    });
    const image = DesktopPreviewImage(
      url: 'test://resize-long',
      displayUrl: '',
      width: 1000,
      height: 2000,
    );
    await _pumpPreview(tester, images: [image]);
    final oldDisplay = tester.getSize(find.byType(InteractiveViewer));
    final oldScale = math.min(1.0, oldDisplay.width / 1000);
    expect(_scaleOf(tester), closeTo(oldScale, 1e-4));

    await tester.binding.setSurfaceSize(const Size(1000, 800));
    await tester.pump();

    final display = tester.getSize(find.byType(InteractiveViewer));
    final expectedScale = math.min(1.0, display.width / 1000);
    expect(display.width, greaterThan(oldDisplay.width));
    expect(_scaleOf(tester), closeTo(expectedScale, 1e-4));
    expect(_scaleOf(tester), greaterThan(oldScale));
    expect(_translationOf(tester).y, closeTo(0, 1e-4));
  });

  testWidgets('long image wheel still zooms with Ctrl and pages without Ctrl', (
    tester,
  ) async {
    var pages = 0;
    const images = [
      DesktopPreviewImage(
        url: 'test://wheel-1',
        displayUrl: '',
        width: 1000,
        height: 2000,
      ),
      DesktopPreviewImage(
        url: 'test://wheel-2',
        displayUrl: '',
        width: 1000,
        height: 2000,
      ),
    ];
    await _pumpPreview(
      tester,
      images: images,
      onPageChanged: (_) => pages++,
    );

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

    final beforeZoom = _scaleOf(tester);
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

    expect(pages, 1);
    expect(
      _scaleOf(tester),
      closeTo(beforeZoom * math.exp(20 / 200), 1e-4),
    );
  });
}

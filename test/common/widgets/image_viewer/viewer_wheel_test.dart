import 'dart:io';

import 'package:PiliPlus/common/widgets/gesture/image_horizontal_drag_gesture_recognizer.dart';
import 'package:PiliPlus/common/widgets/image_viewer/viewer.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('piliplus_viewer_test');
    Hive.init(tempDir.path);
    GStorage.setting = await Hive.openBox('setting');
  });

  tearDownAll(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  testWidgets('viewer wheel pages and Ctrl wheel zooms without paging', (
    tester,
  ) async {
    var pageCalls = 0;
    final doubleTap = DoubleTapGestureRecognizer();
    final horizontalDrag = ImageHorizontalDragGestureRecognizer();
    addTearDown(doubleTap.dispose);
    addTearDown(horizontalDrag.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 200,
          height: 200,
          child: Viewer(
            minScale: 1,
            maxScale: 8,
            containerSize: const Size(200, 200),
            childSize: const Size(200, 200),
            onDragStart: null,
            onDragUpdate: null,
            onDragEnd: null,
            doubleTapGestureRecognizer: doubleTap,
            horizontalDragGestureRecognizer: horizontalDrag,
            onChangePage: (offset) => pageCalls += offset,
            child: const ColoredBox(color: Colors.black),
          ),
        ),
      ),
    );

    tester.binding.handlePointerEvent(
      PointerScrollEvent(
        position: const Offset(100, 100),
        scrollDelta: const Offset(0, -20),
        kind: PointerDeviceKind.mouse,
      ),
    );
    await tester.pump();
    expect(pageCalls, -1);

    tester.binding.handlePointerEvent(
      PointerScrollEvent(
        position: const Offset(100, 100),
        scrollDelta: const Offset(0, 20),
        kind: PointerDeviceKind.mouse,
      ),
    );
    await tester.pump();
    expect(pageCalls, 0);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    tester.binding.handlePointerEvent(
      PointerScrollEvent(
        position: const Offset(100, 100),
        scrollDelta: const Offset(0, -20),
        kind: PointerDeviceKind.mouse,
      ),
    );
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(pageCalls, 0);
  });
}

import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/pages/danmaku/danmaku_model.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:media_kit/media_kit.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// Minimal controllable [Player] for playback-speed concurrency tests.
class FakePlayer implements Player {
  final PlayerState _state = PlayerState();
  final List<_FakeRateOperation> _pendingRates = [];
  final List<double> setRateCalls = [];
  int _activeSetRateCount = 0;
  int maxActiveSetRateCount = 0;
  int disposeCalls = 0;
  Completer<void>? disposeCompleter;

  @override
  PlayerState get state => _state;

  @override
  Future<void> setRate(double rate, {bool synchronized = true}) {
    setRateCalls.add(rate);
    _activeSetRateCount++;
    if (_activeSetRateCount > maxActiveSetRateCount) {
      maxActiveSetRateCount = _activeSetRateCount;
    }
    final operation = _FakeRateOperation(rate);
    _pendingRates.add(operation);
    return operation.completer.future.whenComplete(() {
      _activeSetRateCount--;
    });
  }

  @override
  Future<void> dispose() {
    disposeCalls++;
    return disposeCompleter?.future ?? Future.value();
  }

  int get activeSetRateCount => _activeSetRateCount;

  bool get hasPendingSetRate => _pendingRates.isNotEmpty;

  int get pendingSetRateCount => _pendingRates.length;

  bool get hasPendingDispose =>
      disposeCompleter != null && !disposeCompleter!.isCompleted;

  void completeNextSetRate() {
    final operation = _pendingRates.removeAt(0);
    _state.rate = operation.rate;
    operation.completer.complete();
  }

  void failNextSetRate(Object error, [StackTrace? stackTrace]) {
    final operation = _pendingRates.removeAt(0);
    operation.completer.completeError(error, stackTrace);
  }

  void completeDispose() {
    disposeCompleter?.complete();
  }

  void resetRateMetrics() {
    setRateCalls.clear();
    maxActiveSetRateCount = 0;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw UnimplementedError(
      'Unexpected Player member: ${invocation.memberName}',
    );
  }
}

class _FakeRateOperation {
  _FakeRateOperation(this.rate);

  final double rate;
  final Completer<void> completer = Completer<void>();
}

DanmakuController<DanmakuExtra> _createDanmakuController(
  DanmakuOption initial,
) {
  var option = initial;
  return DanmakuController<DanmakuExtra>(
    addDanmaku: (_) => true,
    updateOption: (value) => option = value,
    pause: () {},
    resume: () {},
    clear: () {},
    getOption: () => option,
    isRunning: () => false,
    findDanmaku: (_) => const [],
    findSingleDanmaku: (_) => null,
    getTrackCount: () => 0,
    scrollDanmaku: const [],
    staticDanmaku: const [],
    specialDanmaku: const [],
  );
}

Future<void> _pump() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

Future<void> _attachAndSetInitialSpeed(
  PlPlayerController controller,
  FakePlayer player, {
  double speed = 1.0,
}) async {
  controller.debugSetVideoPlayerController(player);
  final future = controller.setPlaybackSpeed(speed);
  expect(player.setRateCalls, [speed]);
  player.completeNextSetRate();
  await future;
  expect(controller.playbackSpeed, speed);
  expect(controller.debugDesiredPlaybackSpeed, speed);
  expect(controller.debugEnginePlaybackSpeed, speed);
  expect(controller.debugSpeedDrainActive, isFalse);
  player.resetRateMetrics();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
    wakelockPlusPlatformInstance = WakelockPlusWindowsPlugin();

    tempDir = await Directory.systemTemp.createTemp('piliplus_speed_test_');
    Hive.init(tempDir.path);
    GStorage.localCache = await Hive.openBox('localCache');
    GStorage.setting = await Hive.openBox('setting');
    GStorage.video = await Hive.openBox('video');
    await GStorage.setting.put(SettingBoxKey.horizontalScreen, false);
    await GStorage.setting.put(SettingBoxKey.removeSafeArea, false);
  });

  tearDownAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    await Hive.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  late PlPlayerController controller;

  setUp(() {
    controller = PlPlayerController.getInstance();
  });

  tearDown(() {
    if (identical(PlPlayerController.instance, controller)) {
      controller.dispose();
    }
  });

  test('T01 long press restore while 2x setRate is pending', () async {
    final fake = FakePlayer();
    await _attachAndSetInitialSpeed(controller, fake);
    controller
      ..playerStatus = PlayerStatus.playing
      ..enableAutoLongPressSpeed = true;

    final longPressFuture = controller.setLongPressStatus(true);
    expect(controller.longPressStatus.value, isTrue);
    expect(controller.debugDesiredPlaybackSpeed, 2.0);
    expect(fake.setRateCalls, [2.0]);
    expect(fake.pendingSetRateCount, 1);

    final exitFuture = controller.setLongPressStatus(false);
    expect(controller.longPressStatus.value, isFalse);
    expect(controller.debugDesiredPlaybackSpeed, 1.0);
    expect(fake.setRateCalls, [2.0]);
    expect(controller.debugSpeedDrainActive, isTrue);

    fake.completeNextSetRate();
    await _pump();
    expect(fake.setRateCalls, [2.0, 1.0]);
    expect(fake.maxActiveSetRateCount, 1);

    fake.completeNextSetRate();
    await Future.wait([longPressFuture, exitFuture]);
    expect(fake.setRateCalls, [2.0, 1.0]);
    expect(fake.maxActiveSetRateCount, 1);
    expect(fake.activeSetRateCount, 0);
    expect(controller.playbackSpeed, 1.0);
    expect(controller.debugDesiredPlaybackSpeed, 1.0);
    expect(controller.debugEnginePlaybackSpeed, 1.0);
    expect(controller.debugSpeedDrainActive, isFalse);
    expect(controller.lastPlaybackSpeed, 2.0);
  });

  test('T02 long press baseline uses latest desired normal speed', () async {
    final fake = FakePlayer();
    await _attachAndSetInitialSpeed(controller, fake);
    controller
      ..playerStatus = PlayerStatus.playing
      ..enableAutoLongPressSpeed = true;

    final normalFuture = controller.setPlaybackSpeed(1.5);
    expect(fake.setRateCalls, [1.5]);
    final longPressFuture = controller.setLongPressStatus(true);
    expect(controller.debugSpeedBeforeLongPress, 1.5);
    expect(controller.debugDesiredPlaybackSpeed, 3.0);
    expect(fake.setRateCalls, [1.5]);

    fake.completeNextSetRate();
    await _pump();
    expect(fake.setRateCalls, [1.5, 3.0]);
    fake.completeNextSetRate();
    await Future.wait([normalFuture, longPressFuture]);
    expect(controller.playbackSpeed, 3.0);

    final exitFuture = controller.setLongPressStatus(false);
    expect(fake.setRateCalls, [1.5, 3.0, 1.5]);
    fake.completeNextSetRate();
    await exitFuture;

    expect(controller.playbackSpeed, 1.5);
    expect(controller.debugDesiredPlaybackSpeed, 1.5);
    expect(controller.debugEnginePlaybackSpeed, 1.5);
    expect(controller.debugSpeedDrainActive, isFalse);
    expect(controller.debugSpeedBeforeLongPress, isNull);
    expect(controller.lastPlaybackSpeed, 3.0);
    expect(controller.longPressStatus.value, isFalse);
  });

  test('T03 consecutive manual speeds coalesce to latest target', () async {
    final fake = FakePlayer();
    await _attachAndSetInitialSpeed(controller, fake);

    final first = controller.setPlaybackSpeed(2.0);
    expect(fake.setRateCalls, [2.0]);
    final second = controller.setPlaybackSpeed(1.5);
    final third = controller.setPlaybackSpeed(1.25);
    expect(fake.setRateCalls, [2.0]);
    expect(fake.maxActiveSetRateCount, 1);

    fake.completeNextSetRate();
    await _pump();
    expect(fake.setRateCalls, [2.0, 1.25]);
    expect(controller.debugDesiredPlaybackSpeed, 1.25);

    fake.completeNextSetRate();
    await Future.wait([first, second, third]);
    expect(fake.setRateCalls, [2.0, 1.25]);
    expect(fake.maxActiveSetRateCount, 1);
    expect(controller.playbackSpeed, 1.25);
    expect(controller.debugDesiredPlaybackSpeed, 1.25);
    expect(controller.debugEnginePlaybackSpeed, 1.25);
    expect(controller.debugSpeedDrainActive, isFalse);
  });

  test('T04 old setRate failure with newer target continues drain', () async {
    final fake = FakePlayer();
    await _attachAndSetInitialSpeed(controller, fake);

    final oldFuture = controller.setPlaybackSpeed(2.0);
    final newFuture = controller.setPlaybackSpeed(1.0);
    expect(fake.setRateCalls, [2.0]);
    final error = StateError('old 2x failed');
    fake.failNextSetRate(error);
    await _pump();

    expect(fake.setRateCalls, [2.0, 1.0]);
    expect(controller.debugEnginePlaybackSpeed, isNull);
    expect(controller.debugDesiredPlaybackSpeed, 1.0);
    expect(controller.playbackSpeed, 1.0);

    fake.completeNextSetRate();
    await Future.wait([oldFuture, newFuture]);
    expect(fake.setRateCalls, [2.0, 1.0]);
    expect(controller.playbackSpeed, 1.0);
    expect(controller.debugDesiredPlaybackSpeed, 1.0);
    expect(controller.debugEnginePlaybackSpeed, 1.0);
    expect(controller.debugSpeedDrainActive, isFalse);
  });

  test('T05 same-target failure propagates without retry', () async {
    final fake = FakePlayer();
    await _attachAndSetInitialSpeed(controller, fake);

    final future = controller.setPlaybackSpeed(2.0);
    final error = StateError('2x failed');
    fake.failNextSetRate(error);
    await expectLater(future, throwsA(same(error)));

    expect(fake.setRateCalls, [2.0]);
    expect(controller.debugEnginePlaybackSpeed, isNull);
    expect(controller.playbackSpeed, 1.0);
    expect(controller.debugSpeedDrainActive, isFalse);

    final recovery = controller.setPlaybackSpeed(1.5);
    expect(fake.setRateCalls, [2.0, 1.5]);
    fake.completeNextSetRate();
    await recovery;
    expect(controller.playbackSpeed, 1.5);
    expect(controller.debugDesiredPlaybackSpeed, 1.5);
    expect(controller.debugEnginePlaybackSpeed, 1.5);
    expect(controller.debugSpeedDrainActive, isFalse);
  });

  test('T06a player replacement while old write pending succeeds', () async {
    final fakeA = FakePlayer();
    await _attachAndSetInitialSpeed(controller, fakeA);
    final fakeB = FakePlayer();

    final future = controller.setPlaybackSpeed(2.0);
    expect(fakeA.setRateCalls, [2.0]);
    controller.debugSetVideoPlayerController(fakeB);
    expect(controller.videoPlayerController, same(fakeB));
    expect(controller.debugEnginePlaybackSpeed, isNull);

    fakeA.completeNextSetRate();
    await _pump();
    expect(fakeA.setRateCalls, [2.0]);
    expect(fakeB.setRateCalls, [2.0]);
    expect(controller.playbackSpeed, 1.0);
    expect(controller.debugEnginePlaybackSpeed, isNull);

    fakeB.completeNextSetRate();
    await future;
    expect(fakeB.setRateCalls, [2.0]);
    expect(controller.playbackSpeed, 2.0);
    expect(controller.debugDesiredPlaybackSpeed, 2.0);
    expect(controller.debugEnginePlaybackSpeed, 2.0);
    expect(controller.debugSpeedDrainActive, isFalse);
    expect(fakeB.state.rate, 2.0);
  });

  test('T06b player replacement while old write pending fails', () async {
    final fakeA = FakePlayer();
    await _attachAndSetInitialSpeed(controller, fakeA);
    final fakeB = FakePlayer();

    final future = controller.setPlaybackSpeed(2.0);
    expect(fakeA.setRateCalls, [2.0]);
    controller.debugSetVideoPlayerController(fakeB);
    final error = StateError('old player failed');
    fakeA.failNextSetRate(error);
    await _pump();

    expect(fakeA.setRateCalls, [2.0]);
    expect(fakeB.setRateCalls, [2.0]);
    expect(controller.playbackSpeed, 1.0);
    expect(controller.debugEnginePlaybackSpeed, isNull);

    fakeB.completeNextSetRate();
    await future;
    expect(fakeB.setRateCalls, [2.0]);
    expect(controller.playbackSpeed, 2.0);
    expect(controller.debugDesiredPlaybackSpeed, 2.0);
    expect(controller.debugEnginePlaybackSpeed, 2.0);
    expect(controller.debugSpeedDrainActive, isFalse);
  });

  test('T06c player detached while old write pending succeeds', () async {
    final fake = FakePlayer();
    await _attachAndSetInitialSpeed(controller, fake);

    final future = controller.setPlaybackSpeed(2.0);
    controller.debugSetVideoPlayerController(null);
    expect(controller.videoPlayerController, isNull);
    expect(controller.debugEnginePlaybackSpeed, isNull);
    expect(controller.debugDesiredPlaybackSpeed, 2.0);

    fake.completeNextSetRate();
    await future;
    expect(fake.setRateCalls, [2.0]);
    expect(controller.playbackSpeed, 2.0);
    expect(controller.debugDesiredPlaybackSpeed, 2.0);
    expect(controller.debugEnginePlaybackSpeed, isNull);
    expect(controller.debugSpeedDrainActive, isFalse);
  });

  test('T06c player detached while old write pending fails', () async {
    final fake = FakePlayer();
    await _attachAndSetInitialSpeed(controller, fake);

    final future = controller.setPlaybackSpeed(2.0);
    controller.debugSetVideoPlayerController(null);
    fake.failNextSetRate(StateError('old detached player failed'));
    await future;

    expect(fake.setRateCalls, [2.0]);
    expect(controller.playbackSpeed, 2.0);
    expect(controller.debugDesiredPlaybackSpeed, 2.0);
    expect(controller.debugEnginePlaybackSpeed, isNull);
    expect(controller.debugSpeedDrainActive, isFalse);
  });

  test('T07a dispose with pending setRate success does not commit', () async {
    final fake = FakePlayer();
    await _attachAndSetInitialSpeed(controller, fake);
    fake.disposeCompleter = Completer<void>();

    final future = controller.setPlaybackSpeed(2.0);
    expect(fake.setRateCalls, [2.0]);
    controller.dispose();

    expect(PlPlayerController.instance, isNull);
    expect(fake.disposeCalls, 1);
    expect(fake.hasPendingDispose, isTrue);
    expect(fake.pendingSetRateCount, 1);
    expect(controller.debugSpeedDrainActive, isTrue);
    expect(controller.playbackSpeed, 1.0);
    expect(controller.debugEnginePlaybackSpeed, isNull);

    fake.completeNextSetRate();
    await future;
    expect(fake.setRateCalls, [2.0]);
    expect(controller.playbackSpeed, 1.0);
    expect(controller.debugEnginePlaybackSpeed, isNull);
    expect(controller.debugSpeedDrainActive, isFalse);
    fake.completeDispose();
  });

  test('T07b dispose with pending setRate failure cleans drain', () async {
    final fake = FakePlayer();
    await _attachAndSetInitialSpeed(controller, fake);
    fake.disposeCompleter = Completer<void>();

    final future = controller.setPlaybackSpeed(2.0);
    controller.dispose();
    expect(PlPlayerController.instance, isNull);
    expect(fake.hasPendingDispose, isTrue);

    fake.failNextSetRate(StateError('failed after dispose'));
    await future;

    expect(fake.setRateCalls, [2.0]);
    expect(controller.playbackSpeed, 1.0);
    expect(controller.debugEnginePlaybackSpeed, isNull);
    expect(controller.debugSpeedDrainActive, isFalse);
    fake.completeDispose();
  });

  test('T07c new speed request after dispose is ignored', () async {
    final fake = FakePlayer();
    await _attachAndSetInitialSpeed(controller, fake);
    controller.dispose();
    expect(PlPlayerController.instance, isNull);

    await controller.setPlaybackSpeed(3.0);
    expect(fake.setRateCalls, isEmpty);
    expect(controller.playbackSpeed, 1.0);
    expect(controller.debugSpeedDrainActive, isFalse);
  });

  test('T08a no-player sequential danmaku conversion', () async {
    final danmaku = _createDanmakuController(
      const DanmakuOption(duration: 10, staticDuration: 5),
    );
    controller.danmakuController = danmaku;

    await controller.setPlaybackSpeed(2.0);
    expect(controller.videoPlayerController, isNull);
    expect(controller.playbackSpeed, 2.0);
    expect(danmaku.option.duration, closeTo(5.0, 1e-9));
    expect(danmaku.option.staticDuration, closeTo(2.5, 1e-9));

    await controller.setPlaybackSpeed(1.5);
    expect(controller.playbackSpeed, 1.5);
    expect(danmaku.option.duration, closeTo(20.0 / 3, 1e-9));
    expect(danmaku.option.staticDuration, closeTo(10.0 / 3, 1e-9));
    expect(controller.lastPlaybackSpeed, 2.0);
  });

  test('T08b concurrent danmaku conversion uses per-round snapshot', () async {
    final fake = FakePlayer();
    await _attachAndSetInitialSpeed(controller, fake);
    final danmaku = _createDanmakuController(
      const DanmakuOption(duration: 10, staticDuration: 5),
    );
    controller.danmakuController = danmaku;

    final first = controller.setPlaybackSpeed(2.0);
    final second = controller.setPlaybackSpeed(1.5);
    expect(fake.setRateCalls, [2.0]);
    fake.completeNextSetRate();
    await _pump();
    expect(fake.setRateCalls, [2.0, 1.5]);
    expect(danmaku.option.duration, closeTo(5.0, 1e-9));
    expect(danmaku.option.staticDuration, closeTo(2.5, 1e-9));
    expect(controller.lastPlaybackSpeed, 1.0);

    fake.completeNextSetRate();
    await Future.wait([first, second]);
    expect(danmaku.option.duration, closeTo(20.0 / 3, 1e-9));
    expect(danmaku.option.staticDuration, closeTo(10.0 / 3, 1e-9));
    expect(controller.lastPlaybackSpeed, 2.0);
    expect(controller.debugSpeedDrainActive, isFalse);
  });

  test('T09a no-player speed request commits logical target', () async {
    await controller.setPlaybackSpeed(2.0);
    expect(controller.videoPlayerController, isNull);
    expect(controller.playbackSpeed, 2.0);
    expect(controller.debugDesiredPlaybackSpeed, 2.0);
    expect(controller.debugEnginePlaybackSpeed, isNull);
    expect(controller.debugSpeedDrainActive, isFalse);

    await controller.setPlaybackSpeed(1.5);
    expect(controller.playbackSpeed, 1.5);
    expect(controller.debugDesiredPlaybackSpeed, 1.5);
    expect(controller.lastPlaybackSpeed, 2.0);
  });

  test('T09b initialization applies latest target after player attaches',
      () async {
    await controller.setPlaybackSpeed(1.5);
    final fake = FakePlayer();
    controller.debugSetVideoPlayerController(fake);
    expect(controller.debugDesiredPlaybackSpeed, 1.5);

    final initFuture = controller.debugInitializePlayer();
    expect(fake.setRateCalls, [1.5]);
    fake.completeNextSetRate();
    await initFuture;

    expect(controller.playbackSpeed, 1.5);
    expect(controller.debugDesiredPlaybackSpeed, 1.5);
    expect(controller.debugEnginePlaybackSpeed, 1.5);
    expect(controller.debugSpeedDrainActive, isFalse);
  });

  test('T10 live initialization requests and commits 1.0', () async {
    await controller.setPlaybackSpeed(2.0);
    expect(controller.playbackSpeed, 2.0);
    final fake = FakePlayer();
    controller
      ..debugSetVideoPlayerController(fake)
      ..isLive = true;

    final initFuture = controller.debugInitializePlayer();
    expect(fake.setRateCalls, [1.0]);
    fake.completeNextSetRate();
    await initFuture;

    expect(controller.playbackSpeed, 1.0);
    expect(controller.debugDesiredPlaybackSpeed, 1.0);
    expect(controller.debugEnginePlaybackSpeed, 1.0);
    expect(controller.debugSpeedDrainActive, isFalse);

    controller.playerStatus = PlayerStatus.playing;
    await controller.setLongPressStatus(true);
    expect(controller.longPressStatus.value, isFalse);
    expect(fake.setRateCalls, [1.0]);
  });
}

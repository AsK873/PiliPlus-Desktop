import 'package:PiliPlus/utils/update.dart';
import 'package:PiliPlus/utils/update/release.dart';
import 'package:PiliPlus/utils/update/version.dart';
import 'package:PiliPlus/utils/update/windows_asset.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Map asset(String name) => {
    'name': name,
    'browser_download_url': 'https://example.invalid/$name',
  };

  Map release({
    required String tag,
    String? name,
    String publishedAt = '2026-12-12T00:00:00Z',
    bool draft = false,
    bool prerelease = false,
    List<Map> assets = const <Map>[],
  }) => {
    'tag_name': tag,
    'name': name ?? tag,
    'published_at': publishedAt,
    'draft': draft,
    'prerelease': prerelease,
    'assets': assets,
    'html_url': 'https://example.invalid/releases/$tag',
  };

  group('UpdateVersion', () {
    test('orders core versions numerically', () {
      final v013 = UpdateVersion.tryParse('0.1.3')!;
      final v014 = UpdateVersion.tryParse('0.1.4')!;
      final v015 = UpdateVersion.tryParse('0.1.5')!;
      final v0110 = UpdateVersion.tryParse('0.1.10')!;

      expect(v013.compareTo(v014), lessThan(0));
      expect(v014.compareTo(v015), lessThan(0));
      expect(v015.compareTo(v015), 0);
      expect(v015.compareTo(v014), greaterThan(0));
      expect(v0110.compareTo(v015), greaterThan(0));
    });

    test('ignores v prefix and build metadata for comparison', () {
      final a = UpdateVersion.tryParse('v0.1.5+7')!;
      final b = UpdateVersion.tryParse('0.1.5')!;
      expect(a.compareTo(b), 0);
    });

    test('prerelease is below the matching stable version', () {
      final rc1 = UpdateVersion.tryParse('0.1.5-rc1')!;
      final rc2 = UpdateVersion.tryParse('0.1.5-rc2')!;
      final stable = UpdateVersion.tryParse('0.1.5')!;
      expect(rc1.compareTo(rc2), lessThan(0));
      expect(rc1.compareTo(stable), lessThan(0));
    });

    test('rejects invalid local versions', () {
      for (final value in <String?>[
        null,
        '',
        'abc',
        '0.1',
        '1.2.3.4',
        '0.1.5fix',
        '0.1.5+1+2',
      ]) {
        expect(UpdateVersion.tryParse(value), isNull);
      }
    });

    test('Official Release tags are strict bare x.y.z', () {
      expect(UpdateVersion.parseReleaseTag('0.1.5')?.canonical, '0.1.5');
      for (final value in <String?>[
        'v0.1.5',
        '0.1.5+1',
        '0.1.5-rc1',
        '0.1',
        '',
        null,
      ]) {
        expect(UpdateVersion.parseReleaseTag(value), isNull);
      }
    });

    test(
      'local resolution prefers runtime version and tolerates legacy data',
      () {
        expect(
          UpdateVersion.resolveLocal(
            appVersion: '0.1.3',
            buildVersion: 'SNAPSHOT',
            releaseTag: '',
          )?.canonical,
          '0.1.3',
        );
        expect(
          UpdateVersion.resolveLocal(
            appVersion: '0.1.5',
            buildVersion: '0.1.4',
            releaseTag: '0.1.4',
          )?.canonical,
          '0.1.5',
        );
        expect(
          UpdateVersion.resolveLocal(
            appVersion: '0.1.4',
            buildVersion: 'SNAPSHOT',
            releaseTag: '',
          )?.canonical,
          '0.1.4',
        );
        expect(
          UpdateVersion.resolveLocal(
            appVersion: 'SNAPSHOT',
            buildVersion: '0.1.4',
            releaseTag: '',
          )?.canonical,
          '0.1.4',
        );
        expect(
          UpdateVersion.resolveLocal(
            appVersion: '',
            buildVersion: '',
            releaseTag: '0.1.4',
          )?.canonical,
          '0.1.4',
        );
        expect(
          UpdateVersion.resolveLocal(
            appVersion: '',
            buildVersion: 'SNAPSHOT',
            releaseTag: '',
          ),
          isNull,
        );
      },
    );

    test('decision never reports a downgrade', () {
      final v014 = UpdateVersion.tryParse('0.1.4')!;
      final v015 = UpdateVersion.tryParse('0.1.5')!;
      expect(UpdateVersion.decide(v014, v015), UpdateDecision.updateAvailable);
      expect(UpdateVersion.decide(v015, v015), UpdateDecision.upToDate);
      expect(UpdateVersion.decide(v015, v014), UpdateDecision.upToDate);
      expect(UpdateVersion.decide(null, v015), UpdateDecision.unknown);
      expect(UpdateVersion.decide(v015, null), UpdateDecision.unknown);
    });

    test('0.1.3/0.1.4/0.1.5 compatibility matrix', () {
      final v013 = UpdateVersion.tryParse('0.1.3')!;
      final v014 = UpdateVersion.tryParse('0.1.4')!;
      final v015 = UpdateVersion.tryParse('0.1.5')!;
      final v016 = UpdateVersion.tryParse('0.1.6')!;

      expect(UpdateVersion.decide(v013, v015), UpdateDecision.updateAvailable);
      expect(UpdateVersion.decide(v014, v015), UpdateDecision.updateAvailable);
      expect(UpdateVersion.decide(v015, v015), UpdateDecision.upToDate);
      expect(UpdateVersion.decide(v015, v014), UpdateDecision.upToDate);
      expect(UpdateVersion.decide(v015, v016), UpdateDecision.updateAvailable);
    });

    test('compares major, minor and patch independently', () {
      expect(
        UpdateVersion.tryParse('0.2.0')!.compareTo(
          UpdateVersion.tryParse('0.1.99')!,
        ),
        greaterThan(0),
      );
      expect(
        UpdateVersion.tryParse('1.0.0')!.compareTo(
          UpdateVersion.tryParse('0.99.99')!,
        ),
        greaterThan(0),
      );
      expect(
        UpdateVersion.tryParse('0.1.10')!.compareTo(
          UpdateVersion.tryParse('0.1.9')!,
        ),
        greaterThan(0),
      );
    });
  });

  group('ReleaseCatalog', () {
    test('accepts a valid stable Release', () {
      final catalog = ReleaseCatalog.fromApi([
        release(tag: '0.1.5'),
      ]);
      expect(catalog.latest?.version.canonical, '0.1.5');
      expect(catalog.latest?.tag, '0.1.5');
      expect(catalog.hasConflict, isFalse);
    });

    test('accepts a stable Release with no assets', () {
      final catalog = ReleaseCatalog.fromApi([
        release(tag: '0.1.5'),
      ]);
      final latest = catalog.latest;
      expect(latest?.tag, '0.1.5');
      final selection = WindowsAssetSelector.select(
        latest!.version,
        latest.assets,
      );
      expect(selection.status, WindowsAssetStatus.none);
    });

    test('filters draft and prerelease entries', () {
      final catalog = ReleaseCatalog.fromApi([
        release(tag: '0.1.5', draft: true),
        release(tag: '0.1.5', prerelease: true),
        release(tag: '0.1.4'),
      ]);
      expect(catalog.latest?.tag, '0.1.4');
    });

    test('filters invalid tag and name/tag mismatch', () {
      final catalog = ReleaseCatalog.fromApi([
        release(tag: 'v0.1.5', name: 'v0.1.5'),
        release(tag: '0.1.5-rc1', name: '0.1.5-rc1'),
        release(tag: '0.1.5', name: '0.1.4'),
        release(tag: '0.1.4'),
      ]);
      expect(catalog.latest?.tag, '0.1.4');
    });

    test('orders by version, not published time', () {
      final catalog = ReleaseCatalog.fromApi([
        release(
          tag: '0.1.4',
          publishedAt: '2026-12-12T12:00:00Z',
        ),
        release(
          tag: '0.1.5',
          publishedAt: '2026-12-11T00:00:00Z',
        ),
      ]);
      expect(catalog.latest?.tag, '0.1.5');
    });

    test('reports duplicate top versions instead of choosing one', () {
      final catalog = ReleaseCatalog.fromApi([
        release(tag: '0.1.5'),
        release(tag: '0.1.5'),
      ]);
      expect(catalog.latest, isNull);
      expect(catalog.hasConflict, isTrue);
    });

    test('handles malformed API data', () {
      expect(ReleaseCatalog.fromApi(null).latest, isNull);
      expect(ReleaseCatalog.fromApi('not a list').latest, isNull);
      expect(ReleaseCatalog.fromApi(<dynamic>[]).latest, isNull);
      expect(ReleaseCatalog.fromApi([1, 'x', null]).latest, isNull);
    });
  });

  group('WindowsAssetSelector', () {
    final v015 = UpdateVersion.tryParse('0.1.5')!;

    test('selects exact Desktop ZIP first', () {
      final selection = WindowsAssetSelector.select(v015, [
        asset('PiliPlus_windows_0.1.5_x64_portable.zip'),
        asset('PiliPlus-Desktop-0.1.5.zip'),
      ]);
      expect(selection.status, WindowsAssetStatus.selected);
      expect(selection.asset?['name'], 'PiliPlus-Desktop-0.1.5.zip');
    });

    test('selects portable and bare ZIP fallbacks', () {
      final portable = WindowsAssetSelector.select(v015, [
        asset('PiliPlus_windows_0.1.5_x64_portable.zip'),
      ]);
      expect(
        portable.asset?['name'],
        'PiliPlus_windows_0.1.5_x64_portable.zip',
      );

      final bare = WindowsAssetSelector.select(v015, [
        asset('0.1.5.zip'),
      ]);
      expect(bare.asset?['name'], '0.1.5.zip');
    });

    test('reports ambiguous same-priority assets', () {
      final selection = WindowsAssetSelector.select(v015, [
        asset('PiliPlus-Desktop-0.1.5.zip'),
        asset('PiliPlus-Desktop-0.1.5.zip'),
      ]);
      expect(selection.status, WindowsAssetStatus.ambiguous);
      expect(selection.asset, isNull);
    });

    test('excludes source, checksum, symbols and other platforms', () {
      final selection = WindowsAssetSelector.select(v015, [
        asset('source.zip'),
        asset('checksums.zip'),
        asset('PiliPlus-Desktop-0.1.5-symbols.zip'),
        asset('PiliPlus-Desktop-0.1.5-ios.zip'),
        asset('PiliPlus-Desktop-0.1.5-linux.zip'),
      ]);
      expect(selection.status, WindowsAssetStatus.none);
    });

    test('does not select a different version', () {
      final selection = WindowsAssetSelector.select(v015, [
        asset('PiliPlus-Desktop-0.1.4.zip'),
        asset('0.1.4.zip'),
      ]);
      expect(selection.status, WindowsAssetStatus.none);
    });

    test('does not misclassify scenarios.zip as an iOS platform asset', () {
      final selection = WindowsAssetSelector.select(v015, [
        asset('scenarios.zip'),
      ]);
      expect(selection.status, WindowsAssetStatus.none);
      expect(selection.asset, isNull);
    });

    test('handles missing assets', () {
      final selection = WindowsAssetSelector.select(v015, null);
      expect(selection.status, WindowsAssetStatus.none);
    });
  });

  group('Update compatibility wrappers', () {
    test('sameVersionForTest remains compatible', () {
      expect(Update.sameVersionForTest('0.1.3+1', '0.1.3'), isTrue);
      expect(Update.sameVersionForTest('v0.1.5', '0.1.5'), isTrue);
      expect(Update.sameVersionForTest('0.1.5', '0.1.4'), isFalse);
    });

    test('windowsZipAssetForTest remains compatible', () {
      expect(
        Update.windowsZipAssetForTest({
          'tag_name': '0.1.5',
          'assets': [asset('PiliPlus-Desktop-0.1.5.zip')],
        })?['name'],
        'PiliPlus-Desktop-0.1.5.zip',
      );
    });
  });
}

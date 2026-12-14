import 'package:PiliPlus/utils/update/version.dart';

enum WindowsAssetStatus { selected, none, ambiguous }

class WindowsAssetSelection {
  const WindowsAssetSelection({
    required this.status,
    this.asset,
    this.reason,
  });

  final WindowsAssetStatus status;
  final Map? asset;
  final String? reason;

  bool get hasAsset => status == WindowsAssetStatus.selected && asset != null;
}

/// Deterministic Windows ZIP selection.
///
/// Only confirmed naming formats are accepted. Never falls back to source or
/// checksum archives, and never picks the first of several equal-priority ZIPs.
abstract final class WindowsAssetSelector {
  static final RegExp _excludedKindPattern = RegExp(
    r'(^|[-_.])(source|src|checksum|checksums|sha|sha256|symbols?|debug|pdb)([-_.]|$)',
  );
  static final RegExp _otherPlatformPattern = RegExp(
    r'(^|[-_.])(android|linux|macos|darwin|ios)([-_.]|$)',
  );

  static WindowsAssetSelection select(
    UpdateVersion version,
    dynamic assets,
  ) {
    if (assets is! List) {
      return const WindowsAssetSelection(
        status: WindowsAssetStatus.none,
        reason: 'Release has no assets list.',
      );
    }

    final versionText = version.canonical.toLowerCase();
    final exactDesktop = 'piliplus-desktop-$versionText.zip';
    final portable = 'piliplus_windows_${versionText}_x64_portable.zip';
    final bare = '$versionText.zip';

    final candidates = <String, List<Map>>{};
    for (final item in assets) {
      if (item is! Map) continue;
      final name = item['name'];
      final url = item['browser_download_url'];
      if (name is! String || name.isEmpty || url is! String || url.isEmpty) {
        continue;
      }
      final lower = name.toLowerCase();
      if (!lower.endsWith('.zip')) continue;
      if (_excludedKindPattern.hasMatch(lower) ||
          _otherPlatformPattern.hasMatch(lower)) {
        continue;
      }
      candidates.putIfAbsent(lower, () => <Map>[]).add(item);
    }

    WindowsAssetSelection selectPriority(
      List<String> names,
      String label,
    ) {
      final matches = <Map>[];
      for (final name in names) {
        matches.addAll(candidates[name] ?? const <Map>[]);
      }
      if (matches.isEmpty) {
        return const WindowsAssetSelection(
          status: WindowsAssetStatus.none,
        );
      }
      if (matches.length > 1) {
        return WindowsAssetSelection(
          status: WindowsAssetStatus.ambiguous,
          reason: 'Multiple $label assets match version ${version.canonical}.',
        );
      }
      return WindowsAssetSelection(
        status: WindowsAssetStatus.selected,
        asset: matches.single,
      );
    }

    final desktop = selectPriority(<String>[exactDesktop], 'Desktop');
    if (desktop.status != WindowsAssetStatus.none) return desktop;

    final portableAsset = selectPriority(<String>[portable], 'portable');
    if (portableAsset.status != WindowsAssetStatus.none) return portableAsset;

    return selectPriority(<String>[bare], 'bare-version');
  }
}

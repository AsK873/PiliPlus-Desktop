import 'package:PiliPlus/utils/update/version.dart';

/// A validated stable GitHub Release.
class ReleaseInfo {
  ReleaseInfo({
    required this.raw,
    required this.version,
    required this.tag,
    required this.name,
    required this.publishedAt,
    required this.assets,
  });

  final Map raw;
  final UpdateVersion version;
  final String tag;
  final String name;
  final DateTime publishedAt;
  final List assets;

  String? get htmlUrl {
    final value = raw['html_url'];
    return value is String && value.isNotEmpty ? value : null;
  }

  String get body {
    final value = raw['body'];
    return value is String ? value.trim() : '';
  }

  /// Parses a stable Release. Tag must be bare `x.y.z`; display name must equal
  /// the Tag exactly, matching the product's formal Release naming rule.
  static ReleaseInfo? tryParse(dynamic value) {
    if (value is! Map) return null;
    if (value['draft'] == true || value['prerelease'] == true) return null;

    final tag = value['tag_name'];
    if (tag is! String) return null;
    final version = UpdateVersion.parseReleaseTag(tag);
    if (version == null) return null;

    final name = value['name'];
    if (name is! String || name.trim() != tag) return null;

    final published = value['published_at'];
    if (published is! String || published.isEmpty) return null;
    final publishedAt = DateTime.tryParse(published);
    if (publishedAt == null) return null;

    final assets = value['assets'];
    if (assets is! List) return null;

    return ReleaseInfo(
      raw: value,
      version: version,
      tag: tag,
      name: name.trim(),
      publishedAt: publishedAt,
      assets: assets,
    );
  }
}

/// Validated, version-ordered Release catalog.
class ReleaseCatalog {
  ReleaseCatalog._({
    required this.releases,
    required this.latest,
    this.conflictVersion,
  });

  final List<ReleaseInfo> releases;

  /// Highest valid stable version, or null when no valid Release exists or the
  /// highest version has conflicting duplicate Releases.
  final ReleaseInfo? latest;

  /// Set when multiple stable Releases share the highest version. The update
  /// checker must not choose one arbitrarily.
  final UpdateVersion? conflictVersion;

  bool get hasConflict => conflictVersion != null;

  static ReleaseCatalog empty() => ReleaseCatalog._(
    releases: const <ReleaseInfo>[],
    latest: null,
  );

  /// Filters/orders by version, never by published time. `published_at` is
  /// only a validity requirement and a same-version tie-breaker/conflict check.
  static ReleaseCatalog fromApi(dynamic data) {
    if (data is! List) return empty();

    final releases = <ReleaseInfo>[];
    for (final item in data) {
      final release = ReleaseInfo.tryParse(item);
      if (release != null) releases.add(release);
    }
    if (releases.isEmpty) return empty();

    releases.sort((a, b) => b.version.compareTo(a.version));

    final top = releases.first;
    final sameTop = releases
        .where((item) {
          return item.version.compareTo(top.version) == 0;
        })
        .toList(growable: false);

    if (sameTop.length > 1) {
      // Do not silently choose one Release/asset for the same version.
      return ReleaseCatalog._(
        releases: releases,
        latest: null,
        conflictVersion: top.version,
      );
    }

    return ReleaseCatalog._(releases: releases, latest: top);
  }
}

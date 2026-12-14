/// Pure version parsing/comparison for the update checker.
///
/// Local versions may carry an optional `v` prefix, `+build` metadata and a
/// prerelease suffix.  Official Release tags are stricter: bare `x.y.z` only.
enum UpdateDecision { updateAvailable, upToDate, unknown }

class UpdateVersion implements Comparable<UpdateVersion> {
  const UpdateVersion({
    required this.major,
    required this.minor,
    required this.patch,
    this.prerelease = const <String>[],
    this.build,
  });

  final int major;
  final int minor;
  final int patch;
  final List<String> prerelease;
  final String? build;

  bool get isPrerelease => prerelease.isNotEmpty;

  String get canonical => '$major.$minor.$patch';

  static final RegExp _corePattern = RegExp(r'^([0-9]+)\.([0-9]+)\.([0-9]+)$');
  static final RegExp _identifierPattern = RegExp(r'^[0-9A-Za-z-]+$');
  static final RegExp _numericPattern = RegExp(r'^[0-9]+$');

  /// Parses a local version. Accepts `v` and `+build`, and prerelease suffixes.
  static UpdateVersion? tryParse(String? value) {
    return _parse(
      value,
      allowV: true,
      allowBuild: true,
      allowPrerelease: true,
    );
  }

  /// Parses an Official Release tag: bare `x.y.z` only.
  static UpdateVersion? parseReleaseTag(String? value) {
    return _parse(
      value,
      allowV: false,
      allowBuild: false,
      allowPrerelease: false,
    );
  }

  static UpdateVersion? _parse(
    String? value, {
    required bool allowV,
    required bool allowBuild,
    required bool allowPrerelease,
  }) {
    if (value == null) return null;
    var raw = value.trim();
    if (raw.isEmpty) return null;

    if (raw.startsWith('v') || raw.startsWith('V')) {
      if (!allowV) return null;
      raw = raw.substring(1);
      if (raw.isEmpty) return null;
    }

    String? build;
    final plus = raw.indexOf('+');
    if (plus >= 0) {
      if (!allowBuild) return null;
      build = raw.substring(plus + 1);
      if (build.isEmpty) return null;
      raw = raw.substring(0, plus);
    }

    String? prerelease;
    final dash = raw.indexOf('-');
    if (dash >= 0) {
      if (!allowPrerelease) return null;
      prerelease = raw.substring(dash + 1);
      if (prerelease.isEmpty) return null;
      raw = raw.substring(0, dash);
    }

    final match = _corePattern.firstMatch(raw);
    if (match == null) return null;

    final identifiers = <String>[];
    if (prerelease != null) {
      for (final identifier in prerelease.split('.')) {
        if (identifier.isEmpty || !_identifierPattern.hasMatch(identifier)) {
          return null;
        }
        identifiers.add(identifier);
      }
    }
    if (build != null) {
      for (final identifier in build.split('.')) {
        if (identifier.isEmpty || !_identifierPattern.hasMatch(identifier)) {
          return null;
        }
      }
    }

    return UpdateVersion(
      major: int.parse(match.group(1)!),
      minor: int.parse(match.group(2)!),
      patch: int.parse(match.group(3)!),
      prerelease: List.unmodifiable(identifiers),
      build: build,
    );
  }

  /// Resolves the current client version, preferring the runtime executable
  /// version, then compile-time name/tag. Missing legacy metadata is allowed.
  static UpdateVersion? resolveLocal({
    String? appVersion,
    String? buildVersion,
    String? releaseTag,
  }) {
    for (final candidate in <String?>[appVersion, buildVersion, releaseTag]) {
      final parsed = tryParse(candidate);
      if (parsed != null) return parsed;
    }
    return null;
  }

  /// Never reports a downgrade: only a newer remote version is an update.
  static UpdateDecision decide(UpdateVersion? local, UpdateVersion? latest) {
    if (local == null || latest == null) return UpdateDecision.unknown;
    return latest.compareTo(local) > 0
        ? UpdateDecision.updateAvailable
        : UpdateDecision.upToDate;
  }

  @override
  int compareTo(UpdateVersion other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    if (patch != other.patch) return patch.compareTo(other.patch);

    if (isPrerelease && !other.isPrerelease) return -1;
    if (!isPrerelease && other.isPrerelease) return 1;
    if (!isPrerelease) return 0;

    final length = prerelease.length < other.prerelease.length
        ? prerelease.length
        : other.prerelease.length;
    for (var i = 0; i < length; i++) {
      final a = prerelease[i];
      final b = other.prerelease[i];
      final aNumeric = _numericPattern.hasMatch(a);
      final bNumeric = _numericPattern.hasMatch(b);
      if (aNumeric && bNumeric) {
        final c = int.parse(a).compareTo(int.parse(b));
        if (c != 0) return c;
      } else if (aNumeric != bNumeric) {
        return aNumeric ? -1 : 1;
      } else {
        final c = a.compareTo(b);
        if (c != 0) return c;
      }
    }
    return prerelease.length.compareTo(other.prerelease.length);
  }

  bool isSameAs(UpdateVersion other) => compareTo(other) == 0;

  @override
  String toString() => canonical;
}

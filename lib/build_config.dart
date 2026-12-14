abstract final class BuildConfig {
  /// 编译期构建身份。
  ///
  /// 这些值只能由 `--dart-define-from-file` 注入；没有注入时保持空值，
  /// 不再使用 `SNAPSHOT` / `LOCAL-TEST` / `1` 等可能被误认为正式发行的默认值。
  static const int versionCode = int.fromEnvironment(
    'pili.code',
    defaultValue: 0,
  );
  static const String versionName = String.fromEnvironment(
    'pili.name',
    defaultValue: '',
  );

  /// 当前构建对应的 GitHub Release tag；Local / 开发构建为空。
  /// 原样保存 tag_name，不解析、不规范化、不参与语义化版本比较。
  static const String releaseTag = String.fromEnvironment(
    'pili.tag',
    defaultValue: '',
  );

  static const int buildTime = int.fromEnvironment(
    'pili.time',
    defaultValue: 0,
  );
  static const String commitHash = String.fromEnvironment(
    'pili.hash',
    defaultValue: '',
  );

  /// `Official` / `Local` / `Development`。
  static const String buildMode = String.fromEnvironment(
    'pili.mode',
    defaultValue: 'Development',
  );

  /// 构建时源码工作树是否有未提交修改；仅作为构建身份记录。
  static const bool dirty = bool.fromEnvironment(
    'pili.dirty',
    defaultValue: false,
  );

  static bool get isOfficial => buildMode == 'Official';

  static bool get hasCompleteIdentity =>
      versionCode > 0 &&
      versionName.isNotEmpty &&
      buildTime > 0 &&
      commitHash.isNotEmpty &&
      buildMode != 'Development';
}

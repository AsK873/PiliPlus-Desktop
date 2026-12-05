abstract final class BuildConfig {
  static const int versionCode = int.fromEnvironment(
    'pili.code',
    defaultValue: 1,
  );
  static const String versionName = String.fromEnvironment(
    'pili.name',
    defaultValue: 'SNAPSHOT',
  );

  /// 当前构建对应的 GitHub Release tag；普通本地构建为空。
  /// 原样保存 tag_name，不解析、不规范化、不参与语义化版本比较。
  static const String releaseTag = String.fromEnvironment(
    'pili.tag',
    defaultValue: '',
  );

  static const int buildTime = int.fromEnvironment('pili.time');
  static const String commitHash = String.fromEnvironment(
    'pili.hash',
    defaultValue: 'N/A',
  );
}

import 'package:PiliPlus/build_config.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// 当前实际运行客户端的版本信息。
///
/// [BuildConfig.versionName] 是编译期 `--dart-define` 值，可能来自一次
/// 生成后未更新的 `pili_release.local.json`；这里改用运行时可执行文件
/// 的 ProductVersion/FileVersion，确保页面展示的是当前进程的真实版本。
abstract final class AppVersion {
  static String _current = BuildConfig.versionName;

  static String get current => _current;

  /// 始终只展示 marketing version，忽略 build number。
  static String format(String version, String buildNumber) {
    final v = version.trim().split('+').first;
    if (v.isEmpty) {
      return BuildConfig.versionName.split('+').first;
    }
    return v;
  }

  /// 读取当前可执行文件版本；失败时保留 BuildConfig 兜底。
  static Future<String> load() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final value = format(info.version, info.buildNumber);
      if (value.isNotEmpty && value != 'SNAPSHOT') {
        _current = value;
      }
    } catch (_) {
      // 读取平台版本失败时继续使用 BuildConfig，不阻塞启动。
    }
    return _current;
  }
}

import 'dart:async';
import 'dart:io' show Platform;

import 'package:PiliPlus/build_config.dart';
import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/utils/app_version.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kDebugMode, visibleForTesting;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

enum _UpdateState { newer, upToDate, unknown }

abstract final class Update {
  static const int _minBuildTime = 1577836800;
  static const int _maxBuildTime = 4102444800;

  static final RegExp _windowsAssetPattern = RegExp(
    r'(^|[-_.])win(64|32|x64)?([-_.]|$)',
  );

  /// 防止启动自动检查与手动检查并发请求/重复弹窗。
  static bool _checking = false;

  static bool get _isWindows => Platform.isWindows;

  static String get _localReleaseTag => BuildConfig.releaseTag;

  /// 归一化版本/tag：去掉可选的 v/V 前缀和 +build 后缀。
  /// 只做格式归一化，不把不同数字版本视为相同。
  static String _normalizeVersion(String value) {
    var v = value.trim();
    if (v.startsWith('v') || v.startsWith('V')) {
      v = v.substring(1);
    }
    return v.split('+').first;
  }

  static bool _sameVersion(String a, String b) =>
      _normalizeVersion(a) == _normalizeVersion(b);

  @visibleForTesting
  static bool sameVersionForTest(String a, String b) => _sameVersion(a, b);

  /// 运行时版本名（去掉 build number），用于匹配 Release 的展示名。
  ///
  /// 某些 Release 的 tag 与展示名不同（例如 0.1.0fix / 0.1.1），不能只用 tag；
  /// 同时 BuildConfig 可能来自过期的本地元数据，不能作为唯一本地版本来源。
  static String get _localVersionName =>
      _normalizeVersion(AppVersion.current);

  static bool get _hasValidBuildTime =>
      BuildConfig.buildTime > _minBuildTime &&
      BuildConfig.buildTime < _maxBuildTime;

  static bool get _hasBuildMetadata =>
      _hasValidBuildTime &&
      BuildConfig.versionName.isNotEmpty &&
      BuildConfig.versionName != 'SNAPSHOT';

  static bool get _hasReleaseMetadata =>
      _hasBuildMetadata &&
      _localReleaseTag.isNotEmpty &&
      _localReleaseTag != 'SNAPSHOT';

  static String get _releaseSourceCodeUrl =>
      _isWindows ? Constants.sourceCodeUrl : Constants.upstreamSourceCodeUrl;

  // 检查更新
  static Future<void> checkUpdate([bool isAuto = true]) async {
    if (kDebugMode) return;
    if (_checking) {
      if (!isAuto) {
        SmartDialog.showToast('正在检查更新，请稍候');
      }
      return;
    }

    if (_isWindows && !_hasReleaseMetadata) {
      if (!isAuto) {
        _showManualUpdateUnavailable(
          '当前构建缺少 Release tag、有效构建时间或版本名，无法判断是否为新版本。',
        );
      }
      return;
    }

    _checking = true;
    try {
      SmartDialog.dismiss();
      final res = await Request().get(
        _isWindows ? Api.latestDesktopApp : Api.latestApp,
        options: Options(
          headers: {'user-agent': BrowserUa.mob},
          extra: {'account': const NoAccount()},
        ),
      );
      final data = res.data;
      if (data is! List || data.isEmpty) {
        if (!isAuto) {
          if (_isWindows) {
            _showManualUpdateUnavailable(
              '检查更新失败，未获取到 Release 数据，请检查网络。',
            );
          } else {
            SmartDialog.showToast('检查更新失败，GitHub接口未返回数据，请检查网络');
          }
        }
        return;
      }
      if (_isWindows) {
        _checkWindowsUpdate(data, isAuto);
      } else {
        _checkLegacyUpdate(data, isAuto);
      }
    } catch (e) {
      if (kDebugMode) debugPrint('failed to check update: $e');
      if (!isAuto) {
        if (_isWindows) {
          _showManualUpdateUnavailable('检查更新失败，请稍后重试。');
        } else {
          SmartDialog.showToast('检查更新失败，请稍后重试');
        }
      }
    } finally {
      _checking = false;
    }
  }

  // Windows 桌面版：正式版、tag 身份、证据式更新判断
  static void _checkWindowsUpdate(List data, bool isAuto) {
    final releases = _stableReleases(data);
    if (releases.isEmpty) {
      if (!isAuto) {
        _showManualUpdateUnavailable('暂无可用的正式版本。');
      }
      return;
    }

    final latest = releases.first;
    final latestTag = _releaseTag(latest);
    if (latestTag == null) {
      if (!isAuto) {
        _showManualUpdateUnavailable('最新正式版缺少 tag，无法判断版本。');
      }
      return;
    }

    final localTag = _localReleaseTag;
    final localVersionName = _localVersionName;
    final latestName = _releaseName(latest);
    final localIndex = releases.indexWhere((item) {
      final tag = _releaseTag(item);
      return tag != null && _sameVersion(tag, localTag);
    });
    final localNameIndex = releases.indexWhere((item) {
      final name = _releaseName(item);
      return name != null && _sameVersion(name, localVersionName);
    });

    final state = _updateState(
      localTag: localTag,
      localVersionName: localVersionName,
      latestTag: latestTag,
      latestName: latestName,
      localIndex: localIndex,
      localNameIndex: localNameIndex,
      latest: latest,
    );

    switch (state) {
      case _UpdateState.upToDate:
        if (!isAuto) {
          _showLatestVersionDialog();
        }
        return;
      case _UpdateState.unknown:
        if (!isAuto) {
          _showManualUpdateUnavailable('无法确认远端是否有更新版本。');
        }
        return;
      case _UpdateState.newer:
        break;
    }

    if (isAuto) {
      final lastTag = GStorage.setting.get(
        SettingBoxKey.updateLastNotifiedTag,
      );
      if (lastTag == latestTag) return;
    }

    _showWindowsUpdateDialog(
      latest,
      latestTag,
      () => unawaited(
        GStorage.setting
            .put(SettingBoxKey.updateLastNotifiedTag, latestTag)
            .catchError((Object _) {}),
      ),
    );
  }

  static _UpdateState _updateState({
    required String localTag,
    required String localVersionName,
    required String latestTag,
    required String? latestName,
    required int localIndex,
    required int localNameIndex,
    required Map latest,
  }) {
    if (_sameVersion(localTag, latestTag) ||
        (latestName != null && _sameVersion(latestName, localVersionName))) {
      return _UpdateState.upToDate;
    }

    // 任何“有更新”的判断都要求最新正式版有可信的 published_at；
    // 不允许仅凭 tag 字符串不同或 created_at 推断。
    final published = _publishedTime(latest);
    if (published == null) return _UpdateState.unknown;

    // 本地 tag/展示名在正式版列表中存在且不是最新：列表按发布时间倒序，
    // 证明存在比本地 tag 更晚发布的正式版。
    if (localIndex >= 0 || localNameIndex >= 0) {
      return _UpdateState.newer;
    }

    // 本地 tag 不在列表中（已删除、超出分页、预发布等）：
    // 只有可信的 published_at 晚于构建时间，才认为有更新证据。
    return published.millisecondsSinceEpoch ~/ 1000 > BuildConfig.buildTime
        ? _UpdateState.newer
        : _UpdateState.unknown;
  }

  // 非 Windows 平台保留原有更新行为
  static void _checkLegacyUpdate(List data, bool isAuto) {
    final item = data[0];
    if (item is! Map) {
      if (!isAuto) {
        SmartDialog.showToast('检查更新失败，Release 数据格式异常');
      }
      return;
    }
    final createdAt = item['created_at'];
    if (createdAt is! String || createdAt.isEmpty) {
      if (!isAuto) {
        SmartDialog.showToast('检查更新失败，Release 时间缺失');
      }
      return;
    }
    final latest = DateTime.tryParse(createdAt)?.millisecondsSinceEpoch;
    if (latest == null) {
      if (!isAuto) {
        SmartDialog.showToast('检查更新失败，Release 时间格式异常');
      }
      return;
    }
    if (BuildConfig.buildTime >= latest ~/ 1000) {
      if (!isAuto) {
        SmartDialog.showToast('已是最新版本');
      }
    } else {
      SmartDialog.show(
        animationType: SmartAnimationType.centerFade_otherSlide,
        builder: (context) {
          final colorScheme = ColorScheme.of(context);
          Widget downloadBtn(String text, {String? ext}) => TextButton(
            onPressed: () => onDownload(item, ext: ext),
            child: Text(text),
          );
          return AlertDialog(
            title: const Text('🎉 发现新版本 '),
            content: SizedBox(
              height: 280,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${item['tag_name']}',
                      style: const TextStyle(fontSize: 20),
                    ),
                    const SizedBox(height: 8),
                    Text('${item['body']}'),
                    TextButton(
                      onPressed: () => PageUtils.launchURL(
                        '${Constants.upstreamSourceCodeUrl}/commits/main',
                      ),
                      child: Text(
                        "点此查看完整更新(即commit)内容",
                        style: TextStyle(color: colorScheme.primary),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              if (isAuto)
                TextButton(
                  onPressed: () {
                    SmartDialog.dismiss();
                    GStorage.setting.put(SettingBoxKey.autoUpdate, false);
                  },
                  child: Text(
                    '不再提醒',
                    style: TextStyle(color: colorScheme.outline),
                  ),
                ),
              TextButton(
                onPressed: SmartDialog.dismiss,
                child: Text(
                  '取消',
                  style: TextStyle(color: colorScheme.outline),
                ),
              ),
              if (Platform.isWindows) ...[
                downloadBtn('zip', ext: 'zip'),
                downloadBtn('exe', ext: 'exe'),
              ] else if (Platform.isLinux) ...[
                downloadBtn('rpm', ext: 'rpm'),
                downloadBtn('deb', ext: 'deb'),
                downloadBtn('targz', ext: 'tar.gz'),
              ] else
                downloadBtn('Github'),
            ],
          );
        },
      );
    }
  }

  static List<Map> _stableReleases(List data) {
    final entries = <({Map release, DateTime published})>[];
    for (final item in data) {
      if (item is! Map) continue;
      if (item['draft'] == true || item['prerelease'] == true) continue;
      final published = _publishedTime(item);
      if (published == null) continue;
      entries.add((release: item, published: published));
    }
    entries.sort((a, b) => b.published.compareTo(a.published));
    return [for (final entry in entries) entry.release];
  }

  static DateTime? _publishedTime(Map release) {
    final value = release['published_at'];
    if (value is String && value.isNotEmpty) {
      return DateTime.tryParse(value);
    }
    return null;
  }

  static String? _releaseTag(Map release) {
    final tag = release['tag_name'];
    if (tag is String && tag.isNotEmpty) return tag;
    return null;
  }

  static String? _releaseName(Map release) {
    final name = release['name'];
    if (name is String && name.trim().isNotEmpty) return name.trim();
    return _releaseTag(release);
  }

  static Map? _findWindowsZipAsset(Map release) {
    final assets = release['assets'];
    if (assets is! List) return null;
    for (final asset in assets) {
      if (asset is! Map) continue;
      final name = asset['name'];
      final url = asset['browser_download_url'];
      if (name is! String || url is! String || url.isEmpty) continue;
      final lower = name.toLowerCase();
      if (!lower.endsWith('.zip')) continue;
      if (lower.contains('windows') ||
          lower.contains('desktop') ||
          _windowsAssetPattern.hasMatch(lower)) {
        return asset;
      }
    }
    return null;
  }

  static void _showWindowsUpdateDialog(
    Map release,
    String tag,
    VoidCallback onShown,
  ) {
    final name = release['name'];
    final displayName = name is String && name.trim().isNotEmpty
        ? name.trim()
        : tag;
    final body = release['body'];
    final notes = body is String ? body.trim() : '';
    final htmlUrl = release['html_url'];
    final releaseUrl = htmlUrl is String && htmlUrl.isNotEmpty
        ? htmlUrl
        : '${Constants.sourceCodeUrl}/releases/tag/${Uri.encodeComponent(tag)}';
    final zipAsset = _findWindowsZipAsset(release);
    final zipUrl = zipAsset?['browser_download_url'];
    final downloadUrl = zipUrl is String && zipUrl.isNotEmpty ? zipUrl : null;

    try {
      SmartDialog.show(
        animationType: SmartAnimationType.centerFade_otherSlide,
        builder: (_) => _WindowsUpdateDialog(
          displayName: displayName,
          tag: tag,
          notes: notes,
          releaseUrl: releaseUrl,
          downloadUrl: downloadUrl,
          onShown: onShown,
        ),
      ).catchError((Object _) => null);
    } catch (_) {
      // 调度失败时不写 tag，下一次启动仍会重试，避免永久跳过。
    }
  }

  static void _showLatestVersionDialog() {
    try {
      SmartDialog.show(
        animationType: SmartAnimationType.centerFade_otherSlide,
        builder: (context) {
          final colorScheme = ColorScheme.of(context);
          return AlertDialog(
            title: const Text('最新版本'),
            content: const Text('当前已是最新版本'),
            actions: [
              TextButton(
                onPressed: SmartDialog.dismiss,
                child: Text(
                  '确定',
                  style: TextStyle(color: colorScheme.primary),
                ),
              ),
            ],
          );
        },
      ).catchError((Object _) => null);
    } catch (_) {
      // 不阻塞；不写入任何已提醒状态。
    }
  }

  static void _showManualUpdateUnavailable(String message) {
    try {
      SmartDialog.dismiss();
      SmartDialog.show(
        animationType: SmartAnimationType.centerFade_otherSlide,
        builder: (context) {
          final colorScheme = ColorScheme.of(context);
          return AlertDialog(
            title: const Text('无法检查更新'),
            content: Text(message),
            actions: [
              TextButton(
                onPressed: () => PageUtils.launchURL(
                  '${Constants.sourceCodeUrl}/releases',
                ),
                child: Text(
                  '打开 Release 页面',
                  style: TextStyle(color: colorScheme.primary),
                ),
              ),
              TextButton(
                onPressed: SmartDialog.dismiss,
                child: Text(
                  '取消',
                  style: TextStyle(color: colorScheme.outline),
                ),
              ),
            ],
          );
        },
      ).catchError((Object _) => null);
    } catch (_) {
      // 不阻塞启动，也不写入任何已提醒状态。
    }
  }

  // 下载适用于当前系统的安装包（非 Windows 平台保留原逻辑）
  static Future<void> onDownload(Map data, {String? ext}) async {
    SmartDialog.dismiss();
    try {
      void download(String plat) {
        final assets = data['assets'];
        if (assets is! List || assets.isEmpty) return;
        for (final asset in assets) {
          if (asset is! Map) continue;
          final name = asset['name'];
          final url = asset['browser_download_url'];
          if (name is! String || url is! String || url.isEmpty) continue;
          if (name.contains(plat) &&
              (ext == null || ext.isEmpty ? true : name.endsWith(ext))) {
            PageUtils.launchURL(url);
            return;
          }
        }
        throw UnsupportedError('platform not found: $plat');
      }

      if (Platform.isAndroid) {
        // 获取设备信息
        AndroidDeviceInfo androidInfo = await DeviceInfoPlugin().androidInfo;
        // [arm64-v8a]
        download(androidInfo.supportedAbis.first);
      } else {
        download(Platform.operatingSystem);
      }
    } catch (e) {
      if (kDebugMode) debugPrint('download error: $e');
      PageUtils.launchURL('$_releaseSourceCodeUrl/releases/latest');
    }
  }
}

class _WindowsUpdateDialog extends StatefulWidget {
  const _WindowsUpdateDialog({
    required this.displayName,
    required this.tag,
    required this.notes,
    required this.releaseUrl,
    required this.downloadUrl,
    required this.onShown,
  });

  final String displayName;
  final String tag;
  final String notes;
  final String releaseUrl;
  final String? downloadUrl;
  final VoidCallback onShown;

  @override
  State<_WindowsUpdateDialog> createState() => _WindowsUpdateDialogState();
}

class _WindowsUpdateDialogState extends State<_WindowsUpdateDialog> {
  @override
  void initState() {
    super.initState();
    // SmartDialog.show 返回的 Future 默认在弹窗关闭时才完成，不能用来
    // 判断“已显示”。这里以弹窗组件实际挂载到树上的首帧作为成功依据。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        widget.onShown();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final downloadUrl = widget.downloadUrl;
    return AlertDialog(
      title: const Text('🎉 发现新版本'),
      content: SizedBox(
        height: 280,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '当前版本：${AppVersion.current}',
                style: TextStyle(
                  fontSize: 13,
                  color: colorScheme.outline,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '可用版本：${widget.tag}',
                style: const TextStyle(fontSize: 18),
              ),
              if (widget.displayName != widget.tag) ...[
                const SizedBox(height: 4),
                Text(
                  widget.displayName,
                  style: TextStyle(
                    fontSize: 13,
                    color: colorScheme.outline,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Text(widget.notes.isEmpty ? '该版本未提供更新说明' : widget.notes),
            ],
          ),
        ),
      ),
      actions: [
        if (downloadUrl != null)
          TextButton(
            onPressed: () => PageUtils.launchURL(downloadUrl),
            child: const Text('下载 ZIP'),
          ),
        TextButton(
          onPressed: () => PageUtils.launchURL(widget.releaseUrl),
          child: Text(
            '打开 Release 页面',
            style: TextStyle(color: colorScheme.primary),
          ),
        ),
        TextButton(
          onPressed: SmartDialog.dismiss,
          child: Text(
            '跳过此版本',
            style: TextStyle(color: colorScheme.outline),
          ),
        ),
      ],
    );
  }
}

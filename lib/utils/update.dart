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
import 'package:PiliPlus/utils/update/release.dart';
import 'package:PiliPlus/utils/update/version.dart';
import 'package:PiliPlus/utils/update/windows_asset.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kDebugMode, visibleForTesting;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

abstract final class Update {
  /// 防止启动自动检查与手动检查并发请求/重复弹窗。
  static bool _checking = false;

  static bool get _isWindows => Platform.isWindows;

  static String get _releaseSourceCodeUrl =>
      _isWindows ? Constants.sourceCodeUrl : Constants.upstreamSourceCodeUrl;

  /// 本地版本优先使用运行期 EXE 版本；旧构建缺少 buildMode/tag/time 时
  /// 继续用 AppVersion / versionName / releaseTag 兜底，不把旧元数据当成
  /// 更新检查的硬阻断条件。
  static UpdateVersion? _resolveLocalVersion() {
    return UpdateVersion.resolveLocal(
      appVersion: AppVersion.current,
      buildVersion: BuildConfig.versionName,
      releaseTag: BuildConfig.releaseTag,
    );
  }

  @visibleForTesting
  static bool sameVersionForTest(String a, String b) {
    final left = UpdateVersion.tryParse(a);
    final right = UpdateVersion.tryParse(b);
    return left != null && right != null && left.isSameAs(right);
  }

  // 检查更新
  static Future<void> checkUpdate([bool isAuto = true]) async {
    if (kDebugMode) return;
    if (_checking) {
      if (!isAuto) {
        SmartDialog.showToast('正在检查更新，请稍候');
      }
      return;
    }

    final localVersion = _isWindows ? _resolveLocalVersion() : null;
    if (_isWindows && localVersion == null) {
      if (!isAuto) {
        _showManualUpdateUnavailable(
          '当前构建无法解析本地版本号，无法安全判断是否有新版本。',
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
        _checkWindowsUpdate(data, localVersion!, isAuto);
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

  // Windows 桌面版：稳定 Release、语义版本比较
  static void _checkWindowsUpdate(
    List data,
    UpdateVersion localVersion,
    bool isAuto,
  ) {
    final catalog = ReleaseCatalog.fromApi(data);
    if (catalog.hasConflict) {
      if (!isAuto) {
        _showManualUpdateUnavailable(
          '正式版本 ${catalog.conflictVersion} 存在多个 Release，无法安全选择。',
        );
      }
      return;
    }

    final latest = catalog.latest;
    if (latest == null) {
      if (!isAuto) {
        _showManualUpdateUnavailable('暂无可用的正式版本。');
      }
      return;
    }

    final decision = UpdateVersion.decide(localVersion, latest.version);
    switch (decision) {
      case UpdateDecision.upToDate:
        if (!isAuto) {
          _showLatestVersionDialog();
        }
        return;
      case UpdateDecision.unknown:
        if (!isAuto) {
          _showManualUpdateUnavailable('无法确认远端版本。');
        }
        return;
      case UpdateDecision.updateAvailable:
        break;
    }

    if (isAuto) {
      final lastTag = GStorage.setting.get(
        SettingBoxKey.updateLastNotifiedTag,
      );
      if (lastTag == latest.tag) return;
    }

    _showWindowsUpdateDialog(
      latest,
      () => unawaited(
        GStorage.setting
            .put(SettingBoxKey.updateLastNotifiedTag, latest.tag)
            .catchError((Object _) {}),
      ),
    );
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

  @visibleForTesting
  static Map? windowsZipAssetForTest(Map release) {
    final tag = release['tag_name'];
    if (tag is! String) return null;
    final version = UpdateVersion.parseReleaseTag(tag);
    if (version == null) return null;
    final selection = WindowsAssetSelector.select(version, release['assets']);
    return selection.asset;
  }

  static void _showWindowsUpdateDialog(
    ReleaseInfo release,
    VoidCallback onShown,
  ) {
    final displayName = release.name;
    final notes = release.body;
    final releaseUrl =
        release.htmlUrl ??
        '${Constants.sourceCodeUrl}/releases/tag/${Uri.encodeComponent(release.tag)}';
    final selection = WindowsAssetSelector.select(
      release.version,
      release.assets,
    );
    final zipUrl = selection.asset?['browser_download_url'];
    final downloadUrl = zipUrl is String && zipUrl.isNotEmpty ? zipUrl : null;
    final downloadNotice = switch (selection.status) {
      WindowsAssetStatus.ambiguous =>
        '发现多个匹配的 Windows ZIP，无法安全选择，请打开 Release 页面手动下载。',
      WindowsAssetStatus.none =>
        '该 Release 未提供可识别的 Windows ZIP，请打开 Release 页面查看。',
      WindowsAssetStatus.selected => null,
    };

    try {
      SmartDialog.show(
        animationType: SmartAnimationType.centerFade_otherSlide,
        builder: (_) => _WindowsUpdateDialog(
          displayName: displayName,
          tag: release.tag,
          notes: notes,
          releaseUrl: releaseUrl,
          downloadUrl: downloadUrl,
          downloadNotice: downloadNotice,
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
    required this.downloadNotice,
    required this.onShown,
  });

  final String displayName;
  final String tag;
  final String notes;
  final String releaseUrl;
  final String? downloadUrl;
  final String? downloadNotice;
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
              if (widget.downloadNotice != null) ...[
                const SizedBox(height: 10),
                Text(
                  widget.downloadNotice!,
                  style: TextStyle(
                    fontSize: 12,
                    color: colorScheme.outline,
                  ),
                ),
              ],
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

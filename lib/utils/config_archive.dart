import 'dart:async';
import 'dart:convert';
import 'dart:io' show File;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:PiliPlus/build_config.dart';
import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show ReplyInfo;
import 'package:PiliPlus/grpc/reply.dart';
import 'package:PiliPlus/pages/search/controller.dart';
import 'package:PiliPlus/services/download/download_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart' show LoginAccount;
import 'package:PiliPlus/utils/device_utils.dart';
import 'package:PiliPlus/utils/font_utils.dart';
import 'package:PiliPlus/utils/global_data.dart';
import 'package:PiliPlus/utils/parse_int.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:archive/archive.dart';
import 'package:get/get.dart';

class ImportResult {
  const ImportResult({required this.applied, this.message});

  final bool applied;
  final String? message;
}

abstract final class ConfigArchive {
  static const String metaFileName = 'meta.json';
  static const String settingFileName = 'setting.json';
  static const String accountFileName = 'account.json';
  static const String blacklistFileName = 'blacklist.json';
  static const String replyFileName = 'reply.json';
  static const String searchFileName = 'search.json';
  static const String fontFileName = FontUtils.kFontName;

  static const String _type = 'data_archive';
  static const int _majorVersion = 1;
  static const int _minorVersion = 0;
  static const String _searchCacheKey = 'cacheList';
  static const int _maxTotalBytes = 64 * 1024 * 1024;
  static const int _maxFiles = 32;

  static const Set<String> _allowedFiles = {
    settingFileName,
    accountFileName,
    blacklistFileName,
    replyFileName,
    searchFileName,
    fontFileName,
  };

  static void export(OutputStream stream, {bool includeAccount = false}) {
    final zip = ZipEncoder()
      ..startEncode(stream)
      ..add(ArchiveFile.string(settingFileName, GStorage.exportAllSettings()))
      ..add(ArchiveFile.string(blacklistFileName, _exportBlacklist()));

    if (includeAccount) {
      zip.add(ArchiveFile.string(accountFileName, _exportAccount()));
    }

    final reply = _exportReply();
    if (reply != null) {
      zip.add(ArchiveFile.string(replyFileName, reply));
    }

    if (FontUtils.fontFile.existsSync()) {
      zip.add(
        ArchiveFile.stream(
          fontFileName,
          InputFileStream(FontUtils.fontFile.path),
        ),
      );
    }

    zip
      ..add(ArchiveFile.string(searchFileName, _exportSearch()))
      ..add(ArchiveFile.string(metaFileName, _buildMeta(includeAccount)))
      ..endEncode();
  }

  static Future<ImportResult?> import(
    Uint8List bytes, {
    required Future<bool> Function(String warning) onWarning,
    Future<bool> Function()? onConfirm,
  }) async {
    if (bytes.length > _maxTotalBytes) {
      throw UnsupportedError('数据包过大');
    }

    final archive = ZipDecoder().decodeBytes(bytes);
    final metaFile = archive.find(metaFileName);
    if (metaFile == null) {
      throw UnsupportedError('不是有效的数据包（缺少 $metaFileName）');
    }
    final meta = jsonDecode(utf8.decode(metaFile.content));
    if (meta is! Map || meta['type'] != _type) {
      throw UnsupportedError('不是有效的数据包');
    }

    final format = _parseFormat(meta['formatVersion']);
    if (format == null) {
      throw UnsupportedError('不是有效的数据包（缺少合法的 formatVersion）');
    }
    if (format.major > _majorVersion) {
      throw UnsupportedError(
        '数据包格式过新（${format.toVersionString()}），请升级应用后再导入',
      );
    }

    final warning = _warningOf(meta);
    if (warning != null && !await onWarning(warning)) {
      return const ImportResult(applied: false);
    }
    if (onConfirm != null && !await onConfirm()) {
      return const ImportResult(applied: false);
    }

    final files = <String, Uint8List>{};
    final names = <String>{};
    var totalBytes = 0;
    for (final file in archive.files) {
      if (!file.isFile || file.name == metaFileName) continue;
      final name = file.name;
      if (name.contains('/') ||
          name.contains('\\') ||
          name.contains('..') ||
          !_allowedFiles.contains(name) ||
          !names.add(name)) {
        throw UnsupportedError('数据包包含非法文件：$name');
      }
      totalBytes += file.size;
      if (totalBytes > _maxTotalBytes || names.length > _maxFiles) {
        throw UnsupportedError('数据包过大');
      }
      files[name] = file.content;
    }

    final snapshot = _Snapshot.capture();
    var fontRestored = false;
    try {
      if (files[settingFileName] case final data?) {
        await _importSettings(data);
      }
      if (files[accountFileName] case final data?) {
        await Accounts.importJsonAccount(
          jsonDecode(utf8.decode(data)) as Map<String, dynamic>,
        );
      }
      if (files[blacklistFileName] case final data?) {
        _importBlacklist(jsonDecode(utf8.decode(data)));
      }
      if (files[replyFileName] case final data?) {
        _importReply(jsonDecode(utf8.decode(data)));
      }
      if (files[searchFileName] case final data?) {
        _importSearch(jsonDecode(utf8.decode(data)));
      }
      if (files[fontFileName] case final data?) {
        await _importFont(data);
        fontRestored = true;
      }
    } catch (e) {
      await snapshot.restore();
      rethrow;
    }

    _refreshRuntimeCache();
    return ImportResult(
      applied: true,
      message: fontRestored ? '自定义字体需重启应用后生效' : null,
    );
  }

  static Future<void> _importFont(Uint8List bytes) async {
    if (bytes.isEmpty) throw UnsupportedError('字体文件为空');
    final family = GStorage.setting.get(SettingBoxKey.appFont);
    if (family is! String || !family.contains('/')) {
      throw UnsupportedError('无法获取字体名称');
    }
    await ui.loadFontFromList(bytes, fontFamily: family);
    final tmp = File('${FontUtils.fontFile.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    if (FontUtils.fontFile.existsSync()) {
      FontUtils.fontFile.deleteSync();
    }
    await tmp.rename(FontUtils.fontFile.path);
    FontUtils.appFont = (fontFamily: family, isCustom: true);
  }

  static String? _warningOf(Map meta) {
    final warnings = StringBuffer();
    final format = _parseFormat(meta['formatVersion']);
    if (format != null &&
        format.major == _majorVersion &&
        format.minor > _minorVersion) {
      warnings.writeln(
        '此数据包使用更新的归档格式（${format.toVersionString()}），部分数据可能无法识别',
      );
    }
    final sourceApp = meta['appName'];
    if (sourceApp != Constants.appName) {
      warnings.writeln('此数据包来自「$sourceApp」，与当前应用不同，可能不完全兼容');
    }
    final packageCode = safeToInt(meta['versionCode']);
    if (packageCode != null && packageCode > BuildConfig.versionCode) {
      final versionName = meta['versionName'];
      warnings.writeln(
        '此数据包来自更新版本（v$versionName，构建号 $packageCode），'
        '当前应用较旧（v${BuildConfig.versionName}，构建号 ${BuildConfig.versionCode}），'
        '部分数据可能无法正确还原',
      );
    }
    return warnings.isEmpty ? null : warnings.toString();
  }

  static VersionCode? _parseFormat(Object? value) {
    if (value is int) return VersionCode(value);
    if (value is List && value.length >= 2) {
      final major = safeToInt(value[0]);
      final minor = safeToInt(value[1]);
      if (major != null && minor != null) {
        return VersionCode.fromMajorMinor(major, minor);
      }
    }
    return null;
  }

  static String _exportAccount() => jsonEncode(Accounts.account.toMap());

  static String _exportBlacklist() => jsonEncode(Pref.blackMids.toList());

  static String? _exportReply() {
    final box = GStorage.reply;
    if (box == null) return null;
    return jsonEncode(
      box.values.map((e) => ReplyInfo.fromBuffer(e).toProto3Json()).toList(),
    );
  }

  static String _exportSearch() {
    final list = GStorage.historyWord.get(_searchCacheKey);
    return jsonEncode(list ?? const <String>[]);
  }

  static String _buildMeta(bool includeAccount) => jsonEncode({
    'type': _type,
    'formatVersion': const VersionCode.fromMajorMinor(
      _majorVersion,
      _minorVersion,
    ),
    'appName': Constants.appName,
    'versionCode': BuildConfig.versionCode,
    'versionName': BuildConfig.versionName,
    'commitHash': BuildConfig.commitHash,
    'buildTime': BuildConfig.buildTime,
    'platform': DeviceUtils.platformName,
    'exportTime': DateTime.now().toIso8601String(),
    'files': [
      settingFileName,
      if (includeAccount) accountFileName,
      blacklistFileName,
      if (GStorage.reply != null) replyFileName,
      searchFileName,
      if (FontUtils.fontFile.existsSync()) fontFileName,
    ],
  });

  static Future<void> _importSettings(Uint8List data) async {
    final map = jsonDecode(utf8.decode(data));
    if (map is! Map ||
        map[GStorage.setting.name] is! Map ||
        map[GStorage.video.name] is! Map) {
      throw ArgumentError('设置数据格式不正确');
    }
    await GStorage.importAllJsonSettings(
      Map<String, dynamic>.from(map),
    );
  }

  static void _importBlacklist(Object? data) {
    final list = data as List;
    final set = GlobalData().blackMids
      ..clear()
      ..addAll(Set<int>.from(list));
    Pref.blackMids = set;
  }

  static void _importReply(Object? data) {
    final box = GStorage.reply;
    if (box == null) return;
    final list = data as List;
    box.putAll({
      for (final e in list)
        e['id'].toString(): (ReplyInfo.create()..mergeFromProto3Json(e))
            .writeToBuffer(),
    });
  }

  static void _importSearch(Object? data) {
    final history = List<String>.from(data as List);
    GStorage.historyWord.put(_searchCacheKey, history);
    if (Get.isRegistered<BaseSearchController>()) {
      Get.find<BaseSearchController>().historyList.assignAll(history);
    }
  }

  static void _refreshRuntimeCache() {
    ReplyGrpc.blockAtOnlyReply = Pref.blockAtOnlyReply;
    ReplyGrpc.blockReplyAtCount = Pref.blockReplyAtCount;
    if (Get.isRegistered<DownloadService>()) {
      Get.find<DownloadService>().cachePlayInfo = Pref.cachePlayInfo;
    }
  }
}

class _Snapshot {
  _Snapshot({
    required this.setting,
    required this.video,
    required this.account,
    required this.blacklist,
    required this.reply,
    required this.search,
    required this.font,
  });

  final Map<dynamic, dynamic> setting;
  final Map<dynamic, dynamic> video;
  final Map<dynamic, LoginAccount> account;
  final Set<int> blacklist;
  final Map<dynamic, Uint8List>? reply;
  final Object? search;
  final Uint8List? font;

  factory _Snapshot.capture() => _Snapshot(
    setting: Map<dynamic, dynamic>.from(GStorage.setting.toMap()),
    video: Map<dynamic, dynamic>.from(GStorage.video.toMap()),
    account: Map<dynamic, LoginAccount>.from(Accounts.account.toMap()),
    blacklist: Set<int>.from(Pref.blackMids),
    reply: GStorage.reply == null
        ? null
        : Map<dynamic, Uint8List>.from(GStorage.reply!.toMap()),
    search: GStorage.historyWord.get('cacheList'),
    font: FontUtils.fontFile.existsSync()
        ? FontUtils.fontFile.readAsBytesSync()
        : null,
  );

  Future<void> restore() async {
    try {
      await GStorage.setting.clear();
      await GStorage.setting.putAll(setting);
      await GStorage.video.clear();
      await GStorage.video.putAll(video);
      await Accounts.account.clear();
      await Accounts.account.putAll(account);
      await Accounts.refresh();
      final set = GlobalData().blackMids
        ..clear()
        ..addAll(blacklist);
      Pref.blackMids = set;
      if (GStorage.reply != null && reply != null) {
        await GStorage.reply!.clear();
        await GStorage.reply!.putAll(reply!);
      }
      GStorage.historyWord.put('cacheList', search ?? const <String>[]);
      if (font != null) {
        FontUtils.fontFile.writeAsBytesSync(font!);
      } else if (FontUtils.fontFile.existsSync()) {
        FontUtils.fontFile.deleteSync();
      }
    } catch (_) {
      // 回滚本身失败时保留原始异常，避免掩盖导入错误。
    }
  }
}

extension type VersionCode(int _version) {
  int get major => _version >>> 16;
  int get minor => _version & 0xFFFF;

  const VersionCode.fromMajorMinor(int major, int minor)
    : _version = (major << 16) | minor;

  String toVersionString() => '$major.$minor';
}

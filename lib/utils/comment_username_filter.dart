import 'dart:convert';
import 'dart:math';

import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show ReplyInfo;
import 'package:PiliPlus/models/user/comment_username_rule.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';

/// 可接收用户名规则变更通知的评论列表控制器。
///
/// 使用弱引用登记，避免已销毁的控制器被静态监听表强引用。
abstract interface class CommentUsernameFilterRefreshable {
  void onUsernameFilterRulesChanged();
}

/// 用户名过滤规则的本地存储。
///
/// 复用现有 `setting` box，值是一个带版本号的 JSON 字符串：
/// `{"v":1,"rules":[{"id":"...","type":"keyword","pattern":"...","enabled":true}]}`。
///
/// - 不注册 Hive TypeAdapter，避免像 `RuleFilterAdapter.read` 那样在读取时
///   编译正则而抛异常；
/// - 每次读取都做防御式解析，坏数据整体降级为空规则；
/// - 不做进程内缓存，配置导入 / WebDAV 恢复 / 手动改库后立即生效。
abstract final class CommentUsernameFilterStore {
  static const _version = 1;

  /// 规则写入后的变更回调：已打开的评论列表据此刷新，
  /// 使「停用/删除规则后立即恢复显示」在返回评论区时成立。
  static final List<WeakReference<CommentUsernameFilterRefreshable>>
  _listeners = <WeakReference<CommentUsernameFilterRefreshable>>[];

  static void addChangeListener(CommentUsernameFilterRefreshable listener) {
    _listeners.add(WeakReference(listener));
  }

  static List<CommentUsernameRule> loadAll() {
    final raw = GStorage.setting.get(
      SettingBoxKey.commentUsernameFilterRules,
    );
    if (raw is! String || raw.isEmpty) return const <CommentUsernameRule>[];
    return tryDecode(raw);
  }

  /// 解析失败、结构不符或单条规则非法时安全降级，绝不抛出。
  static List<CommentUsernameRule> tryDecode(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const <CommentUsernameRule>[];
      final rules = decoded['rules'];
      if (rules is! List) return const <CommentUsernameRule>[];

      final result = <CommentUsernameRule>[];
      final ids = <String>{};
      for (final item in rules) {
        final rule = CommentUsernameRule.tryFromJson(item);
        // 相同 id 的重复规则只保留第一条，避免编辑/删除时定位歧义。
        if (rule != null && ids.add(rule.id)) {
          result.add(rule);
        }
      }
      return result;
    } catch (_) {
      return const <CommentUsernameRule>[];
    }
  }

  static String encodeRules(Iterable<CommentUsernameRule> rules) {
    return jsonEncode({
      'v': _version,
      'rules': [for (final rule in rules) rule.toJson()],
    });
  }

  static Future<void> saveAll(List<CommentUsernameRule> rules) async {
    await GStorage.setting.put(
      SettingBoxKey.commentUsernameFilterRules,
      encodeRules(rules),
    );
    // 顺带清理已被 GC 的弱引用，避免监听表随时间增长。
    _listeners.removeWhere((ref) => ref.target == null);
    for (final ref in List<WeakReference<CommentUsernameFilterRefreshable>>.of(
      _listeners,
    )) {
      final listener = ref.target;
      if (listener == null) continue;
      try {
        listener.onUsernameFilterRulesChanged();
      } catch (_) {
        // 单个监听者异常不影响规则保存与其他监听者。
      }
    }
  }

  static String newId() {
    return '${DateTime.now().microsecondsSinceEpoch}-'
        '${Random().nextInt(1 << 30)}';
  }
}

/// 用户名规则校验：语法、长度、明显的危险结构。
///
/// Dart 的 [RegExp] 没有执行超时参数，因此这里不做「运行时超时」承诺，
/// 而是在保存阶段拒绝非法与明显高风险表达式；运行时另有 try/catch 兜底。
abstract final class CommentUsernameRuleValidator {
  /// 关键词最大长度。
  static const int maxKeywordLength = 100;

  /// 正则源码最大长度。
  static const int maxRegexLength = 200;

  /// 返回 null 表示校验通过，否则返回可直接展示给用户的错误文案。
  static String? validate(CommentUsernameRuleType type, String pattern) {
    final value = pattern.trim();
    if (value.isEmpty) return '规则内容不能为空';

    if (type == CommentUsernameRuleType.keyword) {
      if (value.length > maxKeywordLength) {
        return '关键词过长（最多 $maxKeywordLength 个字符）';
      }
      return null;
    }

    if (value.length > maxRegexLength) {
      return '正则过长（最多 $maxRegexLength 个字符）';
    }
    try {
      RegExp(value);
    } on FormatException catch (e) {
      return '正则语法错误：${e.message}';
    } catch (e) {
      return '正则语法错误：$e';
    }
    return _riskyRegexReason(value);
  }

  /// 扫描明显可能造成灾难性回溯的结构：
  /// - 组内已含量词，组外再叠加 `*` / `+` / `{m,}`（如 `(a+)+`、`(a*)*`）；
  /// - 重复次数过大（如 `{1,100000}`）。
  ///
  /// 这是启发式检查，不覆盖所有慢正则（如交替分支重叠），
  /// 因此运行时仍需 fail-open 兜底。
  static String? _riskyRegexReason(String pattern) {
    const nestedQuantifier = '存在嵌套量词（如 (a+)+），可能造成匹配卡顿，请调整';
    const hugeRepeat = '重复次数过大，可能造成匹配卡顿，请调整';

    // 每个打开中的分组：其顶层是否出现过量词。
    final groups = <bool>[];
    var currentGroupHasQuantifier = false;
    var lastClosedGroupHadQuantifier = false;
    var lastWasCloseGroup = false;
    var inCharClass = false;
    var escaped = false;

    for (var i = 0; i < pattern.length; i++) {
      final ch = pattern[i];
      if (escaped) {
        escaped = false;
        lastWasCloseGroup = false;
        continue;
      }
      if (ch == '\\') {
        escaped = true;
        lastWasCloseGroup = false;
        continue;
      }
      if (inCharClass) {
        if (ch == ']') inCharClass = false;
        lastWasCloseGroup = false;
        continue;
      }
      if (ch == '[') {
        inCharClass = true;
        lastWasCloseGroup = false;
        continue;
      }

      if (ch == '(') {
        groups.add(currentGroupHasQuantifier);
        currentGroupHasQuantifier = false;
        lastWasCloseGroup = false;
        continue;
      }

      if (ch == ')') {
        if (groups.isEmpty) {
          lastWasCloseGroup = false;
          continue;
        }
        lastClosedGroupHadQuantifier = currentGroupHasQuantifier;
        currentGroupHasQuantifier = groups.removeLast();
        lastWasCloseGroup = true;
        continue;
      }

      if (ch == '*' || ch == '+') {
        if (lastWasCloseGroup && lastClosedGroupHadQuantifier) {
          return nestedQuantifier;
        }
        currentGroupHasQuantifier = true;
        lastWasCloseGroup = false;
        continue;
      }

      if (ch == '?') {
        // `(?...)` 是分组类型前缀（?: / ?= / ?! / ?<...>），不是量词。
        if (i > 0 && pattern[i - 1] == '(') {
          lastWasCloseGroup = false;
          continue;
        }
        // `(...)?` 只是可选一次，不会形成嵌套回溯。
        currentGroupHasQuantifier = true;
        lastWasCloseGroup = false;
        continue;
      }

      if (ch == '{') {
        final end = pattern.indexOf('}', i + 1);
        // 非法/异常长的 `{...}` 交给 RegExp 语法校验处理。
        if (end == -1 || end - i > 12) {
          lastWasCloseGroup = false;
          continue;
        }
        final body = pattern.substring(i + 1, end);
        final parts = body.split(',');
        final min = int.tryParse(parts[0]);
        final max = parts.length > 1
            ? (parts[1].isEmpty ? null : int.tryParse(parts[1]))
            : min;
        if ((min != null && min > 100) || (max != null && max > 1000)) {
          return hugeRepeat;
        }
        final repeatsMoreThanOnce = max == null || max > 1;
        if (lastWasCloseGroup &&
            lastClosedGroupHadQuantifier &&
            repeatsMoreThanOnce) {
          return nestedQuantifier;
        }
        currentGroupHasQuantifier = true;
        lastWasCloseGroup = false;
        i = end;
        continue;
      }

      lastWasCloseGroup = false;
    }
    return null;
  }
}

/// 按评论作者用户名执行过滤的引擎。
///
/// 每次评论列表请求构造一次（读取并编译启用规则），
/// 单条正则编译/匹配失败只跳过该条规则，不影响其他规则。
class CommentUsernameFilter {
  CommentUsernameFilter._(this._keywords, this._regexps);

  /// 已全部转小写的关键词。
  final List<String> _keywords;

  /// 已编译的正则（大小写不敏感）。
  final List<RegExp> _regexps;

  bool get isActive => _keywords.isNotEmpty || _regexps.isNotEmpty;

  factory CommentUsernameFilter.fromRules(
    Iterable<CommentUsernameRule> rules,
  ) {
    final keywords = <String>[];
    final regexps = <RegExp>[];
    for (final rule in rules) {
      if (!rule.enabled) continue;
      switch (rule.type) {
        case CommentUsernameRuleType.keyword:
          keywords.add(rule.pattern.toLowerCase());
        case CommentUsernameRuleType.regex:
          try {
            regexps.add(RegExp(rule.pattern, caseSensitive: false));
          } catch (_) {
            // 坏数据（如导入的非法正则）只跳过该条规则。
          }
      }
    }
    return CommentUsernameFilter._(keywords, regexps);
  }

  /// 从本地设置加载；任何存储异常都降级为「无规则」。
  static CommentUsernameFilter load() {
    try {
      return CommentUsernameFilter.fromRules(
        CommentUsernameFilterStore.loadAll(),
      );
    } catch (_) {
      return CommentUsernameFilter.fromRules(const []);
    }
  }

  /// 该评论是否应被用户名规则隐藏。
  ///
  /// 作者信息缺失（无 member / 无 name / name 为空）时返回 false，
  /// 即数据缺失默认放行。
  bool shouldHide(ReplyInfo reply) {
    if (!isActive) return false;
    final name = _usernameOf(reply);
    if (name == null) return false;

    final lower = name.toLowerCase();
    for (final keyword in _keywords) {
      if (lower.contains(keyword)) return true;
    }
    for (final regexp in _regexps) {
      try {
        if (regexp.hasMatch(name)) return true;
      } catch (_) {
        // 单条规则异常不影响其他规则与整个列表。
      }
    }
    return false;
  }

  static String? _usernameOf(ReplyInfo reply) {
    if (!reply.hasMember()) return null;
    final member = reply.member;
    if (!member.hasName()) return null;
    final name = member.name;
    return name.isEmpty ? null : name;
  }
}

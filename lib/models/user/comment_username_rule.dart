/// 评论作者用户名过滤规则。
///
/// 仅用于「设置 → 屏蔽设置 → 用户名关键词/正则过滤」，
/// 与评论正文过滤（`banWordForReply`）互相独立。
library;

/// 用户名规则的匹配方式。
enum CommentUsernameRuleType {
  keyword('关键词'),
  regex('正则');

  const CommentUsernameRuleType(this.label);

  /// 设置页与弹窗中展示用的中文名称。
  final String label;

  static CommentUsernameRuleType? tryParse(Object? value) {
    if (value is! String) return null;
    for (final type in values) {
      if (type.name == value) return type;
    }
    return null;
  }
}

/// 单条用户名过滤规则。
///
/// 多条启用规则之间为 OR 关系；停用的规则不参与匹配。
class CommentUsernameRule {
  const CommentUsernameRule({
    required this.id,
    required this.type,
    required this.pattern,
    this.enabled = true,
  });

  /// 规则唯一标识，编辑/删除时用于定位，不受其他规则影响。
  final String id;

  final CommentUsernameRuleType type;

  /// 关键词（字面量）或正则表达式源码。
  final String pattern;

  final bool enabled;

  CommentUsernameRule copyWith({
    String? pattern,
    bool? enabled,
  }) {
    return CommentUsernameRule(
      id: id,
      type: type,
      pattern: pattern ?? this.pattern,
      enabled: enabled ?? this.enabled,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'type': type.name,
    'pattern': pattern,
    'enabled': enabled,
  };

  /// 防御式反序列化：任何字段不合法都返回 null，由调用方丢弃该条规则。
  static CommentUsernameRule? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final pattern = json['pattern'];
    final type = CommentUsernameRuleType.tryParse(json['type']);
    if (id is! String || id.isEmpty) return null;
    if (pattern is! String || pattern.isEmpty) return null;
    if (type == null) return null;
    final enabled = json['enabled'];
    return CommentUsernameRule(
      id: id,
      type: type,
      pattern: pattern,
      enabled: enabled is bool ? enabled : true,
    );
  }
}

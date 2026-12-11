import 'package:PiliPlus/models/user/comment_username_rule.dart';
import 'package:PiliPlus/utils/comment_username_filter.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// 在「设置 → 屏蔽设置」内打开用户名规则管理弹窗。
///
/// 规则管理保持在设置页内部（不新建独立页面），
/// 每次增删改/启停后立即写入 `setting` box，并通过 [onChanged] 刷新设置项副标题。
Future<void> showCommentUsernameFilterDialog(
  BuildContext context, {
  required CommentUsernameRuleType type,
  required VoidCallback onChanged,
}) {
  return showDialog<void>(
    context: context,
    builder: (context) =>
        _CommentUsernameFilterDialog(type: type, onChanged: onChanged),
  );
}

class _CommentUsernameFilterDialog extends StatefulWidget {
  const _CommentUsernameFilterDialog({
    required this.type,
    required this.onChanged,
  });

  final CommentUsernameRuleType type;
  final VoidCallback onChanged;

  @override
  State<_CommentUsernameFilterDialog> createState() =>
      _CommentUsernameFilterDialogState();
}

class _CommentUsernameFilterDialogState
    extends State<_CommentUsernameFilterDialog> {
  late List<CommentUsernameRule> _rules;

  @override
  void initState() {
    super.initState();
    _rules = CommentUsernameFilterStore.loadAll();
  }

  List<CommentUsernameRule> get _visibleRules =>
      _rules.where((rule) => rule.type == widget.type).toList(growable: false);

  Future<bool> _save() async {
    try {
      await CommentUsernameFilterStore.saveAll(_rules);
      return true;
    } catch (e) {
      SmartDialog.showToast('保存失败：$e');
      return false;
    }
  }

  Future<void> _upsert(CommentUsernameRule rule) async {
    final index = _rules.indexWhere((item) => item.id == rule.id);
    setState(() {
      final next = List<CommentUsernameRule>.of(_rules);
      if (index == -1) {
        next.add(rule);
      } else {
        next[index] = rule;
      }
      _rules = next;
    });
    // 先落库再刷新设置项副标题，避免副标题读到旧值。
    if (await _save()) widget.onChanged();
  }

  Future<void> _add() async {
    final rule = await _showEditRuleDialog();
    if (rule != null && mounted) await _upsert(rule);
  }

  Future<void> _edit(CommentUsernameRule rule) async {
    final result = await _showEditRuleDialog(initial: rule);
    if (result != null && mounted) await _upsert(result);
  }

  Future<void> _delete(CommentUsernameRule rule) async {
    final theme = Theme.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除该规则？'),
        content: Text(
          rule.pattern,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(
              '取消',
              style: TextStyle(color: theme.colorScheme.outline),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _rules = _rules.where((item) => item.id != rule.id).toList();
    });
    if (await _save() && mounted) widget.onChanged();
  }

  Future<CommentUsernameRule?> _showEditRuleDialog({
    CommentUsernameRule? initial,
  }) {
    return showDialog<CommentUsernameRule>(
      context: context,
      builder: (dialogContext) => _RuleEditorDialog(
        type: widget.type,
        initial: initial,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final media = MediaQuery.sizeOf(context);
    final rules = _visibleRules;
    final isRegex = widget.type == CommentUsernameRuleType.regex;

    return AlertDialog(
      constraints: const BoxConstraints(maxWidth: 420),
      title: Text('用户名${widget.type.label}过滤'),
      contentPadding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      content: SizedBox(
        width: double.maxFinite,
        child: rules.isEmpty
            ? Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isRegex ? Icons.code : Icons.text_fields,
                      size: 32,
                      color: colorScheme.outline,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      isRegex ? '还没有用户名正则规则' : '还没有用户名关键词规则',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colorScheme.outline,
                      ),
                    ),
                  ],
                ),
              )
            : ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: (media.height * .5).clamp(180.0, 420.0).toDouble(),
                ),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: rules.length,
                  separatorBuilder: (_, _) => Divider(
                    height: 1,
                    color: colorScheme.outline.withValues(alpha: .12),
                  ),
                  itemBuilder: (context, index) {
                    final rule = rules[index];
                    return _buildRuleTile(theme, rule);
                  },
                ),
              ),
      ),
      actionsPadding: const EdgeInsets.only(left: 16, right: 16, bottom: 8),
      actions: [
        TextButton.icon(
          onPressed: _add,
          icon: const Icon(Icons.add, size: 18),
          label: const Text('添加规则'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('完成'),
        ),
      ],
    );
  }

  Widget _buildRuleTile(ThemeData theme, CommentUsernameRule rule) {
    final colorScheme = theme.colorScheme;
    return Row(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  rule.pattern,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: rule.enabled
                        ? colorScheme.onSurface
                        : colorScheme.outline,
                  ),
                ),
                if (!rule.enabled)
                  Text(
                    '已停用',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colorScheme.outline,
                    ),
                  ),
              ],
            ),
          ),
        ),
        Transform.scale(
          scale: .8,
          child: Switch(
            value: rule.enabled,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onChanged: (value) => _upsert(rule.copyWith(enabled: value)),
          ),
        ),
        IconButton(
          tooltip: '编辑',
          visualDensity: VisualDensity.compact,
          iconSize: 20,
          icon: const Icon(Icons.edit_outlined),
          onPressed: () => _edit(rule),
        ),
        IconButton(
          tooltip: '删除',
          visualDensity: VisualDensity.compact,
          iconSize: 20,
          icon: const Icon(Icons.delete_outline),
          onPressed: () => _delete(rule),
        ),
      ],
    );
  }
}

class _RuleEditorDialog extends StatefulWidget {
  const _RuleEditorDialog({required this.type, this.initial});

  final CommentUsernameRuleType type;
  final CommentUsernameRule? initial;

  @override
  State<_RuleEditorDialog> createState() => _RuleEditorDialogState();
}

class _RuleEditorDialogState extends State<_RuleEditorDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial?.pattern ?? '',
  );
  String? _errorText;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final pattern = _controller.text.trim();
    final error = CommentUsernameRuleValidator.validate(widget.type, pattern);
    if (error != null) {
      setState(() => _errorText = error);
      return;
    }
    Navigator.of(context).pop(
      CommentUsernameRule(
        id: widget.initial?.id ?? CommentUsernameFilterStore.newId(),
        type: widget.type,
        pattern: pattern,
        enabled: widget.initial?.enabled ?? true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isRegex = widget.type == CommentUsernameRuleType.regex;
    return AlertDialog(
      constraints: const BoxConstraints(maxWidth: 420),
      title: Text(
        '${widget.initial == null ? '添加' : '编辑'}${widget.type.label}规则',
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isRegex
                ? '按评论作者昵称匹配正则表达式（不区分大小写，无需首尾 /），与评论正文过滤无关'
                : '评论作者昵称包含该关键词时隐藏评论（不区分大小写），与评论正文过滤无关',
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.outline,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            autofocus: true,
            minLines: 1,
            maxLines: 3,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(
              hintText: isRegex ? r'例如：^广告|推广$' : '例如：广告',
              errorText: _errorText,
              errorMaxLines: 3,
            ),
            onChanged: (_) {
              if (_errorText != null) {
                setState(() => _errorText = null);
              }
            },
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(
            '取消',
            style: TextStyle(color: theme.colorScheme.outline),
          ),
        ),
        TextButton(
          onPressed: _submit,
          child: const Text('保存'),
        ),
      ],
    );
  }
}

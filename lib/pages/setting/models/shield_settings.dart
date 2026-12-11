import 'package:PiliPlus/grpc/reply.dart';
import 'package:PiliPlus/models/user/comment_username_rule.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/pages/setting/widgets/comment_username_filter_dialog.dart';
import 'package:PiliPlus/utils/comment_username_filter.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

List<SettingsModel> get shieldSettings => [
  NormalModel(
    title: '用户名关键词过滤',
    getSubtitle: () => _usernameFilterSubtitle(CommentUsernameRuleType.keyword),
    leading: const Icon(Icons.text_fields),
    onTap: (context, setState) => showCommentUsernameFilterDialog(
      context,
      type: CommentUsernameRuleType.keyword,
      onChanged: setState,
    ),
  ),
  NormalModel(
    title: '用户名正则过滤',
    getSubtitle: () => _usernameFilterSubtitle(CommentUsernameRuleType.regex),
    leading: const Icon(Icons.code),
    onTap: (context, setState) => showCommentUsernameFilterDialog(
      context,
      type: CommentUsernameRuleType.regex,
      onChanged: setState,
    ),
  ),
  const SwitchModel(
    title: '屏蔽仅包含 @ 的评论',
    subtitle: '仅当评论内容只由 @ 和空白组成时屏蔽',
    leading: Icon(Icons.alternate_email),
    setKey: SettingBoxKey.blockAtOnlyReply,
    defaultVal: false,
    onChanged: _onBlockAtOnlyReplyChanged,
  ),
  const NormalModel(
    title: '按 @ 数量屏蔽评论',
    getSubtitle: _replyAtBlockSubtitle,
    leading: Icon(Icons.pin_outlined),
    onTap: _showReplyAtBlockDialog,
  ),
];

String _usernameFilterSubtitle(CommentUsernameRuleType type) {
  final rules = CommentUsernameFilterStore.loadAll()
      .where((rule) => rule.type == type)
      .toList(growable: false);
  if (rules.isEmpty) return '点击添加';
  final enabled = rules.where((rule) => rule.enabled).length;
  final preview = rules.map((rule) => rule.pattern).join('、');
  final shortPreview = preview.length > 32
      ? '${preview.substring(0, 32)}…'
      : preview;
  return '${rules.length} 条（启用 $enabled）：$shortPreview';
}

String _replyAtBlockSubtitle() {
  final count = Pref.blockReplyAtCount;
  if (count == null) return '禁用';
  return '屏蔽 $count 个 @ 及以上的评论';
}

void _onBlockAtOnlyReplyChanged(bool value) =>
    ReplyGrpc.blockAtOnlyReply = value;

Future<void> _showReplyAtBlockDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  var countStr = Pref.blockReplyAtCount?.toString() ?? '';

  void save([int? value]) {
    Get.back();
    ReplyGrpc.blockReplyAtCount = value;
    GStorage.setting
        .put(SettingBoxKey.blockReplyAtCount, value)
        .whenComplete(setState);
  }

  await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('屏蔽 @ 的数量'),
      content: TextFormField(
        autofocus: true,
        keyboardType: .number,
        initialValue: countStr,
        onChanged: (value) => countStr = value,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: const InputDecoration(hintText: '输入正整数，留空/点禁用取消'),
      ),
      actions: [
        TextButton(
          onPressed: save,
          child: const Text('禁用'),
        ),
        TextButton(
          onPressed: Get.back,
          child: Text(
            '取消',
            style: TextStyle(color: ColorScheme.of(context).outline),
          ),
        ),
        TextButton(
          onPressed: () {
            final count = int.tryParse(countStr);
            if (count == null || count <= 0) {
              SmartDialog.showToast('请输入大于 0 的数量');
              return;
            }
            save(count);
          },
          child: const Text('确认'),
        ),
      ],
    ),
  );
}

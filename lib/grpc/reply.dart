import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart';
import 'package:PiliPlus/grpc/bilibili/pagination.pb.dart';
import 'package:PiliPlus/grpc/grpc_req.dart';
import 'package:PiliPlus/grpc/url.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:fixnum/fixnum.dart';

abstract final class ReplyGrpc {
  static bool antiGoodsReply = Pref.antiGoodsReply;
  static bool blockAtOnlyReply = Pref.blockAtOnlyReply;
  static int? blockReplyAtCount = Pref.blockReplyAtCount;

  /// 安全编译评论正文正则。
  ///
  /// 本地设置/配置导入可能带入非法表达式；这里失败即视为「未启用」，
  /// 避免在 `ReplyGrpc` 首次使用时抛出 FormatException 影响评论加载。
  static (RegExp, bool) _safeReplyRegExp(String pattern) {
    if (pattern.isEmpty) return (RegExp(r'^$'), false);
    try {
      return (RegExp(pattern, caseSensitive: false), true);
    } catch (_) {
      return (RegExp(r'^$'), false);
    }
  }

  static final (RegExp, bool) _replyFilter = _safeReplyRegExp(
    Pref.banWordForReply,
  );
  static RegExp replyRegExp = _replyFilter.$1;
  static bool enableFilter = _replyFilter.$2;

  // static Future replyInfo({required int rpid}) {
  //   return _request(
  //     GrpcUrl.replyInfo,
  //     ReplyInfoReq(rpid: Int64(rpid)),
  //     ReplyInfoReply.fromBuffer,
  //     onSuccess: (response) => response.reply,
  //   );
  // }

  // ref BiliRoamingX
  static bool needRemoveGoodGrpc(ReplyInfo reply) {
    return (reply.content.urls.isNotEmpty &&
            reply.content.urls.values.any((url) {
              return url.hasExtra() &&
                  (url.extra.goodsCmControl == Int64.ONE ||
                      url.extra.hasGoodsItemId() ||
                      url.extra.hasGoodsPrefetchedCache());
            })) ||
        reply.content.message.contains(Constants.goodsUrlPrefix);
  }

  static bool _blockAtOnlyReply(ReplyInfo reply) {
    if (!blockAtOnlyReply) return false;

    final content = reply.content;
    final atNameToMid = content.atNameToMid;
    if (atNameToMid.isEmpty) return false;
    if (content.emotes.isNotEmpty || content.pictures.isNotEmpty) return false;

    final message = content.message;
    int start = 0;
    if (reply.root != reply.parent) {
      int? colon;
      for (int i = 0; i < message.length; i++) {
        if (message.codeUnitAt(i) == 0x3A /* `:` */ ) {
          colon = i;
          break;
        }
      }
      if (colon == null) return false;
      start = colon + 1;
    }

    bool hasAt = false;
    bool hasValidAt = false;
    final codeUnits = <int>[];

    bool flushAt() {
      if (codeUnits.isEmpty) return false;
      final name = String.fromCharCodes(codeUnits);
      codeUnits.clear();
      return atNameToMid.containsKey(name);
    }

    for (int i = start; i < message.length; i++) {
      final codeUnit = message.codeUnitAt(i);
      switch (codeUnit) {
        case 0x40: // `@`
          if (hasAt && !flushAt()) return false;
          hasAt = true;
        case 0x20: // ` `
        case 0xA: // `\n`
          if (hasAt) {
            if (!flushAt()) return false;
            hasAt = false;
            hasValidAt = true;
          }
        default:
          if (!hasAt) return false;
          codeUnits.add(codeUnit);
      }
    }
    if (hasAt) {
      if (!flushAt()) return false;
      hasValidAt = true;
    }
    return hasValidAt;
  }

  static bool _blockReplyAtCount(ReplyInfo reply) {
    return blockReplyAtCount != null &&
        reply.content.atNameToMid.length >= blockReplyAtCount!;
  }

  static bool needRemoveGrpc(ReplyInfo reply) {
    return _blockReplyAtCount(reply) ||
        _blockAtOnlyReply(reply) ||
        (enableFilter && replyRegExp.hasMatch(reply.content.message)) ||
        (antiGoodsReply && needRemoveGoodGrpc(reply));
  }

  static Future<LoadingState<MainListReply>> mainList({
    int type = 1,
    required int oid,
    required Mode mode,
    required String? offset,
    required Int64? cursorNext,
  }) async {
    final res = await GrpcReq.request(
      GrpcUrl.mainList,
      MainListReq(
        oid: Int64(oid),
        type: Int64(type),
        rpid: Int64.ZERO,
        cursor: CursorReq(
          mode: mode,
          next: cursorNext,
        ),
        // mode: mode,
        // pagination: offset == null ? null : FeedPagination(offset: offset),
      ),
      MainListReply.fromBuffer,
    );
    if (res case Success(:final response)) {
      // keyword filter
      if (response.hasUpTop()) {
        final topReply = response.upTop;
        if (needRemoveGrpc(topReply)) {
          response.clearUpTop();
        } else {
          topReply.replies.removeWhere(needRemoveGrpc);
        }
      }

      if (response.replies.isNotEmpty) {
        response.replies.removeWhere((item) {
          final hasMatch = needRemoveGrpc(item);
          if (!hasMatch && item.replies.isNotEmpty) {
            item.replies.removeWhere(needRemoveGrpc);
          }
          return hasMatch;
        });
      }
    }
    return res;
  }

  static Future<LoadingState<DetailListReply>> detailList({
    int type = 1,
    required int oid,
    required int root,
    required int rpid,
    required Mode mode,
    required String? offset,
  }) async {
    final res = await GrpcReq.request(
      GrpcUrl.detailList,
      DetailListReq(
        oid: Int64(oid),
        type: Int64(type),
        root: Int64(root),
        rpid: Int64(rpid),
        scene: DetailListScene.REPLY,
        mode: mode,
        pagination: offset == null ? null : FeedPagination(offset: offset),
      ),
      DetailListReply.fromBuffer,
    );
    return res..dataOrNull?.root.replies.removeWhere(needRemoveGrpc);
  }

  static Future<LoadingState<DialogListReply>> dialogList({
    int type = 1,
    required int oid,
    required int root,
    required int dialog,
    required String? offset,
  }) async {
    final res = await GrpcReq.request(
      GrpcUrl.dialogList,
      DialogListReq(
        oid: Int64(oid),
        type: Int64(type),
        root: Int64(root),
        dialog: Int64(dialog),
        pagination: offset == null ? null : FeedPagination(offset: offset),
      ),
      DialogListReply.fromBuffer,
    );
    return res..dataOrNull?.replies.removeWhere(needRemoveGrpc);
  }

  static Future<LoadingState<SearchItemReply>> searchItem({
    required int page,
    required SearchItemType itemType,
    required int oid,
    int type = 1,
    String? keyword,
  }) {
    return GrpcReq.request(
      GrpcUrl.searchItem,
      SearchItemReq(
        cursor: SearchItemCursorReq(
          next: Int64(page),
          itemType: itemType,
        ),
        oid: Int64(oid),
        type: Int64(type),
        keyword: keyword,
      ),
      SearchItemReply.fromBuffer,
    );
  }

  static Future<LoadingState<TranslateReplyResp>> translateReply({
    required Int64 type,
    required Int64 oid,
    required Int64 rpid,
  }) {
    return GrpcReq.request(
      GrpcUrl.translateReply,
      TranslateReplyReq(
        type: type,
        oid: oid,
        rpids: [rpid],
      ),
      TranslateReplyResp.fromBuffer,
    );
  }
}

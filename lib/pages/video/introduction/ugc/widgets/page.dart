import 'dart:async';

import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/models_new/video/video_detail/page.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/controller.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

// TODO refa
class PagesPanel extends StatefulWidget {
  const PagesPanel({
    super.key,
    this.list,
    this.cover,
    required this.bvid,
    required this.heroTag,
    this.showEpisodes,
    required this.ugcIntroController,
    this.currentCid,
    this.closeOnSelect = true,
    this.onDownload,
    this.cidSet,
  });

  final List<Part>? list;
  final String? cover;

  final String bvid;
  final String heroTag;
  final Function? showEpisodes;
  final UgcIntroController ugcIntroController;

  /// 非空时表示 [list] 是某个合集条目的真实分P列表，
  /// 用于把当前播放分P高亮在正确的条目下；不会改用当前视频的 pages。
  final int? currentCid;

  /// 右下角无 showEpisodes 的嵌入场景选中分P后是否关闭当前页面。
  /// 桌面右栏内嵌列表必须为 false，否则会误关视频页。
  final bool closeOnSelect;

  final Set<int>? cidSet;
  final bool Function(Part part)? onDownload;

  @override
  State<PagesPanel> createState() => _PagesPanelState();
}

class _PagesPanelState extends State<PagesPanel> {
  late int cid;
  int pageIndex = -1;
  late final VideoDetailController _videoDetailController;
  late final ScrollController _scrollController;
  StreamSubscription? _listener;
  static final Map<String, double> _scrollMemory = <String, double>{};

  String get _scrollMemoryKey {
    final list = widget.list;
    final listKey = list == null
        ? 'current'
        : list.isEmpty
        ? 'empty'
        : '${list.first.cid}:${list.length}';
    return '${widget.heroTag}|${widget.bvid}|$listKey';
  }

  void _rememberScrollOffset() {
    if (_scrollController.hasClients) {
      _scrollMemory[_scrollMemoryKey] = _scrollController.offset;
    }
  }

  List<Part> get pages =>
      widget.list ?? widget.ugcIntroController.videoDetail.value.pages!;

  void _updatePageIndex({bool clampToFirst = true}) {
    pageIndex = pages.indexWhere((e) => e.cid == cid);
    if (clampToFirst && pageIndex < 0) {
      pageIndex = 0;
    }
  }

  @override
  void initState() {
    super.initState();
    _videoDetailController = Get.find<VideoDetailController>(
      tag: widget.heroTag,
    );
    final remembered = _scrollMemory[_scrollMemoryKey];
    double offset = remembered ?? 0;
    if (widget.list == null) {
      cid = widget.ugcIntroController.cid.value;
      _updatePageIndex();
      _listener = _videoDetailController.cid.listen((cid) {
        if (cid == this.cid) return;
        this.cid = cid;
        _updatePageIndex();
        if (!mounted) return;
        setState(() {});
      });
    } else if (widget.currentCid != null) {
      cid = widget.currentCid!;
      _updatePageIndex(clampToFirst: false);
      _listener = _videoDetailController.cid.listen((cid) {
        if (cid == this.cid) return;
        this.cid = cid;
        _updatePageIndex(clampToFirst: false);
        if (!mounted) return;
        setState(() {});
      });
    }
    _scrollController = ScrollController(initialScrollOffset: offset);
  }

  @override
  void deactivate() {
    _rememberScrollOffset();
    super.deactivate();
  }

  @override
  void dispose() {
    _listener?.cancel();
    _rememberScrollOffset();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return Column(
      children: [
        if (widget.showEpisodes != null)
          Padding(
            padding: const .only(top: 8, bottom: 2),
            child: Row(
              mainAxisAlignment: .spaceBetween,
              children: [
                const Text('视频选集 '),
                Expanded(
                  child: Text(
                    ' 正在播放：${pages[pageIndex].part}',
                    overflow: .ellipsis,
                    style: TextStyle(fontSize: 12, color: colorScheme.outline),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  height: 34,
                  child: TextButton(
                    style: const ButtonStyle(
                      padding: WidgetStatePropertyAll(.zero),
                    ),
                    onPressed: () => widget.showEpisodes!(
                      null,
                      null,
                      pages,
                      widget.bvid,
                      IdUtils.bv2av(widget.bvid),
                      cid,
                    ),
                    child: Text(
                      '共${pages.length}集',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                ),
              ],
            ),
          ),
        SizedBox(
          height: 45,
          child: ListView.builder(
            key: PageStorageKey(widget.bvid),
            controller: _scrollController,
            scrollDirection: .horizontal,
            itemCount: pages.length,
            itemExtent: 150,
            padding: .zero,
            itemBuilder: (context, index) {
              bool isCurrentIndex = pageIndex == index;
              final item = pages[index];
              return Container(
                width: 150,
                margin: index != pages.length - 1
                    ? const .only(right: 10)
                    : null,
                child: Material(
                  color: colorScheme.onInverseSurface,
                  borderRadius: const .all(.circular(6)),
                  child: InkWell(
                    borderRadius: const .all(.circular(6)),
                    onTap: () {
                      if (widget.onDownload case final onDownload?) {
                        if (onDownload(item) && mounted) {
                          setState(() {});
                        }
                        return;
                      }
                      if (widget.showEpisodes == null && widget.closeOnSelect) {
                        Get.back();
                      }
                      if (isCurrentIndex) return;
                      widget.ugcIntroController.onChangeEpisode(
                        item
                          ..bvid ??= widget.bvid
                          ..cover ??= widget.cover,
                      );
                      if (widget.list != null &&
                          widget
                                  .ugcIntroController
                                  .videoDetail
                                  .value
                                  .ugcSeason !=
                              null) {
                        _videoDetailController.seasonCid = pages.first.cid;
                      }
                    },
                    child: Stack(
                      clipBehavior: .none,
                      children: [
                        Positioned(
                          right: 0,
                          bottom: 0,
                          child: Container(
                            padding: const .symmetric(horizontal: 4),
                            decoration: BoxDecoration(
                              color: colorScheme.secondaryContainer.withValues(
                                alpha: .7,
                              ),
                              borderRadius: const .only(
                                topLeft: .circular(2),
                                bottomRight: .circular(6),
                              ),
                            ),
                            child: Text(
                              (index + 1).toString(),
                              style: TextStyle(
                                fontSize: 10.5,
                                color: colorScheme.onSecondaryContainer,
                              ),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const .symmetric(horizontal: 8),
                          child: Align(
                            alignment: .centerLeft,
                            child: Text.rich(
                              maxLines: 2,
                              overflow: .ellipsis,
                              style: TextStyle(
                                height: 1.1,
                                fontSize: 13,
                                color: isCurrentIndex
                                    ? colorScheme.primary
                                    : colorScheme.onSurface,
                              ),
                              strutStyle: const .new(
                                height: 1.1,
                                fontSize: 13,
                              ),
                              TextSpan(
                                children: [
                                  if (isCurrentIndex)
                                    WidgetSpan(
                                      alignment: .middle,
                                      child: Padding(
                                        padding: const .only(right: 6),
                                        child: Image.asset(
                                          Assets.livingStatic,
                                          color: colorScheme.primary,
                                          height: 12,
                                          cacheHeight: 12.cacheSize(
                                            context,
                                          ),
                                          semanticLabel: "正在播放：",
                                        ),
                                      ),
                                    )
                                  else if (widget.cidSet?.contains(
                                        item.cid,
                                      ) ??
                                      false)
                                    WidgetSpan(
                                      alignment: .middle,
                                      child: Icon(
                                        size: 13,
                                        color: colorScheme.secondary.withValues(
                                          alpha: .8,
                                        ),
                                        FontAwesomeIcons.circleDown,
                                      ),
                                    ),
                                  TextSpan(text: item.part),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

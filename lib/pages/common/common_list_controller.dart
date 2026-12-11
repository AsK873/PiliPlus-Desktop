import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/pages/common/common_controller.dart';
import 'package:get/get.dart';

abstract class CommonListController<R, T> extends CommonController<R, T> {
  int page = 1;
  bool isEnd = false;
  bool? hasFooter;

  @override
  Rx<LoadingState<List<T>?>> loadingState =
      LoadingState<List<T>?>.loading().obs;

  void handleListResponse(List<T> dataList) {}

  /// 在「原始列表判空 / 分页判断」之后、进入展示或追加之前，
  /// 对数据做一次本地二次过滤。
  ///
  /// 默认原样返回，不影响任何现有列表；评论控制器用它应用用户名过滤。
  /// 由于它发生在 `isEnd` 判定之后，过滤造成的空页不会改变服务端分页语义。
  List<T> filterList(List<T> dataList) => dataList;

  List<T>? getDataList(R response) {
    return response as List<T>?;
  }

  void checkIsEnd(int length) {}

  @override
  Future<void> queryData([bool isRefresh = true]) async {
    if (isLoading || (!isRefresh && isEnd)) return;
    isLoading = true;
    final LoadingState<R> res = await customGetData();
    if (res case Success(:final response)) {
      if (!customHandleResponse(isRefresh, res)) {
        final rawList = getDataList(response);
        if (rawList == null || rawList.isEmpty) {
          isEnd = true;
          if (isRefresh) {
            loadingState.value = Success(rawList);
          } else if (hasFooter == true) {
            loadingState.refresh();
          }
          isLoading = false;
          return;
        }
        // 用户名过滤等本地二次过滤发生在判空之后：
        // 过滤后的空列表不代表服务端没有更多评论。
        final dataList = filterList(rawList);
        handleListResponse(dataList);
        if (isRefresh) {
          checkIsEnd(rawList.length);
          loadingState.value = Success(dataList);
        } else if (loadingState.value case Success(:final response)) {
          response!.addAll(dataList);
          checkIsEnd(response.length);
          loadingState.refresh();
        }
      }
      page++;
    } else {
      if (isRefresh && !handleError(res is Error ? res.errMsg : null)) {
        loadingState.value = res as Error;
      }
    }
    isLoading = false;
  }

  @override
  Future<void> onRefresh() {
    page = 1;
    isEnd = false;
    return super.onRefresh();
  }

  @override
  Future<void> onReload() {
    loadingState.value = LoadingState<List<T>?>.loading();
    return super.onReload();
  }
}

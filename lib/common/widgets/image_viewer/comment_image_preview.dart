/*
 * This file is part of PiliPlus
 *
 * PiliPlus is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * PiliPlus is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with PiliPlus.  If not, see <https://www.gnu.org/licenses/>.
 */

import 'package:PiliPlus/common/widgets/image_grid/image_grid_view.dart'
    show ImageModel;
import 'package:PiliPlus/common/widgets/image_viewer/desktop_image_preview.dart';
import 'package:material_ui/material_ui.dart';

/// 评论区兼容入口：转换为通用桌面预览项并调用公共核心。
void showCommentImagePreview(
  BuildContext context, {
  required List<ImageModel> picArr,
  required int initialIndex,
}) {
  showDesktopImagePreview(
    context,
    images: picArr.map(_toDesktopPreview).toList(),
    initialIndex: initialIndex,
  );
}

/// 评论区兼容 Widget：复用同一套桌面预览核心。
class CommentImagePreview extends StatelessWidget {
  const CommentImagePreview({
    super.key,
    required this.images,
    this.initialIndex = 0,
    required this.onDismiss,
  });

  final List<ImageModel> images;
  final int initialIndex;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return DesktopImagePreviewView(
      images: images.map(_toDesktopPreview).toList(),
      initialIndex: initialIndex,
      onDismiss: onDismiss,
    );
  }
}

DesktopPreviewImage _toDesktopPreview(ImageModel item) {
  return DesktopPreviewImage(
    url: item.url,
    displayUrl: item.url,
    width: item.width.toInt(),
    height: item.height.toInt(),
  );
}

import 'package:PiliPlus/models/common/image_preview_type.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const network = SourceModel(
    url: 'https://example.invalid/image.jpg',
    width: 120,
    height: 240,
  );
  const second = SourceModel(url: 'https://example.invalid/second.jpg');

  test('desktop only accepts Windows static network images', () {
    expect(PageUtils.canUseDesktopImageView([network], windows: true), isTrue);
    expect(
      PageUtils.canUseDesktopImageView([network, second], windows: true),
      isTrue,
    );
    expect(PageUtils.canUseDesktopImageView([network], windows: false), isFalse);
  });

  test('desktop rejects file, live and invalid network sources', () {
    expect(
      PageUtils.canUseDesktopImageView(
        const [
          SourceModel(
            url: 'file:///tmp/image.png',
            sourceType: SourceType.fileImage,
          ),
        ],
        windows: true,
      ),
      isFalse,
    );
    expect(
      PageUtils.canUseDesktopImageView(
        const [
          SourceModel(
            url: 'https://example.invalid/live.jpg',
            sourceType: SourceType.livePhoto,
            liveUrl: 'https://example.invalid/live.mp4',
          ),
        ],
        windows: true,
      ),
      isFalse,
    );
    expect(
      PageUtils.canUseDesktopImageView(
        const [SourceModel(url: 'not a network url')],
        windows: true,
      ),
      isFalse,
    );
    expect(
      PageUtils.canUseDesktopImageView(
        const [
          SourceModel(
            url: 'https://example.invalid/image.jpg',
            liveUrl: 'https://example.invalid/live.mp4',
          ),
        ],
        windows: true,
      ),
      isFalse,
    );
  });

  test('desktop preview mapping preserves order and dimensions', () {
    final images = PageUtils.desktopPreviewImages([network, second]);
    expect(images, hasLength(2));
    expect(images[0].url, network.url);
    expect(images[0].width, 120);
    expect(images[0].height, 240);
    expect(images[1].url, second.url);
    expect(images[1].width, isNull);
  });
}

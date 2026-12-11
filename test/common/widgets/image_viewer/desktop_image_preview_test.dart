import 'package:PiliPlus/common/widgets/image_viewer/desktop_image_preview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('empty desktop preview does not create an active session', (
    tester,
  ) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) {
            context = ctx;
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    final session = showDesktopImagePreview(
      context,
      images: const <DesktopPreviewImage>[],
      initialIndex: 99,
    );

    expect(session.isOpen, isFalse);
    session.close();
  });

}

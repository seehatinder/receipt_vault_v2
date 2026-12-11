import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_vault_v2/app/theme.dart';
import 'package:receipt_vault_v2/shared/widgets/full_picture_viewer.dart';
import 'package:receipt_vault_v2/shared/widgets/image_framer_dialog.dart';

void main() {
  final testImageBytes = Uint8List.fromList([
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, // PNG Header
    0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
    0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
    0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
    0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
    0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
    0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
    0x42, 0x60, 0x82,
  ]);

  testWidgets('ImageFramerDialog renders zoom controls and framed viewport', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => ImageFramerDialog.show(
                context,
                imageBytes: testImageBytes,
                isCircular: true,
                title: 'Frame Profile Photo',
              ),
              child: const Text('Open Framer'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Framer'));
    await tester.pumpAndSettle();

    expect(find.text('Frame Profile Photo'), findsOneWidget);
    expect(find.text('Save Frame'), findsOneWidget);
    expect(find.byType(Slider), findsOneWidget);
    expect(find.text('Reset'), findsOneWidget);
  });

  testWidgets('FullPictureViewer renders full image and zoom controls', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => FullPictureViewer.show(
                context,
                imageBytes: testImageBytes,
                title: 'Receipt Image',
              ),
              child: const Text('Open Viewer'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Viewer'));
    await tester.pumpAndSettle();

    expect(find.text('Receipt Image'), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(find.byType(Slider), findsOneWidget);
    expect(find.text('Reset'), findsOneWidget);
  });
}

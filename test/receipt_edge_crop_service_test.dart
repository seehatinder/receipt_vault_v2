import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:receipt_vault_v2/data/services/receipt_edge_crop_service.dart';
import 'package:receipt_vault_v2/features/receipts/presentation/receipt_edge_adjust_page.dart';

void main() {
  const service = ReceiptEdgeCropService();

  test('cropSelectedRegion crops to the selected normalized bounds', () async {
    final source = img.Image(width: 200, height: 300, numChannels: 3);
    img.fill(source, color: img.ColorRgb8(35, 40, 45));
    for (var y = 30; y < 270; y++) {
      for (var x = 40; x < 160; x++) {
        source.setPixel(x, y, img.ColorRgb8(245, 245, 245));
      }
    }
    final bytes = Uint8List.fromList(img.encodePng(source));

    final result = await service.cropSelectedRegion(bytes, const [
      Offset(0.2, 0.1),
      Offset(0.8, 0.1),
      Offset(0.8, 0.9),
      Offset(0.2, 0.9),
    ]);

    final cropped = img.decodeImage(result)!;
    expect(cropped.width, closeTo(119, 2));
    expect(cropped.height, closeTo(239, 2));
    expect(cropped.width, lessThan(source.width));
    expect(cropped.height, lessThan(source.height));
  });

  test('detectReceiptBounds returns four normalized points', () async {
    final source = img.Image(width: 160, height: 240, numChannels: 3);
    img.fill(source, color: img.ColorRgb8(35, 40, 45));
    for (var y = 24; y < 216; y++) {
      for (var x = 32; x < 128; x++) {
        source.setPixel(x, y, img.ColorRgb8(245, 245, 245));
      }
    }
    final corners = await service.detectReceiptBounds(
      Uint8List.fromList(img.encodePng(source)),
    );

    expect(corners, hasLength(4));
    for (final corner in corners) {
      expect(corner.dx, inInclusiveRange(0.0, 1.0));
      expect(corner.dy, inInclusiveRange(0.0, 1.0));
    }
    expect(corners.first.dx, closeTo(0.2, 0.03));
    expect(corners.first.dy, closeTo(0.1, 0.03));
    expect(corners[2].dx, closeTo(0.8, 0.03));
    expect(corners[2].dy, closeTo(0.9, 0.03));
  });

  testWidgets('edge adjustment controls fit a narrow screen', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final image = img.Image(width: 120, height: 180, numChannels: 3);
    img.fill(image, color: img.ColorRgb8(240, 240, 240));
    await tester.pumpWidget(
      MaterialApp(
        home: ReceiptEdgeAdjustPage(
          imageBytes: Uint8List.fromList(img.encodeJpg(image)),
          initialCorners: ReceiptEdgeCropService.defaultCorners,
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Adjust Receipt Edges'), findsOneWidget);
    expect(find.text('Reset / Full'), findsOneWidget);
    expect(find.text('Retake'), findsOneWidget);
    expect(find.text('Use Selected Area'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:receipt_vault_v2/data/services/image_stitch_service.dart';

void main() {
  test('trims a clear repeated vertical overlap', () async {
    final first = img.Image(width: 20, height: 100);
    final second = img.Image(width: 20, height: 100);
    img.fill(first, color: img.ColorRgb8(255, 255, 255));
    img.fill(second, color: img.ColorRgb8(255, 255, 255));
    for (var y = 0; y < 20; y++) {
      final shade = 30 + y * 10;
      for (var x = 0; x < 20; x++) {
        first.setPixelRgb(x, y + 80, shade, shade, shade);
        second.setPixelRgb(x, y, shade, shade, shade);
      }
    }

    final stitched = await stitchReceiptImages([
      Uint8List.fromList(img.encodePng(first)),
      Uint8List.fromList(img.encodePng(second)),
    ]);

    expect(img.decodeImage(stitched)?.height, 180);
  });

  test('joins separate blank images without trimming non-overlap', () async {
    final first = img.Image(width: 20, height: 100);
    final second = img.Image(width: 20, height: 100);
    img.fill(first, color: img.ColorRgb8(255, 255, 255));
    img.fill(second, color: img.ColorRgb8(255, 255, 255));

    final stitched = await stitchReceiptImages([
      Uint8List.fromList(img.encodePng(first)),
      Uint8List.fromList(img.encodePng(second)),
    ]);

    expect(img.decodeImage(stitched)?.height, 200);
  });
}

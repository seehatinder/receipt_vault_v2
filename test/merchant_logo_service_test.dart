import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:receipt_vault_v2/data/services/merchant_logo_service.dart';

void main() {
  late Uint8List receiptImage;
  const service = MerchantLogoService();

  setUp(() {
    final image = img.Image(width: 40, height: 100);
    receiptImage = Uint8List.fromList(img.encodePng(image));
  });

  test(
    'matches noisy Costco alias and returns a cropped logo preview',
    () async {
      final result = await service.identifyMerchant(
        receiptBytes: receiptImage,
        rawOcrText: 'C0STC0 WHOLESALE\n123 Main St\nDate: 2026-12-10',
      );

      expect(result, isNotNull);
      expect(result!.merchantName, 'Costco Wholesale');
      expect(result.matchSource, 'header_ocr');
      expect(result.confidence, greaterThanOrEqualTo(0.70));
      expect(result.defaultCategory, 'Grocery');
      expect(result.logoCropBytes, isNotNull);
      final cropped = img.decodeImage(result.logoCropBytes!);
      expect(cropped?.width, 40);
      expect(cropped?.height, 25);
    },
  );

  test('matches common retailer aliases from the receipt header', () async {
    final result = await service.identifyMerchant(
      receiptBytes: receiptImage,
      rawOcrText: 'WAL-MART SUPERCENTER\nReceipt # 12345',
    );

    expect(result?.merchantName, 'Walmart');
    expect(result?.matchSource, 'header_ocr');
  });

  test(
    'returns null when the header has no supported merchant alias',
    () async {
      final result = await service.identifyMerchant(
        receiptBytes: receiptImage,
        rawOcrText: 'LOCAL CORNER STORE\nReceipt # 12345',
      );

      expect(result, isNull);
    },
  );

  test('does not infer Costco from a generic wholesale header', () async {
    final result = await service.identifyMerchant(
      receiptBytes: receiptImage,
      rawOcrText: 'WHOLESALE FOODS\n123 Main St\nTOTAL 25.00',
    );

    expect(result, isNull);
  });
}

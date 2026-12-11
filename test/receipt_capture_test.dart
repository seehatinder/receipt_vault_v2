import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_vault_v2/data/database/app_database.dart';
import 'package:receipt_vault_v2/data/repositories/receipt_repository.dart';
import 'package:receipt_vault_v2/data/services/receipt_ocr_service.dart';

void main() {
  group('Receipt OCR parsing', () {
    test('uses the verified merchant name when provided', () {
      final parsed = const ReceiptOcrService().parseRawText(
        'STORE LOGO\n001234 ITEM 12.99\nTOTAL 12.99',
        sourceType: 'photo',
        merchantNameOverride: 'Costco Wholesale',
      );

      expect(parsed.merchantName, 'Costco Wholesale');
    });

    test('extracts merchant, totals, receipt number, and item codes', () {
      const text = '''
WALMART SUPERCENTER
Date: 2026-04-15
Receipt # 004281
123456 KS OLIVE OIL 18.99
MILK 4L 006820001002 5.99
052-8841-2 USB-C HUB 59.99
SKU: ABC-123 CHEDDAR CHEESE 4.29
Item #12345 APPLES 3.00
BANANAS 2 @ 3.99
AB12 BREAD 3.49
GROCERY SUBTOTAL 103.73
HST 0.88
TOTAL 104.61
''';

      final parsed = const ReceiptOcrService().parseRawText(
        text,
        sourceType: 'photo',
      );

      expect(parsed.merchantName, 'WALMART SUPERCENTER');
      expect(parsed.receiptNumber, '004281');
      expect(parsed.receiptDate, DateTime(2026, 4, 15));
      expect(parsed.subtotal, 103.73);
      expect(parsed.tax, 0.88);
      expect(parsed.total, 104.61);
      expect(parsed.items.map((item) => (item.itemCode, item.name)), [
        ('123456', 'KS Olive Oil'),
        ('006820001002', 'Milk 4L'),
        ('052-8841-2', 'Usb-C Hub'),
        ('ABC-123', 'Cheddar Cheese'),
        ('12345', 'Apples'),
        (null, 'Bananas'),
        ('AB12', 'Bread'),
      ]);
      final bananas = parsed.items.singleWhere(
        (item) => item.name == 'Bananas',
      );
      expect(bananas.quantity, 2);
      expect(bananas.unitPrice, 3.99);
      expect(bananas.lineTotal, 7.98);
    });

    test('keeps wrapped item names, codes, and trailing tax flags', () {
      const text = '''
COSTCO WHOLESALE
123 Main Street
Toronto ON
Date: 2026-04-15
1792518 KS UNS PIST 34.99 N
YUPIK
123456 KS OLIVE
OIL 18.99 N
SUBTOTAL 53.98
TOTAL 53.98
''';
      final parsed = const ReceiptOcrService().parseRawText(
        text,
        sourceType: 'photo',
      );

      expect(parsed.items.map((item) => (item.itemCode, item.name)), [
        ('1792518', 'KS Uns Pist Yupik'),
        ('123456', 'KS Olive Oil'),
      ]);
      expect(parsed.items.map((item) => item.lineTotal), [34.99, 18.99]);
    });
  });

  group('ReceiptRepository', () {
    late AppDatabase database;
    late ReceiptRepository repository;

    setUp(() {
      database = AppDatabase(executor: NativeDatabase.memory());
      repository = ReceiptRepository(database);
    });

    tearDown(() => database.close());

    test(
      'persists receipt, items, category mapping, and attachment bytes',
      () async {
        final now = DateTime.utc(2026, 4, 15);
        const receiptId = 'receipt-test';
        const itemId = 'item-test';
        final bytes = Uint8List.fromList([0, 1, 2, 255]);
        await repository.saveCompleteReceipt(
          receipt: Receipt(
            id: receiptId,
            merchantName: 'Walmart',
            receiptNumber: null,
            receiptDate: now,
            subtotal: 2.49,
            tax: 0.32,
            total: 2.81,
            currency: 'CAD',
            sourceType: 'photo',
            expenseType: 'personal',
            isSharedWithFamily: true,
            isLongStitch: false,
            uploadedByUserId: 'local-user',
            uploadedByName: 'You',
            familyGroupId: null,
            rawOcrText: 'BANANAS 2.49',
            notes: '',
            createdAt: now,
            updatedAt: now,
            isDeleted: false,
            deletedAt: null,
            syncStatus: 'pending',
          ),
          items: [
            ReceiptItem(
              id: itemId,
              receiptId: receiptId,
              itemName: 'Bananas',
              itemCode: '401234567890',
              quantity: 1,
              unitPrice: 2.49,
              lineTotal: 2.49,
              categoryName: 'Grocery',
              sortOrder: 0,
            ),
          ],
          attachments: [
            ReceiptAttachment(
              id: 'attachment-test',
              receiptId: receiptId,
              fileName: 'receipt.png',
              mimeType: 'image/png',
              segmentIndex: 0,
              isStitched: false,
              fileBytes: bytes,
              createdAt: now,
            ),
            ReceiptAttachment(
              id: 'stitched-attachment-test',
              receiptId: receiptId,
              fileName: 'stitched_receipt.jpg',
              mimeType: 'image/jpeg',
              segmentIndex: 0,
              isStitched: true,
              fileBytes: bytes,
              createdAt: now,
            ),
          ],
        );

        final details = await repository.watchReceiptById(receiptId).first;
        expect(details, isNotNull);
        expect(details!.items.single.itemName, 'Bananas');
        expect(details.items.single.itemCode, '401234567890');
        expect(details.attachments, hasLength(2));
        expect(
          details.attachments
              .singleWhere((attachment) => attachment.isStitched)
              .fileBytes,
          bytes,
        );
        expect(
          await database.select(database.itemCategories).get(),
          hasLength(1),
        );
      },
    );

    test(
      'soft delete preserves receipt data until permanent deletion',
      () async {
        final now = DateTime.utc(2026, 4, 15);
        const receiptId = 'receipt-delete-test';
        await repository.saveCompleteReceipt(
          receipt: Receipt(
            id: receiptId,
            merchantName: 'Store',
            receiptNumber: null,
            receiptDate: now,
            subtotal: 1,
            tax: 0,
            total: 1,
            currency: 'CAD',
            sourceType: 'pdf',
            expenseType: 'personal',
            isSharedWithFamily: false,
            isLongStitch: false,
            uploadedByUserId: 'local-user',
            uploadedByName: 'You',
            familyGroupId: null,
            rawOcrText: '',
            notes: '',
            createdAt: now,
            updatedAt: now,
            isDeleted: false,
            deletedAt: null,
            syncStatus: 'pending',
          ),
          items: [
            ReceiptItem(
              id: 'item-delete-test',
              receiptId: receiptId,
              itemName: 'Food',
              quantity: 1,
              unitPrice: 1,
              lineTotal: 1,
              categoryName: 'Grocery',
              sortOrder: 0,
            ),
          ],
          attachments: [
            ReceiptAttachment(
              id: 'attachment-delete-test',
              receiptId: receiptId,
              fileName: 'invoice.pdf',
              mimeType: 'application/pdf',
              segmentIndex: 0,
              isStitched: false,
              fileBytes: Uint8List.fromList([1]),
              createdAt: now,
            ),
          ],
        );

        await repository.deleteReceipt(receiptId);

        expect(
          (await database.select(database.receipts).get()).single.isDeleted,
          isTrue,
        );
        expect(
          await database.select(database.receiptItems).get(),
          hasLength(1),
        );
        expect(
          await database.select(database.itemCategories).get(),
          hasLength(1),
        );
        expect(
          await database.select(database.receiptAttachments).get(),
          hasLength(1),
        );

        await repository.permanentlyDeleteReceipt(receiptId);

        expect(await database.select(database.receiptItems).get(), isEmpty);
        expect(await database.select(database.itemCategories).get(), isEmpty);
        expect(
          await database.select(database.receiptAttachments).get(),
          isEmpty,
        );
      },
    );
  });
}

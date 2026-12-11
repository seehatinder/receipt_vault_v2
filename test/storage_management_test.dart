import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_vault_v2/data/database/app_database.dart';
import 'package:receipt_vault_v2/data/repositories/receipt_repository.dart';

import 'support/test_data.dart';

void main() {
  test('StorageStats calculates image, data, and total bytes reactively and supports clear operations', (
  ) async {
    final database = AppDatabase(executor: NativeDatabase.memory());
    await seedTestData(database);
    addTearDown(database.close);

    final repo = ReceiptRepository(database);

    // Insert 2 test receipts with image attachments
    final receipt1Id = 'storage-test-receipt-1';
    final receipt2Id = 'storage-test-receipt-2';

    await repo.saveCompleteReceipt(
      receipt: Receipt(
        id: receipt1Id,
        merchantName: 'Store A',
        receiptNumber: '1001',
        receiptDate: DateTime(2026, 1, 10),
        subtotal: 100.0,
        tax: 13.0,
        total: 113.0,
        currency: 'CAD',
        sourceType: 'camera',
        expenseType: 'personal',
        isSharedWithFamily: true,
        isLongStitch: false,
        uploadedByUserId: 'user-1',
        uploadedByName: 'Alex',
        familyGroupId: null,
        rawOcrText: 'STORE A 113.00',
        notes: 'Test note',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        isDeleted: false,
        deletedAt: null,
        syncStatus: 'pending',
      ),
      items: [
        ReceiptItem(
          id: 'item-1',
          receiptId: receipt1Id,
          itemName: 'Item A',
          itemCode: null,
          quantity: 1.0,
          unitPrice: 100.0,
          lineTotal: 100.0,
          categoryName: 'Grocery',
          sortOrder: 0,
        ),
      ],
      attachments: [
        ReceiptAttachment(
          id: 'att-1',
          receiptId: receipt1Id,
          fileName: 'photo1.jpg',
          mimeType: 'image/jpeg',
          segmentIndex: 0,
          isStitched: false,
          fileBytes: Uint8List.fromList(List.generate(1024, (i) => i % 256)),
          createdAt: DateTime.now(),
        ),
      ],
    );

    await repo.saveCompleteReceipt(
      receipt: Receipt(
        id: receipt2Id,
        merchantName: 'Store B',
        receiptNumber: '1002',
        receiptDate: DateTime(2026, 2, 15),
        subtotal: 200.0,
        tax: 26.0,
        total: 226.0,
        currency: 'CAD',
        sourceType: 'camera',
        expenseType: 'business',
        isSharedWithFamily: true,
        isLongStitch: false,
        uploadedByUserId: 'user-1',
        uploadedByName: 'Alex',
        familyGroupId: null,
        rawOcrText: 'STORE B 226.00',
        notes: 'Test note 2',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        isDeleted: false,
        deletedAt: null,
        syncStatus: 'pending',
      ),
      items: [
        ReceiptItem(
          id: 'item-2',
          receiptId: receipt2Id,
          itemName: 'Item B',
          itemCode: null,
          quantity: 1.0,
          unitPrice: 200.0,
          lineTotal: 200.0,
          categoryName: 'Electronics',
          sortOrder: 0,
        ),
      ],
      attachments: [
        ReceiptAttachment(
          id: 'att-2',
          receiptId: receipt2Id,
          fileName: 'photo2.jpg',
          mimeType: 'image/jpeg',
          segmentIndex: 0,
          isStitched: false,
          fileBytes: Uint8List.fromList(List.generate(2048, (i) => i % 256)),
          createdAt: DateTime.now(),
        ),
      ],
    );

    final stats = await repo.watchStorageStats().first;
    expect(stats.imageBytes, greaterThanOrEqualTo(3072));
    expect(stats.dataBytes, greaterThan(0));
    expect(stats.receiptCount, equals(2));
    expect(stats.attachmentCount, equals(2));

    // Clear receipts in Jan 2026 date range
    final clearedCount = await repo.clearReceiptsInDateRange(
      DateTime(2026, 1, 1),
      DateTime(2026, 1, 31),
    );
    expect(clearedCount, equals(1));

    final statsAfterRangeClear = await repo.watchStorageStats().first;
    expect(statsAfterRangeClear.receiptCount, equals(1));
    expect(statsAfterRangeClear.imageBytes, equals(2048));

    // Clear all remaining data
    await repo.clearAllReceiptData();
    final statsAfterAllClear = await repo.watchStorageStats().first;
    expect(statsAfterAllClear.receiptCount, equals(0));
    expect(statsAfterAllClear.attachmentCount, equals(0));
    expect(statsAfterAllClear.imageBytes, equals(0));
  });
}

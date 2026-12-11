import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_vault_v2/data/database/app_database.dart';
import 'package:receipt_vault_v2/data/repositories/receipt_repository.dart';

void main() {
  test(
    'soft-deleted receipts leave active streams and can be restored',
    () async {
      final database = AppDatabase(executor: NativeDatabase.memory());
      addTearDown(database.close);
      final repository = ReceiptRepository(database);

      await database
          .into(database.receipts)
          .insert(_receipt('restore-me', DateTime.now()));
      await repository.moveReceiptToTrash('restore-me');

      expect(await repository.watchAllReceipts().first, isEmpty);
      expect(
        (await repository.watchDeletedReceipts().first).single.receipt.id,
        'restore-me',
      );

      await repository.restoreReceipt('restore-me');

      expect(
        (await repository.watchAllReceipts().first).single.receipt.isDeleted,
        isFalse,
      );
      expect(await repository.watchDeletedReceipts().first, isEmpty);
    },
  );

  test(
    'purge removes expired receipts and preserves newer deleted receipts',
    () async {
      final database = AppDatabase(executor: NativeDatabase.memory());
      addTearDown(database.close);
      final repository = ReceiptRepository(database);
      final now = DateTime.now();

      await database.into(database.receipts).insert(_receipt('expired', now));
      await database.into(database.receipts).insert(_receipt('recent', now));
      await repository.moveReceiptToTrash('expired');
      await repository.moveReceiptToTrash('recent');
      await (database.update(
        database.receipts,
      )..where((receipt) => receipt.id.equals('expired'))).write(
        ReceiptsCompanion(
          deletedAt: Value(now.subtract(const Duration(days: 31))),
        ),
      );
      await (database.update(
        database.receipts,
      )..where((receipt) => receipt.id.equals('recent'))).write(
        ReceiptsCompanion(
          deletedAt: Value(now.subtract(const Duration(days: 4))),
        ),
      );
      await database
          .into(database.receiptItems)
          .insert(
            ReceiptItemsCompanion.insert(
              id: 'expired-item',
              receiptId: 'expired',
              itemName: 'Old item',
              unitPrice: 1,
              lineTotal: 1,
              categoryName: 'Other',
            ),
          );
      await database
          .into(database.receiptAttachments)
          .insert(
            ReceiptAttachmentsCompanion.insert(
              id: 'expired-attachment',
              receiptId: 'expired',
              fileName: 'old.jpg',
              mimeType: 'image/jpeg',
              fileBytes: Uint8List.fromList([1, 2, 3]),
            ),
          );

      final removed = await repository.purgeExpiredDeletedReceipts(30);

      expect(removed, 1);
      expect(
        (await database.select(database.receipts).get()).map((row) => row.id),
        ['recent'],
      );
      expect(await database.select(database.receiptItems).get(), isEmpty);
      expect(await database.select(database.receiptAttachments).get(), isEmpty);
    },
  );
}

ReceiptsCompanion _receipt(String id, DateTime date) =>
    ReceiptsCompanion.insert(
      id: id,
      merchantName: 'Merchant $id',
      receiptDate: date,
      subtotal: 1,
      tax: 0,
      total: 1,
      sourceType: 'photo',
      expenseType: 'personal',
      uploadedByUserId: 'local-user',
      uploadedByName: 'You',
      rawOcrText: '',
    );

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_vault_v2/data/database/app_database.dart';
import 'package:receipt_vault_v2/data/repositories/receipt_repository.dart';

void main() {
  test('autoSaveReceipt and multiReceiptScan defaults and update persistence', () async {
    final database = AppDatabase(executor: NativeDatabase.memory());
    addTearDown(database.close);

    final repository = ReceiptRepository(database);

    // Initial default values should both be false
    expect(await repository.watchAutoSaveReceipt().first, isFalse);
    expect(await repository.watchMultiReceiptScan().first, isFalse);

    // Enable Auto-Save Receipt
    await repository.updateAutoSaveReceipt(true);
    expect(await repository.watchAutoSaveReceipt().first, isTrue);

    // Enable Multiple Receipt Scan (Batch Scan)
    await repository.updateMultiReceiptScan(true);
    expect(await repository.watchMultiReceiptScan().first, isTrue);

    // Disable Auto-Save
    await repository.updateAutoSaveReceipt(false);
    expect(await repository.watchAutoSaveReceipt().first, isFalse);

    // Verify database row state
    final settings = await database.select(database.appSettings).getSingle();
    expect(settings.autoSaveReceipt, isFalse);
    expect(settings.multiReceiptScan, isTrue);
  });
}

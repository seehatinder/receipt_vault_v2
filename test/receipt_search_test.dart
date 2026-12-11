import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_vault_v2/data/database/app_database.dart';
import 'package:receipt_vault_v2/data/repositories/receipt_repository.dart';
import 'package:receipt_vault_v2/features/receipts/providers/receipt_search_provider.dart';

void main() {
  final receipts = [
    _details(
      id: 'one',
      merchant: 'Costco',
      date: DateTime(2026, 12, 9, 12),
      total: 25,
      expenseType: 'business',
      shared: true,
      userId: 'alex',
      itemName: 'Olive Oil',
      itemCode: '123456',
      category: 'Grocery',
    ),
    _details(
      id: 'two',
      merchant: 'Walmart',
      date: DateTime(2026, 12, 10, 9),
      total: 10,
      expenseType: 'personal',
      shared: false,
      userId: 'taylor',
      itemName: 'Milk',
      itemCode: '006820001002',
      category: 'Grocery',
    ),
    _details(
      id: 'three',
      merchant: 'Canadian Tire',
      date: DateTime(2026, 11, 20),
      total: 60,
      expenseType: 'business',
      shared: true,
      userId: 'alex',
      itemName: 'USB-C Hub',
      itemCode: '052-8841-2',
      category: 'Electronics',
    ),
  ];

  test(
    'search matches merchant, receipt metadata, item name and item code',
    () {
      expect(
        applyReceiptSearchFilter(
          receipts,
          const ReceiptSearchFilter(query: 'costco'),
        ).map((details) => details.receipt.id),
        ['one'],
      );
      expect(
        applyReceiptSearchFilter(
          receipts,
          const ReceiptSearchFilter(query: 'olive'),
        ).map((details) => details.receipt.id),
        ['one'],
      );
      expect(
        applyReceiptSearchFilter(
          receipts,
          const ReceiptSearchFilter(query: '006820001002'),
        ).map((details) => details.receipt.id),
        ['two'],
      );
    },
  );

  test('search matches text that appears only in raw scanned text', () {
    final receipt = _details(
      id: 'ocr-only',
      merchant: 'Local Market',
      date: DateTime(2026, 12, 10),
      total: 14,
      expenseType: 'personal',
      shared: false,
      userId: 'alex',
      itemName: 'Apples',
      itemCode: '12345',
      category: 'Grocery',
      rawText: 'AUTHORIZATION TRACE TXN-ONLY-9842',
    );

    expect(
      applyReceiptSearchFilter(
        [receipt],
        const ReceiptSearchFilter(query: 'txn-only-9842'),
      ).map((details) => details.receipt.id),
      ['ocr-only'],
    );
  });

  test(
    'combines range, expense, visibility, member, category and amount filters',
    () {
      final filter = ReceiptSearchFilter(
        dateRange: DateTimeRange(
          start: DateTime(2026, 12, 1),
          end: DateTime(2026, 12, 11),
        ),
        category: 'Grocery',
        expenseType: ExpenseType.business,
        visibility: 'shared',
        uploadedByUserId: 'alex',
        minAmount: 20,
        maxAmount: 30,
      );

      expect(
        applyReceiptSearchFilter(
          receipts,
          filter,
        ).map((details) => details.receipt.id),
        ['one'],
      );
    },
  );

  test('sorts by total and applies inclusive amount bounds', () {
    final sorted = applyReceiptSearchFilter(
      receipts,
      const ReceiptSearchFilter(
        minAmount: 10,
        maxAmount: 60,
        sortBy: ReceiptSortOption.amountHighest,
      ),
    );

    expect(sorted.map((details) => details.receipt.id), [
      'three',
      'one',
      'two',
    ]);
  });

  test('date presets and clear state report active filters', () {
    final today = DateTime(2026, 12, 10, 17);
    final filter = const ReceiptSearchFilter().withDatePreset(
      ReceiptDatePreset.thisWeek,
      now: today,
    );

    expect(filter.dateRange!.start, DateTime(2026, 12, 7));
    expect(filter.dateRange!.end, DateTime(2026, 12, 11));
    expect(filter.hasActiveFilters, isTrue);
    expect(filter.activeFilterCount, 1);
    expect(filter.clearAll().hasActiveFilters, isFalse);
  });
}

ReceiptWithDetails _details({
  required String id,
  required String merchant,
  required DateTime date,
  required double total,
  required String expenseType,
  required bool shared,
  required String userId,
  required String itemName,
  required String itemCode,
  required String category,
  String? rawText,
}) {
  return ReceiptWithDetails(
    receipt: Receipt(
      id: id,
      merchantName: merchant,
      receiptNumber: 'R-$id',
      receiptDate: date,
      subtotal: total,
      tax: 0,
      total: total,
      currency: 'CAD',
      sourceType: 'photo',
      expenseType: expenseType,
      isSharedWithFamily: shared,
      isLongStitch: false,
      uploadedByUserId: userId,
      uploadedByName: userId,
      familyGroupId: null,
      rawOcrText: rawText ?? 'invoice notes for $merchant',
      notes: 'test note',
      createdAt: date,
      updatedAt: date,
      isDeleted: false,
      deletedAt: null,
      syncStatus: 'pending',
    ),
    items: [
      ReceiptItem(
        id: 'item-$id',
        receiptId: id,
        itemName: itemName,
        itemCode: itemCode,
        quantity: 1,
        unitPrice: total,
        lineTotal: total,
        categoryName: category,
        sortOrder: 0,
      ),
    ],
    attachments: const [],
  );
}

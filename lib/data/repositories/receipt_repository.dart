import 'dart:async';
import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:receipt_vault_v2/data/database/app_database.dart';

class ReceiptWithDetails {
  const ReceiptWithDetails({
    required this.receipt,
    required this.items,
    required this.attachments,
  });

  final Receipt receipt;
  final List<ReceiptItem> items;
  final List<ReceiptAttachment> attachments;
}

class StorageStats {
  const StorageStats({
    required this.imageBytes,
    required this.dataBytes,
    required this.receiptCount,
    required this.attachmentCount,
  });

  final int imageBytes;
  final int dataBytes;
  final int receiptCount;
  final int attachmentCount;

  int get totalBytes => imageBytes + dataBytes;
}

String formatBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  const suffixes = ['B', 'KB', 'MB', 'GB'];
  final i =
      (math.log(bytes) / math.log(1024)).floor().clamp(0, suffixes.length - 1);
  final value = bytes / math.pow(1024, i);
  return '${value.toStringAsFixed(value < 10 && i > 0 ? 1 : 0)} ${suffixes[i]}';
}

class ReceiptRepository {
  const ReceiptRepository(this._database);

  final AppDatabase _database;

  static const _selectReceiptWithDetails = '''
    SELECT
      r.id AS "r.id",
      r.merchant_name AS "r.merchant_name",
      r.receipt_number AS "r.receipt_number",
      r.receipt_date AS "r.receipt_date",
      r.subtotal AS "r.subtotal",
      r.tax AS "r.tax",
      r.total AS "r.total",
      r.currency AS "r.currency",
      r.source_type AS "r.source_type",
      r.expense_type AS "r.expense_type",
      r.is_shared_with_family AS "r.is_shared_with_family",
      r.is_long_stitch AS "r.is_long_stitch",
      r.uploaded_by_user_id AS "r.uploaded_by_user_id",
      r.uploaded_by_name AS "r.uploaded_by_name",
      r.family_group_id AS "r.family_group_id",
      r.raw_ocr_text AS "r.raw_ocr_text",
      r.notes AS "r.notes",
      r.created_at AS "r.created_at",
      r.updated_at AS "r.updated_at",
      r.is_deleted AS "r.is_deleted",
      r.deleted_at AS "r.deleted_at",
      r.sync_status AS "r.sync_status",
      i.id AS "i.id",
      i.receipt_id AS "i.receipt_id",
      i.item_name AS "i.item_name",
      i.item_code AS "i.item_code",
      i.quantity AS "i.quantity",
      i.unit_price AS "i.unit_price",
      i.line_total AS "i.line_total",
      i.category_name AS "i.category_name",
      i.sort_order AS "i.sort_order",
      a.id AS "a.id",
      a.receipt_id AS "a.receipt_id",
      a.file_name AS "a.file_name",
      a.mime_type AS "a.mime_type",
      a.segment_index AS "a.segment_index",
      a.is_stitched AS "a.is_stitched",
      a.file_bytes AS "a.file_bytes",
      a.created_at AS "a.created_at"
    FROM receipts r
    LEFT JOIN receipt_items i ON i.receipt_id = r.id
    LEFT JOIN receipt_attachments a ON a.receipt_id = r.id
  ''';

  Future<void> saveCompleteReceipt({
    required Receipt receipt,
    required List<ReceiptItem> items,
    required List<ReceiptAttachment> attachments,
  }) async {
    await _database.transaction(() async {
      await _database
          .into(_database.receipts)
          .insertOnConflictUpdate(receipt.toCompanion(true));
      await (_database.delete(
        _database.receiptItems,
      )..where((item) => item.receiptId.equals(receipt.id))).go();
      await (_database.delete(
        _database.receiptAttachments,
      )..where((attachment) => attachment.receiptId.equals(receipt.id))).go();

      final categoryRows = await _database.select(_database.categories).get();
      final categories = {
        for (final category in categoryRows)
          category.name.toLowerCase(): category,
      };
      final uncategorized = categories['uncategorized'];

      for (final item in items) {
        await _database
            .into(_database.receiptItems)
            .insert(item.toCompanion(true));
        final category =
            categories[item.categoryName.trim().toLowerCase()] ?? uncategorized;
        if (category != null) {
          await _database
              .into(_database.itemCategories)
              .insert(
                ItemCategoriesCompanion.insert(
                  itemId: item.id,
                  categoryId: category.id,
                ),
                mode: InsertMode.insertOrIgnore,
              );
        }
      }

      for (final attachment in attachments) {
        await _database
            .into(_database.receiptAttachments)
            .insert(attachment.toCompanion(true));
      }
    });
  }

  Stream<List<ReceiptWithDetails>> watchAllReceipts() {
    return _watchJoinedReceipts(whereClause: 'WHERE r.is_deleted = 0').map((
      receipts,
    ) {
      final sorted = receipts.toList()
        ..sort(
          (left, right) =>
              right.receipt.receiptDate.compareTo(left.receipt.receiptDate),
        );
      return sorted;
    });
  }

  Stream<List<ReceiptWithDetails>> watchDeletedReceipts() {
    return _watchJoinedReceipts(whereClause: 'WHERE r.is_deleted = 1').map((
      receipts,
    ) {
      final sorted = receipts.toList()
        ..sort(
          (left, right) =>
              (right.receipt.deletedAt ?? right.receipt.receiptDate).compareTo(
                left.receipt.deletedAt ?? left.receipt.receiptDate,
              ),
        );
      return sorted;
    });
  }

  Stream<List<String>> watchDistinctMerchants() {
    return _database
        .customSelect(
          'SELECT DISTINCT merchant_name FROM receipts '
          "WHERE is_deleted = 0 AND TRIM(merchant_name) != '' ORDER BY merchant_name COLLATE NOCASE",
          readsFrom: {_database.receipts},
        )
        .watch()
        .map(
          (rows) =>
              rows.map((row) => row.read<String>('merchant_name')).toList(),
        );
  }

  Stream<ReceiptWithDetails?> watchReceiptById(String receiptId) {
    return _watchJoinedReceipts(whereClause: 'WHERE r.id = ?', idArg: receiptId)
        .map((receipts) => receipts.isEmpty ? null : receipts.first);
  }

  Stream<StorageStats> watchStorageStats() {
    return _database
        .customSelect(
          '''
          SELECT
            COALESCE((SELECT SUM(LENGTH(file_bytes)) FROM receipt_attachments), 0) AS image_bytes,
            COALESCE((SELECT SUM(LENGTH(COALESCE(avatar_bytes, X''))) FROM user_profiles), 0) AS avatar_bytes,
            COALESCE((SELECT SUM(
              LENGTH(id) + LENGTH(merchant_name) + LENGTH(COALESCE(receipt_number, '')) +
              LENGTH(currency) + LENGTH(source_type) + LENGTH(expense_type) +
              LENGTH(uploaded_by_user_id) + LENGTH(uploaded_by_name) +
              LENGTH(COALESCE(family_group_id, '')) + LENGTH(raw_ocr_text) +
              LENGTH(notes) + 64
            ) FROM receipts), 0) +
            COALESCE((SELECT SUM(
              LENGTH(id) + LENGTH(receipt_id) + LENGTH(item_name) +
              LENGTH(COALESCE(item_code, '')) + LENGTH(category_name) + 32
            ) FROM receipt_items), 0) + 2048 AS data_bytes,
            (SELECT COUNT(*) FROM receipts WHERE is_deleted = 0) AS receipt_count,
            (SELECT COUNT(*) FROM receipt_attachments) AS attachment_count
          ''',
          readsFrom: {
            _database.receipts,
            _database.receiptItems,
            _database.receiptAttachments,
            _database.userProfiles,
          },
        )
        .watchSingle()
        .map((row) {
          final imgBytes =
              row.read<int>('image_bytes') + row.read<int>('avatar_bytes');
          final dataBytes = row.read<int>('data_bytes');
          final rCount = row.read<int>('receipt_count');
          final aCount = row.read<int>('attachment_count');
          return StorageStats(
            imageBytes: imgBytes,
            dataBytes: dataBytes,
            receiptCount: rCount,
            attachmentCount: aCount,
          );
        });
  }

  Stream<List<ReceiptWithDetails>> _watchJoinedReceipts({
    String whereClause = '',
    String? idArg,
  }) {
    final query = '$_selectReceiptWithDetails $whereClause';
    return _database
        .customSelect(
          query,
          variables: idArg == null ? const [] : [Variable(idArg)],
          readsFrom: {
            _database.receipts,
            _database.receiptItems,
            _database.receiptAttachments,
            _database.itemCategories,
            _database.categories,
          },
        )
        .watch()
        .map((rows) {
          final grouped = <String, _ReceiptDetailsBuilder>{};
          for (final row in rows) {
            final receipt = _database.receipts.map(row.data, tablePrefix: 'r');
            final detail = grouped.putIfAbsent(
              receipt.id,
              () => _ReceiptDetailsBuilder(receipt),
            );
            if (row.data['i.id'] != null) {
              final item = _database.receiptItems.map(
                row.data,
                tablePrefix: 'i',
              );
              detail.items[item.id] = item;
            }
            if (row.data['a.id'] != null) {
              final attachment = _database.receiptAttachments.map(
                row.data,
                tablePrefix: 'a',
              );
              detail.attachments[attachment.id] = attachment;
            }
          }
          return grouped.values.map((details) => details.build()).toList();
        });
  }

  Future<void> updateReceiptMetadata(Receipt receipt) async {
    final updatedRows =
        await (_database.update(
          _database.receipts,
        )..where((row) => row.id.equals(receipt.id))).write(
          ReceiptsCompanion(
            merchantName: Value(receipt.merchantName),
            receiptNumber: Value(receipt.receiptNumber),
            receiptDate: Value(receipt.receiptDate),
            subtotal: Value(receipt.subtotal),
            tax: Value(receipt.tax),
            total: Value(receipt.total),
            expenseType: Value(receipt.expenseType),
            isSharedWithFamily: Value(receipt.isSharedWithFamily),
            notes: Value(receipt.notes),
            updatedAt: Value(DateTime.now()),
          ),
        );
    if (updatedRows == 0) {
      throw StateError('Receipt ${receipt.id} no longer exists.');
    }
  }

  Future<void> upsertReceiptItem(ReceiptItem item) async {
    await _database.transaction(() async {
      await _database
          .into(_database.receiptItems)
          .insertOnConflictUpdate(item.toCompanion(true));
      final category =
          await (_database.select(_database.categories)
                ..where(
                  (row) =>
                      row.name.lower().equals(item.categoryName.toLowerCase()),
                )
                ..limit(1))
              .getSingleOrNull();
      await (_database.delete(
        _database.itemCategories,
      )..where((row) => row.itemId.equals(item.id))).go();
      if (category != null) {
        await _database
            .into(_database.itemCategories)
            .insert(
              ItemCategoriesCompanion.insert(
                itemId: item.id,
                categoryId: category.id,
              ),
              mode: InsertMode.insertOrIgnore,
            );
      }
      await _recalculateReceipt(item.receiptId);
    });
  }

  Future<void> deleteReceiptItem(String itemId) async {
    await _database.transaction(() async {
      final item = await (_database.select(
        _database.receiptItems,
      )..where((row) => row.id.equals(itemId))).getSingleOrNull();
      if (item == null) return;
      await (_database.delete(
        _database.receiptItems,
      )..where((row) => row.id.equals(itemId))).go();
      await _recalculateReceipt(item.receiptId);
    });
  }

  Future<void> _recalculateReceipt(String receiptId) async {
    final items = await (_database.select(
      _database.receiptItems,
    )..where((item) => item.receiptId.equals(receiptId))).get();
    final receipt = await (_database.select(
      _database.receipts,
    )..where((row) => row.id.equals(receiptId))).getSingleOrNull();
    if (receipt == null) return;
    final subtotal = items.fold<double>(0, (sum, item) => sum + item.lineTotal);
    await (_database.update(
      _database.receipts,
    )..where((row) => row.id.equals(receiptId))).write(
      ReceiptsCompanion(
        subtotal: Value(subtotal),
        total: Value(subtotal + receipt.tax),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> deleteReceipt(String receiptId) async {
    await moveReceiptToTrash(receiptId);
  }

  Future<void> moveReceiptToTrash(String receiptId) async {
    final updated =
        await (_database.update(
          _database.receipts,
        )..where((receipt) => receipt.id.equals(receiptId))).write(
          ReceiptsCompanion(
            isDeleted: const Value(true),
            deletedAt: Value(DateTime.now()),
            syncStatus: const Value('pending'),
            updatedAt: Value(DateTime.now()),
          ),
        );
    if (updated == 0) throw StateError('Receipt $receiptId no longer exists.');
  }

  Future<void> restoreReceipt(String receiptId) async {
    final updated =
        await (_database.update(
          _database.receipts,
        )..where((receipt) => receipt.id.equals(receiptId))).write(
          const ReceiptsCompanion(
            isDeleted: Value(false),
            deletedAt: Value(null),
            syncStatus: Value('pending'),
          ),
        );
    if (updated == 0) throw StateError('Receipt $receiptId no longer exists.');
  }

  Future<void> permanentlyDeleteReceipt(String receiptId) async {
    await _database.transaction(() async {
      await (_database.delete(
        _database.receiptItems,
      )..where((item) => item.receiptId.equals(receiptId))).go();
      await (_database.delete(
        _database.receiptAttachments,
      )..where((attachment) => attachment.receiptId.equals(receiptId))).go();
      final deleted = await (_database.delete(
        _database.receipts,
      )..where((receipt) => receipt.id.equals(receiptId))).go();
      if (deleted == 0) {
        throw StateError('Receipt $receiptId no longer exists.');
      }
    });
  }

  Future<int> purgeExpiredDeletedReceipts(int retentionDays) async {
    if (retentionDays < 1) {
      throw ArgumentError.value(retentionDays, 'retentionDays', 'Must be >= 1');
    }
    final cutoff = DateTime.now().subtract(Duration(days: retentionDays));
    final expired =
        await (_database.select(_database.receipts)..where(
              (receipt) =>
                  receipt.isDeleted &
                  receipt.deletedAt.isSmallerThanValue(cutoff),
            ))
            .get();
    for (final receipt in expired) {
      await permanentlyDeleteReceipt(receipt.id);
    }
    return expired.length;
  }

  Future<int> clearReceiptsInDateRange(DateTime? fromDate, DateTime? toDate) async {
    final receipts = await (_database.select(_database.receipts)).get();
    final toDelete = receipts.where((receipt) {
      if (fromDate != null) {
        final startOfDay = DateTime(fromDate.year, fromDate.month, fromDate.day);
        if (receipt.receiptDate.isBefore(startOfDay)) return false;
      }
      if (toDate != null) {
        final endOfDay = DateTime(
          toDate.year,
          toDate.month,
          toDate.day,
          23,
          59,
          59,
          999,
        );
        if (receipt.receiptDate.isAfter(endOfDay)) return false;
      }
      return true;
    }).toList();

    for (final receipt in toDelete) {
      await permanentlyDeleteReceipt(receipt.id);
    }
    return toDelete.length;
  }

  Future<int> clearAllReceiptData() async {
    final receipts = await (_database.select(_database.receipts)).get();
    for (final receipt in receipts) {
      await permanentlyDeleteReceipt(receipt.id);
    }
    return receipts.length;
  }

  Stream<AppSetting> watchAppSettings() {
    return (_database.select(_database.appSettings)
          ..where((settings) => settings.id.equals(1)))
        .watchSingleOrNull()
        .map(
          (settings) =>
              settings ??
              const AppSetting(
                id: 1,
                trashRetentionDays: 30,
                autoSaveReceipt: false,
                multiReceiptScan: false,
                hasCompletedProfileSetup: false,
              ),
        );
  }

  Stream<int> watchTrashRetentionDays() {
    return watchAppSettings().map((settings) => settings.trashRetentionDays);
  }

  Future<void> updateTrashRetentionDays(int days) async {
    if (days < 1) {
      throw ArgumentError.value(days, 'days', 'Must be at least one day.');
    }
    final existing = await (_database.select(_database.appSettings)
          ..where((settings) => settings.id.equals(1)))
        .getSingleOrNull();
    await _database.into(_database.appSettings).insertOnConflictUpdate(
          AppSettingsCompanion.insert(
            id: const Value(1),
            trashRetentionDays: Value(days),
            autoSaveReceipt: Value(existing?.autoSaveReceipt ?? false),
            multiReceiptScan: Value(existing?.multiReceiptScan ?? false),
            hasCompletedProfileSetup:
                Value(existing?.hasCompletedProfileSetup ?? false),
          ),
        );
  }

  Stream<bool> watchAutoSaveReceipt() {
    return watchAppSettings().map((settings) => settings.autoSaveReceipt);
  }

  Future<void> updateAutoSaveReceipt(bool enabled) async {
    final existing = await (_database.select(_database.appSettings)
          ..where((settings) => settings.id.equals(1)))
        .getSingleOrNull();
    await _database.into(_database.appSettings).insertOnConflictUpdate(
          AppSettingsCompanion.insert(
            id: const Value(1),
            trashRetentionDays: Value(existing?.trashRetentionDays ?? 30),
            autoSaveReceipt: Value(enabled),
            multiReceiptScan: Value(existing?.multiReceiptScan ?? false),
            hasCompletedProfileSetup:
                Value(existing?.hasCompletedProfileSetup ?? false),
          ),
        );
  }

  Stream<bool> watchMultiReceiptScan() {
    return watchAppSettings().map((settings) => settings.multiReceiptScan);
  }

  Future<void> updateMultiReceiptScan(bool enabled) async {
    final existing = await (_database.select(_database.appSettings)
          ..where((settings) => settings.id.equals(1)))
        .getSingleOrNull();
    await _database.into(_database.appSettings).insertOnConflictUpdate(
          AppSettingsCompanion.insert(
            id: const Value(1),
            trashRetentionDays: Value(existing?.trashRetentionDays ?? 30),
            autoSaveReceipt: Value(existing?.autoSaveReceipt ?? false),
            multiReceiptScan: Value(enabled),
            hasCompletedProfileSetup:
                Value(existing?.hasCompletedProfileSetup ?? false),
          ),
        );
  }

  Stream<bool> watchHasCompletedProfileSetup() {
    return watchAppSettings().map((settings) => settings.hasCompletedProfileSetup);
  }

  Future<void> updateHasCompletedProfileSetup(bool completed) async {
    final existing = await (_database.select(_database.appSettings)
          ..where((settings) => settings.id.equals(1)))
        .getSingleOrNull();
    await _database.into(_database.appSettings).insertOnConflictUpdate(
          AppSettingsCompanion.insert(
            id: const Value(1),
            trashRetentionDays: Value(existing?.trashRetentionDays ?? 30),
            autoSaveReceipt: Value(existing?.autoSaveReceipt ?? false),
            multiReceiptScan: Value(existing?.multiReceiptScan ?? false),
            hasCompletedProfileSetup: Value(completed),
          ),
        );
  }

  Future<void> emptyDeletedReceipts() async {
    final deleted = await (_database.select(
      _database.receipts,
    )..where((receipt) => receipt.isDeleted)).get();
    for (final receipt in deleted) {
      await permanentlyDeleteReceipt(receipt.id);
    }
  }
}

class _ReceiptDetailsBuilder {
  _ReceiptDetailsBuilder(this.receipt);

  final Receipt receipt;
  final items = <String, ReceiptItem>{};
  final attachments = <String, ReceiptAttachment>{};

  ReceiptWithDetails build() => ReceiptWithDetails(
    receipt: receipt,
    items: items.values.toList()
      ..sort((left, right) => left.sortOrder.compareTo(right.sortOrder)),
    attachments: attachments.values.toList()
      ..sort((left, right) => left.segmentIndex.compareTo(right.segmentIndex)),
  );
}

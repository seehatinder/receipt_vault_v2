import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:receipt_vault_v2/data/repositories/receipt_repository.dart';

enum ExpenseType { personal, business }

enum ReceiptSortOption { dateNewest, dateOldest, amountHighest, amountLowest }

enum ReceiptDatePreset {
  allTime,
  today,
  thisWeek,
  thisMonth,
  thisYear,
  customRange,
}

class ReceiptSearchFilter {
  const ReceiptSearchFilter({
    this.query = '',
    this.dateRange,
    this.datePreset = ReceiptDatePreset.allTime,
    this.merchant,
    this.category,
    this.expenseType,
    this.visibility = 'all',
    this.uploadedByUserId,
    this.minAmount,
    this.maxAmount,
    this.sortBy = ReceiptSortOption.dateNewest,
  });

  final String query;
  final DateTimeRange<DateTime>? dateRange;
  final ReceiptDatePreset datePreset;
  final String? merchant;
  final String? category;
  final ExpenseType? expenseType;
  final String? visibility;
  final String? uploadedByUserId;
  final double? minAmount;
  final double? maxAmount;
  final ReceiptSortOption sortBy;

  int get activeFilterCount {
    var count = 0;
    if (query.trim().isNotEmpty) count++;
    if (dateRange != null) count++;
    if (merchant != null) count++;
    if (category != null) count++;
    if (expenseType != null) count++;
    if (visibility != null && visibility != 'all') count++;
    if (uploadedByUserId != null) count++;
    if (minAmount != null) count++;
    if (maxAmount != null) count++;
    return count;
  }

  bool get hasActiveFilters => activeFilterCount > 0;

  ReceiptSearchFilter copyWith({
    String? query,
    DateTimeRange<DateTime>? dateRange,
    bool clearDateRange = false,
    ReceiptDatePreset? datePreset,
    String? merchant,
    bool clearMerchant = false,
    String? category,
    bool clearCategory = false,
    ExpenseType? expenseType,
    bool clearExpenseType = false,
    String? visibility,
    String? uploadedByUserId,
    bool clearUploadedByUserId = false,
    double? minAmount,
    bool clearMinAmount = false,
    double? maxAmount,
    bool clearMaxAmount = false,
    ReceiptSortOption? sortBy,
  }) {
    return ReceiptSearchFilter(
      query: query ?? this.query,
      dateRange: clearDateRange ? null : dateRange ?? this.dateRange,
      datePreset: datePreset ?? this.datePreset,
      merchant: clearMerchant ? null : merchant ?? this.merchant,
      category: clearCategory ? null : category ?? this.category,
      expenseType: clearExpenseType ? null : expenseType ?? this.expenseType,
      visibility: visibility ?? this.visibility,
      uploadedByUserId: clearUploadedByUserId
          ? null
          : uploadedByUserId ?? this.uploadedByUserId,
      minAmount: clearMinAmount ? null : minAmount ?? this.minAmount,
      maxAmount: clearMaxAmount ? null : maxAmount ?? this.maxAmount,
      sortBy: sortBy ?? this.sortBy,
    );
  }

  ReceiptSearchFilter clearAll() => const ReceiptSearchFilter();

  ReceiptSearchFilter withDatePreset(
    ReceiptDatePreset preset, {
    DateTime? now,
  }) {
    final today = now ?? DateTime.now();
    final startOfToday = DateTime(today.year, today.month, today.day);
    final DateTimeRange<DateTime>? range = switch (preset) {
      ReceiptDatePreset.allTime => null,
      ReceiptDatePreset.today => DateTimeRange(
        start: startOfToday,
        end: startOfToday.add(const Duration(days: 1)),
      ),
      ReceiptDatePreset.thisWeek => DateTimeRange(
        start: startOfToday.subtract(Duration(days: today.weekday - 1)),
        end: startOfToday.add(const Duration(days: 1)),
      ),
      ReceiptDatePreset.thisMonth => DateTimeRange(
        start: DateTime(today.year, today.month),
        end: startOfToday.add(const Duration(days: 1)),
      ),
      ReceiptDatePreset.thisYear => DateTimeRange(
        start: DateTime(today.year),
        end: startOfToday.add(const Duration(days: 1)),
      ),
      ReceiptDatePreset.customRange => dateRange,
    };
    return copyWith(
      datePreset: preset,
      dateRange: range,
      clearDateRange: range == null,
    );
  }
}

class ReceiptSearchFilterNotifier extends StateNotifier<ReceiptSearchFilter> {
  ReceiptSearchFilterNotifier() : super(const ReceiptSearchFilter());

  void update(ReceiptSearchFilter filter) => state = filter;

  void setQuery(String query) => state = state.copyWith(query: query);

  void clearAll() => state = state.clearAll();
}

final receiptSearchFilterProvider =
    StateNotifierProvider<ReceiptSearchFilterNotifier, ReceiptSearchFilter>(
      (ref) => ReceiptSearchFilterNotifier(),
    );

List<ReceiptWithDetails> applyReceiptSearchFilter(
  List<ReceiptWithDetails> receipts,
  ReceiptSearchFilter filter,
) {
  final query = filter.query.trim().toLowerCase();
  final end = filter.dateRange?.end;
  final filtered = receipts.where((details) {
    final receipt = details.receipt;
    if (query.isNotEmpty) {
      final receiptMatches = [
        receipt.merchantName,
        receipt.receiptNumber ?? '',
        receipt.notes,
        receipt.rawOcrText,
      ].any((value) => value.toLowerCase().contains(query));
      final itemMatches = details.items.any(
        (item) =>
            item.itemName.toLowerCase().contains(query) ||
            (item.itemCode?.toLowerCase().contains(query) ?? false),
      );
      if (!receiptMatches && !itemMatches) return false;
    }

    final range = filter.dateRange;
    if (range != null &&
        (receipt.receiptDate.isBefore(range.start) ||
            (end != null && !receipt.receiptDate.isBefore(end)))) {
      return false;
    }
    if (filter.merchant != null &&
        receipt.merchantName.toLowerCase() != filter.merchant!.toLowerCase()) {
      return false;
    }
    if (filter.category != null &&
        !details.items.any(
          (item) =>
              item.categoryName.toLowerCase() == filter.category!.toLowerCase(),
        )) {
      return false;
    }
    if (filter.expenseType != null &&
        receipt.expenseType != filter.expenseType!.name) {
      return false;
    }
    if (filter.visibility == 'shared' && !receipt.isSharedWithFamily) {
      return false;
    }
    if (filter.visibility == 'private' && receipt.isSharedWithFamily) {
      return false;
    }
    if (filter.uploadedByUserId != null &&
        receipt.uploadedByUserId != filter.uploadedByUserId) {
      return false;
    }
    if (filter.minAmount != null && receipt.total < filter.minAmount!) {
      return false;
    }
    if (filter.maxAmount != null && receipt.total > filter.maxAmount!) {
      return false;
    }
    return true;
  }).toList();

  filtered.sort((left, right) {
    final leftReceipt = left.receipt;
    final rightReceipt = right.receipt;
    return switch (filter.sortBy) {
      ReceiptSortOption.dateNewest => rightReceipt.receiptDate.compareTo(
        leftReceipt.receiptDate,
      ),
      ReceiptSortOption.dateOldest => leftReceipt.receiptDate.compareTo(
        rightReceipt.receiptDate,
      ),
      ReceiptSortOption.amountHighest => rightReceipt.total.compareTo(
        leftReceipt.total,
      ),
      ReceiptSortOption.amountLowest => leftReceipt.total.compareTo(
        rightReceipt.total,
      ),
    };
  });
  return filtered;
}

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:receipt_vault_v2/app/theme.dart';
import 'package:receipt_vault_v2/data/database/app_database.dart';
import 'package:receipt_vault_v2/data/providers.dart';
import 'package:receipt_vault_v2/data/repositories/receipt_repository.dart';
import 'package:receipt_vault_v2/features/receipts/providers/receipt_search_provider.dart';

class ReceiptListPage extends ConsumerStatefulWidget {
  const ReceiptListPage({super.key});

  @override
  ConsumerState<ReceiptListPage> createState() => _ReceiptListPageState();
}

class _ReceiptListPageState extends ConsumerState<ReceiptListPage> {
  final _searchController = TextEditingController();
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _searchController.text = ref.read(receiptSearchFilterProvider).query;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) {
        ref.read(receiptSearchFilterProvider.notifier).setQuery(value);
      }
    });
  }

  void _openFilters() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => const ReceiptFilterSheet(),
    );
  }

  Future<void> _confirmMoveToTrash(String receiptId) async {
    final retentionDays =
        ref.read(trashRetentionDaysProvider).valueOrNull ?? 30;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Move to Deleted?'),
        content: Text(
          'This receipt will be permanently deleted after $retentionDays days.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Move to Deleted'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref.read(receiptRepositoryProvider).moveReceiptToTrash(receiptId);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: const Text('Receipt moved to Deleted.'),
            action: SnackBarAction(
              label: 'Undo',
              onPressed: () async {
                try {
                  await ref
                      .read(receiptRepositoryProvider)
                      .restoreReceipt(receiptId);
                } catch (error) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Could not restore receipt: $error'),
                      ),
                    );
                  }
                }
              },
            ),
          ),
        );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not move receipt to Deleted: $error')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<ReceiptSearchFilter>(receiptSearchFilterProvider, (
      previous,
      next,
    ) {
      if (_searchController.text != next.query) {
        _searchController.value = TextEditingValue(
          text: next.query,
          selection: TextSelection.collapsed(offset: next.query.length),
        );
      }
    });
    final filter = ref.watch(receiptSearchFilterProvider);
    final receiptState = ref.watch(receiptsStreamProvider);
    final receipts = ref.watch(filteredReceiptsProvider);
    final deletedCount =
        ref.watch(deletedReceiptsStreamProvider).valueOrNull?.length ?? 0;
    if (receiptState.isLoading && !receiptState.hasValue) {
      return const Center(child: CircularProgressIndicator());
    }
    if (receiptState.hasError) {
      return Center(
        child: Text('Could not load receipts: ${receiptState.error}'),
      );
    }

    final total = receipts.fold<double>(
      0,
      (sum, details) => sum + details.receipt.total,
    );
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  onChanged: _onSearchChanged,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText:
                        'Search merchant, item, SKU/code, or receipt #...',
                    filled: true,
                    fillColor: AppColors.card,
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _searchController.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear search',
                            onPressed: () {
                              _debounce?.cancel();
                              _searchController.clear();
                              ref
                                  .read(receiptSearchFilterProvider.notifier)
                                  .setQuery('');
                            },
                            icon: const Icon(Icons.close_rounded),
                          ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(18),
                      borderSide: const BorderSide(color: AppColors.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(18),
                      borderSide: const BorderSide(color: AppColors.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(18),
                      borderSide: const BorderSide(
                        color: AppColors.primary,
                        width: 1.5,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _FilterButton(
                count: filter.activeFilterCount,
                onPressed: _openFilters,
              ),
              const SizedBox(width: 8),
              _DeletedReceiptsButton(
                count: deletedCount,
                onPressed: () => context.push('/deleted'),
              ),
            ],
          ),
        ),
        _QuickFilterRow(filter: filter),
        if (filter.hasActiveFilters)
          Container(
            margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              color: AppColors.softGoldSurface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.primaryContainer),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Showing ${receipts.length} receipts • Total ${NumberFormat.currency(name: 'CAD').format(total)}',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                TextButton(
                  onPressed: () {
                    _debounce?.cancel();
                    _searchController.clear();
                    ref.read(receiptSearchFilterProvider.notifier).clearAll();
                  },
                  child: const Text('Clear'),
                ),
              ],
            ),
          ),
        Expanded(
          child: receipts.isEmpty
              ? _EmptyReceipts(
                  hasFilters: filter.hasActiveFilters,
                  onReset: () {
                    _debounce?.cancel();
                    _searchController.clear();
                    ref.read(receiptSearchFilterProvider.notifier).clearAll();
                  },
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                  itemCount: receipts.length,
                  separatorBuilder: (context, index) =>
                      const SizedBox(height: 10),
                  itemBuilder: (context, index) => _ReceiptTile(
                    details: receipts[index],
                    query: filter.query,
                    onDelete: () =>
                        _confirmMoveToTrash(receipts[index].receipt.id),
                  ),
                ),
        ),
      ],
    );
  }
}

class _DeletedReceiptsButton extends StatelessWidget {
  const _DeletedReceiptsButton({required this.count, required this.onPressed});

  final int count;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 48,
    height: 52,
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: IconButton.filledTonal(
            tooltip: 'Deleted receipts',
            onPressed: onPressed,
            style: IconButton.styleFrom(
              backgroundColor: AppColors.softGoldSurface,
              foregroundColor: AppColors.darkGoldText,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: AppColors.border),
              ),
            ),
            icon: const Icon(Icons.delete_outline_rounded),
          ),
        ),
        if (count > 0)
          Positioned(
            right: -3,
            top: -4,
            child: Container(
              constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: const BoxDecoration(
                color: AppColors.primary,
                shape: BoxShape.circle,
              ),
              child: Text(
                '$count',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppColors.onPrimary,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class _FilterButton extends StatelessWidget {
  const _FilterButton({required this.count, required this.onPressed});

  final int count;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 52,
    height: 52,
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: IconButton.filledTonal(
            tooltip: 'Filters',
            onPressed: onPressed,
            style: IconButton.styleFrom(
              backgroundColor: AppColors.primaryContainer,
              foregroundColor: AppColors.onPrimary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            icon: const Icon(Icons.tune_rounded),
          ),
        ),
        if (count > 0)
          Positioned(
            right: -3,
            top: -4,
            child: Container(
              constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: const BoxDecoration(
                color: AppColors.primary,
                shape: BoxShape.circle,
              ),
              child: Text(
                '$count',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppColors.onPrimary,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class _QuickFilterRow extends ConsumerWidget {
  const _QuickFilterRow({required this.filter});

  final ReceiptSearchFilter filter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(receiptSearchFilterProvider.notifier);
    return SizedBox(
      height: 50,
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        scrollDirection: Axis.horizontal,
        children: [
          _QuickChip(
            label: 'All',
            selected:
                filter.expenseType == null &&
                (filter.visibility == null || filter.visibility == 'all'),
            onTap: () => notifier.update(
              filter.copyWith(clearExpenseType: true, visibility: 'all'),
            ),
          ),
          _QuickChip(
            label: 'Personal',
            selected: filter.expenseType == ExpenseType.personal,
            onTap: () => notifier.update(
              filter.copyWith(expenseType: ExpenseType.personal),
            ),
          ),
          _QuickChip(
            label: 'Business',
            selected: filter.expenseType == ExpenseType.business,
            onTap: () => notifier.update(
              filter.copyWith(expenseType: ExpenseType.business),
            ),
          ),
          _QuickChip(
            label: 'Shared',
            selected: filter.visibility == 'shared',
            onTap: () => notifier.update(filter.copyWith(visibility: 'shared')),
          ),
          _PopupFilterChip<ReceiptDatePreset>(
            label: filter.dateRange == null
                ? 'Date'
                : _datePresetLabel(filter.datePreset),
            icon: Icons.keyboard_arrow_down_rounded,
            selected: filter.dateRange != null,
            values: ReceiptDatePreset.values
                .where((preset) => preset != ReceiptDatePreset.customRange)
                .toList(),
            valueLabel: _datePresetLabel,
            onSelected: (preset) =>
                notifier.update(filter.withDatePreset(preset)),
          ),
          _PopupFilterChip<String>(
            label: filter.category ?? 'Category',
            icon: Icons.keyboard_arrow_down_rounded,
            selected: filter.category != null,
            values: const [
              'Grocery',
              'Fuel',
              'Electronics',
              'Health',
              'Restaurant',
              'Travel',
              'Utilities',
              'Uncategorized',
              '',
            ],
            valueLabel: (value) => value.isEmpty ? 'All categories' : value,
            onSelected: (value) => notifier.update(
              value.isEmpty
                  ? filter.copyWith(clearCategory: true)
                  : filter.copyWith(category: value),
            ),
          ),
          _PopupFilterChip<ReceiptSortOption>(
            label: 'Sort: ${_sortLabel(filter.sortBy)}',
            icon: Icons.keyboard_arrow_down_rounded,
            selected: filter.sortBy != ReceiptSortOption.dateNewest,
            values: ReceiptSortOption.values,
            valueLabel: _sortLabel,
            onSelected: (value) =>
                notifier.update(filter.copyWith(sortBy: value)),
          ),
        ],
      ),
    );
  }
}

class _QuickChip extends StatelessWidget {
  const _QuickChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: ActionChip(
      onPressed: onTap,
      label: Text(label),
      backgroundColor: selected ? AppColors.primary : AppColors.card,
      side: BorderSide(color: selected ? AppColors.primary : AppColors.border),
      labelStyle: TextStyle(
        color: AppColors.onPrimary,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
      ),
    ),
  );
}

class _PopupFilterChip<T> extends StatelessWidget {
  const _PopupFilterChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.values,
    required this.valueLabel,
    required this.onSelected,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final List<T> values;
  final String Function(T) valueLabel;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: PopupMenuButton<T>(
      onSelected: onSelected,
      itemBuilder: (context) => values
          .map(
            (value) =>
                PopupMenuItem<T>(value: value, child: Text(valueLabel(value))),
          )
          .toList(),
      child: Chip(
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [Text(label), Icon(icon, size: 18)],
        ),
        backgroundColor: selected ? AppColors.primary : AppColors.card,
        side: BorderSide(
          color: selected ? AppColors.primary : AppColors.border,
        ),
        labelStyle: TextStyle(
          color: AppColors.onPrimary,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
    ),
  );
}

class _ReceiptTile extends StatelessWidget {
  const _ReceiptTile({
    required this.details,
    required this.query,
    required this.onDelete,
  });

  final ReceiptWithDetails details;
  final String query;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final receipt = details.receipt;
    final textOnlyMatch = _matchesOnlyScannedText(query, details);
    return Card(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => context.push('/receipts/${receipt.id}'),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: AppColors.softGoldSurface,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        _sourceIcon(receipt.sourceType),
                        color: const Color(0xFFB45309),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            receipt.merchantName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.onPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            NumberFormat.currency(name: receipt.currency)
                                .format(receipt.total),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.currencyTextStyle(
                              const TextStyle(
                                color: AppColors.onPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                DateFormat.yMMMd().format(receipt.receiptDate),
                                style: const TextStyle(
                                  color: AppColors.mutedText,
                                  fontSize: 12,
                                ),
                              ),
                              _ExpenseTypePill(
                                expenseType: receipt.expenseType,
                              ),
                              Text(
                                '${details.items.length} items',
                                style: const TextStyle(
                                  color: AppColors.mutedText,
                                  fontSize: 12,
                                ),
                              ),
                              if (textOnlyMatch)
                                const Text(
                                  'OCR match',
                                  style: TextStyle(
                                    color: AppColors.darkGoldText,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 4),
            IconButton(
              tooltip: 'Move to Deleted',
              onPressed: onDelete,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              style: ButtonStyle(
                foregroundColor: const WidgetStatePropertyAll(
                  Color(0xFFDC2626),
                ),
                overlayColor: WidgetStateProperty.resolveWith(
                  (states) =>
                      states.contains(WidgetState.hovered) ||
                          states.contains(WidgetState.pressed)
                      ? const Color(0xFFFEE2E2)
                      : null,
                ),
              ),
              icon: const Icon(Icons.delete_outline_rounded, size: 30),
            ),
          ],
        ),
      ),
    );
  }

  bool _matchesOnlyScannedText(String value, ReceiptWithDetails details) {
    final query = value.trim().toLowerCase();
    if (query.isEmpty) return false;
    final receipt = details.receipt;
    final matchesOtherFields = [
      receipt.merchantName,
      receipt.receiptNumber ?? '',
      receipt.notes,
      ...details.items.expand((item) => [item.itemName, item.itemCode ?? '']),
    ].any((field) => field.toLowerCase().contains(query));
    return !matchesOtherFields &&
        receipt.rawOcrText.toLowerCase().contains(query);
  }
}

class _ExpenseTypePill extends StatelessWidget {
  const _ExpenseTypePill({required this.expenseType});

  final String expenseType;

  @override
  Widget build(BuildContext context) {
    final isBusiness = expenseType == ExpenseType.business.name;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: isBusiness
            ? AppColors.primaryContainer
            : const Color(0xFFF3F4F6),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        isBusiness ? 'Business' : 'Personal',
        style: TextStyle(
          color: isBusiness ? const Color(0xFF92400E) : AppColors.mutedText,
          fontSize: 10,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _EmptyReceipts extends StatelessWidget {
  const _EmptyReceipts({required this.hasFilters, required this.onReset});

  final bool hasFilters;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.search_off_rounded,
                size: 48,
                color: AppColors.mutedText,
              ),
              const SizedBox(height: 12),
              Text(
                hasFilters
                    ? 'No receipts match these filters'
                    : 'Your receipt vault is ready',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Text(
                hasFilters
                    ? 'Try adjusting your search or clearing the filters.'
                    : 'Capture a receipt or import a PDF invoice.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: AppColors.mutedText),
              ),
              if (hasFilters) ...[
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: onReset,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.onPrimary,
                  ),
                  child: const Text('Reset Filters'),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

class ReceiptFilterSheet extends ConsumerStatefulWidget {
  const ReceiptFilterSheet({super.key});

  @override
  ConsumerState<ReceiptFilterSheet> createState() => _ReceiptFilterSheetState();
}

class _ReceiptFilterSheetState extends ConsumerState<ReceiptFilterSheet> {
  late ReceiptSearchFilter _draft;
  late final TextEditingController _minAmount;
  late final TextEditingController _maxAmount;
  String? _amountError;

  static const _categories = [
    'Grocery',
    'Fuel',
    'Electronics',
    'Health',
    'Restaurant',
    'Travel',
    'Utilities',
    'Uncategorized',
  ];

  @override
  void initState() {
    super.initState();
    _draft = ref.read(receiptSearchFilterProvider);
    _minAmount = TextEditingController(
      text: _draft.minAmount?.toString() ?? '',
    );
    _maxAmount = TextEditingController(
      text: _draft.maxAmount?.toString() ?? '',
    );
  }

  @override
  void dispose() {
    _minAmount.dispose();
    _maxAmount.dispose();
    super.dispose();
  }

  void _update(ReceiptSearchFilter Function(ReceiptSearchFilter) update) {
    setState(() => _draft = update(_draft));
  }

  Future<void> _pickCustomDates() async {
    final selected = await showDateRangePicker(
      context: context,
      firstDate: DateTime(1990),
      lastDate: DateTime.now(),
      initialDateRange: _draft.dateRange == null
          ? null
          : DateTimeRange(
              start: _draft.dateRange!.start,
              end: _draft.dateRange!.end.subtract(const Duration(days: 1)),
            ),
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: Theme.of(context).colorScheme.copyWith(
            primary: AppColors.primary,
            onPrimary: AppColors.onPrimary,
            surface: AppColors.card,
          ),
        ),
        child: child!,
      ),
    );
    if (selected == null || !mounted) return;
    final exclusiveEnd = DateTime(
      selected.end.year,
      selected.end.month,
      selected.end.day,
    ).add(const Duration(days: 1));
    _update(
      (filter) => filter.copyWith(
        datePreset: ReceiptDatePreset.customRange,
        dateRange: DateTimeRange(start: selected.start, end: exclusiveEnd),
      ),
    );
  }

  void _apply() {
    final min = _minAmount.text.trim().isEmpty
        ? null
        : double.tryParse(_minAmount.text.trim());
    final max = _maxAmount.text.trim().isEmpty
        ? null
        : double.tryParse(_maxAmount.text.trim());
    if ((_minAmount.text.trim().isNotEmpty && min == null) ||
        (_maxAmount.text.trim().isNotEmpty && max == null) ||
        (min != null && max != null && min > max)) {
      setState(() {
        _amountError = 'Enter valid amounts; minimum must not exceed maximum.';
      });
      return;
    }
    final updated = _draft.copyWith(
      minAmount: min,
      clearMinAmount: min == null,
      maxAmount: max,
      clearMaxAmount: max == null,
    );
    ref.read(receiptSearchFilterProvider.notifier).update(updated);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final merchants =
        ref.watch(distinctMerchantsProvider).valueOrNull ?? const [];
    final group = ref.watch(familyGroupProvider).valueOrNull;
    final members = group == null
        ? const <FamilyMember>[]
        : ref.watch(familyMembersProvider(group.id)).valueOrNull ?? const [];
    return FractionallySizedBox(
      heightFactor: 0.94,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Search & Filters',
                    style: Theme.of(context).textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  tooltip: 'Close filters',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
              children: [
                _SectionTitle('Date Range'),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: ReceiptDatePreset.values
                      .where(
                        (preset) => preset != ReceiptDatePreset.customRange,
                      )
                      .map(
                        (preset) => _ChoiceFilterChip(
                          label: _datePresetLabel(preset),
                          selected: _draft.datePreset == preset,
                          onSelected: () => _update(
                            (filter) => filter.withDatePreset(preset),
                          ),
                        ),
                      )
                      .toList(),
                ),
                const SizedBox(height: 6),
                OutlinedButton.icon(
                  onPressed: _pickCustomDates,
                  icon: const Icon(Icons.date_range_rounded),
                  label: Text(
                    _draft.dateRange == null
                        ? 'Pick Custom Dates'
                        : '${DateFormat.yMMMd().format(_draft.dateRange!.start)} – ${DateFormat.yMMMd().format(_draft.dateRange!.end.subtract(const Duration(days: 1)))}',
                  ),
                ),
                const SizedBox(height: 18),
                _SectionTitle('Expense Type'),
                SegmentedButton<ExpenseType?>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: null, label: Text('All')),
                    ButtonSegment(
                      value: ExpenseType.personal,
                      label: Text('Personal'),
                    ),
                    ButtonSegment(
                      value: ExpenseType.business,
                      label: Text('Business'),
                    ),
                  ],
                  selected: {_draft.expenseType},
                  onSelectionChanged: (value) => _update(
                    (filter) => value.single == null
                        ? filter.copyWith(clearExpenseType: true)
                        : filter.copyWith(expenseType: value.single),
                  ),
                ),
                const SizedBox(height: 18),
                _SectionTitle('Merchant'),
                DropdownButtonFormField<String?>(
                  initialValue: _draft.merchant,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    labelText: 'Any merchant',
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('Any merchant'),
                    ),
                    ...merchants.map(
                      (merchant) => DropdownMenuItem<String?>(
                        value: merchant,
                        child: Text(merchant),
                      ),
                    ),
                  ],
                  onChanged: (value) => _update(
                    (filter) => value == null
                        ? filter.copyWith(clearMerchant: true)
                        : filter.copyWith(merchant: value),
                  ),
                ),
                const SizedBox(height: 18),
                _SectionTitle('Category'),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    _ChoiceFilterChip(
                      label: 'All',
                      selected: _draft.category == null,
                      onSelected: () => _update(
                        (filter) => filter.copyWith(clearCategory: true),
                      ),
                    ),
                    ..._categories.map(
                      (category) => _ChoiceFilterChip(
                        label: category,
                        selected: _draft.category == category,
                        onSelected: () => _update(
                          (filter) => filter.category == category
                              ? filter.copyWith(clearCategory: true)
                              : filter.copyWith(category: category),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                _SectionTitle('Household / Member'),
                SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 'all', label: Text('All')),
                    ButtonSegment(value: 'shared', label: Text('Shared')),
                    ButtonSegment(value: 'private', label: Text('Private')),
                  ],
                  selected: {_draft.visibility ?? 'all'},
                  onSelectionChanged: (value) => _update(
                    (filter) => filter.copyWith(visibility: value.first),
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String?>(
                  initialValue: _draft.uploadedByUserId,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    labelText: 'Uploaded by anyone',
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('Anyone'),
                    ),
                    ...members.map(
                      (member) => DropdownMenuItem<String?>(
                        value: member.userId,
                        child: Text(member.name),
                      ),
                    ),
                  ],
                  onChanged: (value) => _update(
                    (filter) => value == null
                        ? filter.copyWith(clearUploadedByUserId: true)
                        : filter.copyWith(uploadedByUserId: value),
                  ),
                ),
                const SizedBox(height: 18),
                _SectionTitle('Total Amount Range'),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _minAmount,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Min (\$)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: _maxAmount,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Max (\$)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                if (_amountError != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _amountError!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                _SectionTitle('Sort By'),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: ReceiptSortOption.values
                      .map(
                        (option) => _ChoiceFilterChip(
                          label: _sortLabel(option),
                          selected: _draft.sortBy == option,
                          onSelected: () => _update(
                            (filter) => filter.copyWith(sortBy: option),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(20, 10, 20, 14),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      setState(() {
                        _draft = const ReceiptSearchFilter();
                        _minAmount.clear();
                        _maxAmount.clear();
                        _amountError = null;
                      });
                    },
                    child: const Text('Reset'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: _apply,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: AppColors.onPrimary,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    child: const Text('Apply Filters'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ChoiceFilterChip extends StatelessWidget {
  const _ChoiceFilterChip({
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) => FilterChip(
    label: Text(label),
    selected: selected,
    onSelected: (_) => onSelected(),
    showCheckmark: false,
    selectedColor: AppColors.primary,
    backgroundColor: AppColors.card,
    side: BorderSide(color: selected ? AppColors.primary : AppColors.border),
    labelStyle: TextStyle(
      color: AppColors.onPrimary,
      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
    ),
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 9),
    child: Text(
      title,
      style: Theme.of(context).textTheme.titleSmall
          ?.copyWith(fontWeight: FontWeight.w700),
    ),
  );
}

String _datePresetLabel(ReceiptDatePreset preset) => switch (preset) {
  ReceiptDatePreset.allTime => 'All Time',
  ReceiptDatePreset.today => 'Today',
  ReceiptDatePreset.thisWeek => 'This Week',
  ReceiptDatePreset.thisMonth => 'This Month',
  ReceiptDatePreset.thisYear => 'This Year',
  ReceiptDatePreset.customRange => 'Custom Range',
};

String _sortLabel(ReceiptSortOption option) => switch (option) {
  ReceiptSortOption.dateNewest => 'Newest',
  ReceiptSortOption.dateOldest => 'Oldest',
  ReceiptSortOption.amountHighest => 'Highest Total',
  ReceiptSortOption.amountLowest => 'Lowest Total',
};

IconData _sourceIcon(String source) => switch (source) {
  'camera' => Icons.camera_alt_rounded,
  'photo' => Icons.photo_outlined,
  'pdf' || 'email_invoice' => Icons.picture_as_pdf_outlined,
  _ => Icons.receipt_long_rounded,
};

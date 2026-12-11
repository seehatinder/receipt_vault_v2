import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:receipt_vault_v2/app/theme.dart';
import 'package:receipt_vault_v2/data/providers.dart';
import 'package:receipt_vault_v2/data/repositories/receipt_repository.dart';

enum _ReportTimeframe { thisMonth, last3Months, yearToDate, allTime }
enum _ReportScope { all, personal, business }

class ReportsPage extends ConsumerStatefulWidget {
  const ReportsPage({super.key});

  @override
  ConsumerState<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends ConsumerState<ReportsPage> {
  _ReportTimeframe _timeframe = _ReportTimeframe.thisMonth;
  _ReportScope _scope = _ReportScope.all;

  @override
  Widget build(BuildContext context) {
    final profileState = ref.watch(userProfileProvider);
    final profile = profileState.valueOrNull;
    final currencySymbol = profile?.currency == 'USD' ? 'USD \$' : 'CAD \$';

    final receiptsState = ref.watch(receiptsStreamProvider);
    final allReceipts = receiptsState.valueOrNull ?? const [];
    final filteredReceipts = _filterReceipts(allReceipts, _timeframe, _scope);

    final totalSpend = filteredReceipts.fold<double>(
      0.0,
      (sum, r) => sum + r.receipt.total,
    );
    final personalSpend = filteredReceipts
        .where((r) => r.receipt.expenseType == 'personal')
        .fold<double>(0.0, (sum, r) => sum + r.receipt.total);
    final businessSpend = filteredReceipts
        .where((r) => r.receipt.expenseType == 'business')
        .fold<double>(0.0, (sum, r) => sum + r.receipt.total);
    final receiptCount = filteredReceipts.length;
    final avgSpend = receiptCount > 0 ? totalSpend / receiptCount : 0.0;

    final categoryBreakdown = _calculateCategoryBreakdown(filteredReceipts);
    final topMerchants = _calculateTopMerchants(filteredReceipts);
    final monthlyTrends = _calculateMonthlyTrends(filteredReceipts);

    return Scaffold(
      backgroundColor: AppColors.appSurface,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          _buildHeader(context, filteredReceipts, currencySymbol),
          const SizedBox(height: 14),
          _buildFilterBar(context),
          const SizedBox(height: 16),
          _buildExecutiveSummaryStrip(
            context,
            totalSpend: totalSpend,
            receiptCount: receiptCount,
            avgSpend: avgSpend,
            personalSpend: personalSpend,
            businessSpend: businessSpend,
            currencySymbol: currencySymbol,
          ),
          const SizedBox(height: 18),
          _buildCategoryBreakdownCard(
            context,
            categories: categoryBreakdown,
            totalSpend: totalSpend,
            currencySymbol: currencySymbol,
          ),
          const SizedBox(height: 18),
          _buildTopMerchantsCard(
            context,
            merchants: topMerchants,
            currencySymbol: currencySymbol,
          ),
          const SizedBox(height: 18),
          _buildMonthlyTrendCard(
            context,
            monthlyData: monthlyTrends,
            currencySymbol: currencySymbol,
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    List<ReceiptWithDetails> filteredReceipts,
    String currencySymbol,
  ) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Spending Reports',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      fontSize: 22,
                    ),
              ),
              const SizedBox(height: 2),
              Text(
                'Analytics & exportable financial summary',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.mutedText,
                    ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        FilledButton.icon(
          onPressed: () => _exportCsv(filteredReceipts, currencySymbol),
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: AppColors.onPrimary,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          icon: const Icon(Icons.download_rounded, size: 18),
          label: const Text(
            'Export CSV',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
          ),
        ),
      ],
    );
  }

  Widget _buildFilterBar(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _TimeframeChip(
                label: 'This Month',
                selected: _timeframe == _ReportTimeframe.thisMonth,
                onTap: () => setState(() => _timeframe = _ReportTimeframe.thisMonth),
              ),
              const SizedBox(width: 6),
              _TimeframeChip(
                label: 'Last 3 Months',
                selected: _timeframe == _ReportTimeframe.last3Months,
                onTap: () => setState(() => _timeframe = _ReportTimeframe.last3Months),
              ),
              const SizedBox(width: 6),
              _TimeframeChip(
                label: 'Year to Date',
                selected: _timeframe == _ReportTimeframe.yearToDate,
                onTap: () => setState(() => _timeframe = _ReportTimeframe.yearToDate),
              ),
              const SizedBox(width: 6),
              _TimeframeChip(
                label: 'All Time',
                selected: _timeframe == _ReportTimeframe.allTime,
                onTap: () => setState(() => _timeframe = _ReportTimeframe.allTime),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            _ScopePill(
              label: 'All',
              selected: _scope == _ReportScope.all,
              onTap: () => setState(() => _scope = _ReportScope.all),
            ),
            const SizedBox(width: 6),
            _ScopePill(
              label: 'Personal',
              selected: _scope == _ReportScope.personal,
              onTap: () => setState(() => _scope = _ReportScope.personal),
            ),
            const SizedBox(width: 6),
            _ScopePill(
              label: 'Business',
              selected: _scope == _ReportScope.business,
              onTap: () => setState(() => _scope = _ReportScope.business),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildExecutiveSummaryStrip(
    BuildContext context, {
    required double totalSpend,
    required int receiptCount,
    required double avgSpend,
    required double personalSpend,
    required double businessSpend,
    required String currencySymbol,
  }) {
    final totalFormatted = _formatCurrency(totalSpend, currencySymbol);
    final avgFormatted = _formatCurrency(avgSpend, currencySymbol);
    final personalFormatted = _formatCurrency(personalSpend, currencySymbol);
    final businessFormatted = _formatCurrency(businessSpend, currencySymbol);

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth > 580;

        final totalCard = Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.softGoldSurface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFFDE68A)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'TOTAL SPEND',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: AppColors.darkGoldText,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                        ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppColors.primaryContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '$receiptCount ${receiptCount == 1 ? 'receipt' : 'receipts'}',
                      style: const TextStyle(
                        color: AppColors.darkGoldText,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                totalFormatted,
                style: AppTheme.currencyTextStyle(
                  Theme.of(context).textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: AppColors.onPrimary,
                      ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Avg. $avgFormatted per receipt',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.mutedText,
                      fontSize: 12,
                    ),
              ),
            ],
          ),
        );

        final splitCard = Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'PERSONAL vs. BUSINESS',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: AppColors.mutedText,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                    ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF3F4F6),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            'Personal',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: AppColors.onPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          personalFormatted,
                          style: AppTheme.currencyTextStyle(
                            const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                              color: AppColors.onPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    width: 1,
                    height: 32,
                    color: AppColors.border,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.primaryContainer,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            'Business',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: AppColors.darkGoldText,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          businessFormatted,
                          style: AppTheme.currencyTextStyle(
                            const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                              color: AppColors.darkGoldText,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        );

        if (isWide) {
          return Row(
            children: [
              Expanded(child: totalCard),
              const SizedBox(width: 12),
              Expanded(child: splitCard),
            ],
          );
        }

        return Column(
          children: [
            totalCard,
            const SizedBox(height: 10),
            splitCard,
          ],
        );
      },
    );
  }

  Widget _buildCategoryBreakdownCard(
    BuildContext context, {
    required List<_ReportCategoryItem> categories,
    required double totalSpend,
    required String currencySymbol,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Spending by Category',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: AppColors.onPrimary,
                    ),
              ),
              if (categories.isNotEmpty)
                Text(
                  '${categories.length} categories',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppColors.mutedText,
                      ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          if (categories.isEmpty)
            _buildEmptyReportState(context)
          else
            Column(
              children: [
                for (final cat in categories) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(
                                    color: cat.color,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  cat.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '(${cat.itemCount} ${cat.itemCount == 1 ? 'item' : 'items'})',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: AppColors.mutedText,
                                  ),
                                ),
                              ],
                            ),
                            Text(
                              '${_formatCurrency(cat.amount, currencySymbol)} (${(cat.percentage * 100).toStringAsFixed(0)}%)',
                              style: AppTheme.currencyTextStyle(
                                const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                  color: AppColors.onPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: cat.percentage.clamp(0.0, 1.0),
                            minHeight: 7,
                            backgroundColor: const Color(0xFFF3F4F6),
                            color: cat.color,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildTopMerchantsCard(
    BuildContext context, {
    required List<_MerchantReportItem> merchants,
    required String currencySymbol,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Top Merchants',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: AppColors.onPrimary,
                    ),
              ),
              if (merchants.isNotEmpty)
                Text(
                  'Top ${merchants.length}',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppColors.mutedText,
                      ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (merchants.isEmpty)
            _buildEmptyReportState(context)
          else
            Column(
              children: [
                for (var i = 0; i < merchants.length; i++) ...[
                  if (i > 0) const Divider(height: 1, color: AppColors.border),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: AppColors.softGoldSurface,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: const Color(0xFFFDE68A),
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            '${i + 1}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: AppColors.darkGoldText,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                merchants[i].name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                  color: AppColors.onPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${merchants[i].count} ${merchants[i].count == 1 ? 'visit' : 'visits'} · Avg. ${_formatCurrency(merchants[i].avgSpend, currencySymbol)}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppColors.mutedText,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          _formatCurrency(
                            merchants[i].totalSpend,
                            currencySymbol,
                          ),
                          style: AppTheme.currencyTextStyle(
                            const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                              color: AppColors.onPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildMonthlyTrendCard(
    BuildContext context, {
    required List<_MonthlyTrendItem> monthlyData,
    required String currencySymbol,
  }) {
    final maxMonthSpend = monthlyData.fold<double>(
      0.0,
      (maxVal, m) => math.max(maxVal, m.totalSpend),
    );

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Monthly Spend Breakdown',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: AppColors.onPrimary,
                    ),
              ),
              if (monthlyData.isNotEmpty)
                Text(
                  '${monthlyData.length} ${monthlyData.length == 1 ? 'month' : 'months'}',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppColors.mutedText,
                      ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          if (monthlyData.isEmpty)
            _buildEmptyReportState(context)
          else
            Column(
              children: [
                for (final month in monthlyData) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              month.label,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                                color: AppColors.onPrimary,
                              ),
                            ),
                            Text(
                              '${_formatCurrency(month.totalSpend, currencySymbol)} (${month.count} ${month.count == 1 ? 'receipt' : 'receipts'})',
                              style: AppTheme.currencyTextStyle(
                                const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12,
                                  color: AppColors.onPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: maxMonthSpend > 0
                                ? (month.totalSpend / maxMonthSpend).clamp(0.0, 1.0)
                                : 0.0,
                            minHeight: 7,
                            backgroundColor: const Color(0xFFF3F4F6),
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildEmptyReportState(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Column(
          children: [
            const Icon(
              Icons.analytics_outlined,
              size: 38,
              color: AppColors.mutedText,
            ),
            const SizedBox(height: 8),
            const Text(
              'No data for selected filter',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: AppColors.onPrimary,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Scan receipts or adjust filter settings above.',
              style: TextStyle(fontSize: 12, color: AppColors.mutedText),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => context.push('/capture'),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.onPrimary,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
              icon: const Icon(Icons.camera_alt_rounded, size: 16),
              label: const Text('Scan Receipt'),
            ),
          ],
        ),
      ),
    );
  }

  List<ReceiptWithDetails> _filterReceipts(
    List<ReceiptWithDetails> receipts,
    _ReportTimeframe timeframe,
    _ReportScope scope,
  ) {
    final now = DateTime.now();
    return receipts.where((r) {
      final receipt = r.receipt;

      if (scope == _ReportScope.personal && receipt.expenseType != 'personal') {
        return false;
      }
      if (scope == _ReportScope.business && receipt.expenseType != 'business') {
        return false;
      }

      if (timeframe == _ReportTimeframe.thisMonth) {
        if (receipt.receiptDate.year != now.year ||
            receipt.receiptDate.month != now.month) {
          return false;
        }
      } else if (timeframe == _ReportTimeframe.last3Months) {
        final cutoff = now.subtract(const Duration(days: 90));
        if (receipt.receiptDate.isBefore(cutoff)) {
          return false;
        }
      } else if (timeframe == _ReportTimeframe.yearToDate) {
        if (receipt.receiptDate.year != now.year) {
          return false;
        }
      }

      return true;
    }).toList();
  }

  List<_ReportCategoryItem> _calculateCategoryBreakdown(
    List<ReceiptWithDetails> receipts,
  ) {
    final totals = <String, double>{};
    final counts = <String, int>{};
    double grandTotal = 0;

    for (final r in receipts) {
      if (r.items.isEmpty) {
        totals['Uncategorized'] =
            (totals['Uncategorized'] ?? 0) + r.receipt.total;
        counts['Uncategorized'] = (counts['Uncategorized'] ?? 0) + 1;
        grandTotal += r.receipt.total;
      } else {
        for (final item in r.items) {
          final name = item.categoryName.trim().isEmpty
              ? 'Uncategorized'
              : item.categoryName.trim();
          totals[name] = (totals[name] ?? 0) + item.lineTotal;
          counts[name] = (counts[name] ?? 0) + 1;
          grandTotal += item.lineTotal;
        }
      }
    }

    if (grandTotal <= 0) return const [];

    final list = totals.entries.map((entry) {
      return _ReportCategoryItem(
        name: entry.key,
        amount: entry.value,
        percentage: entry.value / grandTotal,
        itemCount: counts[entry.key] ?? 0,
        color: _getCategoryColor(entry.key),
      );
    }).toList();

    list.sort((a, b) => b.amount.compareTo(a.amount));
    return list;
  }

  List<_MerchantReportItem> _calculateTopMerchants(
    List<ReceiptWithDetails> receipts,
  ) {
    final totals = <String, double>{};
    final counts = <String, int>{};

    for (final r in receipts) {
      final merchant = r.receipt.merchantName.trim().isEmpty
          ? 'Unknown Store'
          : r.receipt.merchantName.trim();
      totals[merchant] = (totals[merchant] ?? 0) + r.receipt.total;
      counts[merchant] = (counts[merchant] ?? 0) + 1;
    }

    final list = totals.entries.map((entry) {
      final count = counts[entry.key] ?? 1;
      return _MerchantReportItem(
        name: entry.key,
        totalSpend: entry.value,
        count: count,
        avgSpend: entry.value / count,
      );
    }).toList();

    list.sort((a, b) => b.totalSpend.compareTo(a.totalSpend));
    return list.take(5).toList();
  }

  List<_MonthlyTrendItem> _calculateMonthlyTrends(
    List<ReceiptWithDetails> receipts,
  ) {
    final totals = <String, double>{};
    final counts = <String, int>{};
    final dates = <String, DateTime>{};

    for (final r in receipts) {
      final key =
          '${r.receipt.receiptDate.year}-${r.receipt.receiptDate.month.toString().padLeft(2, '0')}';
      totals[key] = (totals[key] ?? 0) + r.receipt.total;
      counts[key] = (counts[key] ?? 0) + 1;
      dates[key] = DateTime(
        r.receipt.receiptDate.year,
        r.receipt.receiptDate.month,
      );
    }

    final sortedKeys = totals.keys.toList()..sort();
    return sortedKeys.map((key) {
      final dt = dates[key]!;
      return _MonthlyTrendItem(
        label: DateFormat('MMM yyyy').format(dt),
        totalSpend: totals[key]!,
        count: counts[key]!,
      );
    }).toList();
  }

  Color _getCategoryColor(String name) {
    return switch (name.toLowerCase()) {
      'grocery' => const Color(0xFF16A34A),
      'fuel' => const Color(0xFF2563EB),
      'electronics' => const Color(0xFF7C3AED),
      'health' => const Color(0xFFDC2626),
      'restaurant' => const Color(0xFFEA580C),
      'travel' => const Color(0xFF0891B2),
      'utilities' => const Color(0xFFCA8A04),
      _ => const Color(0xFF6B7280),
    };
  }

  String _formatCurrency(double amount, String symbol) {
    final formatted = NumberFormat.currency(
      symbol: '',
      decimalDigits: 2,
    ).format(amount);
    return '$symbol $formatted';
  }

  Future<void> _exportCsv(
    List<ReceiptWithDetails> receipts,
    String currencySymbol,
  ) async {
    if (receipts.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('No receipts available to export.')),
        );
      return;
    }

    final buffer = StringBuffer()
      ..writeln(
        'ID,Date,Merchant,Receipt Number,Expense Type,Subtotal,Tax,Total,Currency,Items Count,Notes',
      );

    for (final r in receipts) {
      final receipt = r.receipt;
      final dateStr = DateFormat('yyyy-MM-dd').format(receipt.receiptDate);
      final merchant = _escapeCsv(receipt.merchantName);
      final number = _escapeCsv(receipt.receiptNumber ?? '');
      final notes = _escapeCsv(receipt.notes);
      buffer.writeln(
        '${receipt.id},$dateStr,$merchant,$number,${receipt.expenseType},${receipt.subtotal.toStringAsFixed(2)},${receipt.tax.toStringAsFixed(2)},${receipt.total.toStringAsFixed(2)},${receipt.currency},${r.items.length},$notes',
      );
    }

    final csvContent = buffer.toString();
    await Clipboard.setData(ClipboardData(text: csvContent));

    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'CSV report copied to clipboard! (${receipts.length} receipts exported)',
            ),
            duration: const Duration(seconds: 4),
          ),
        );
    }
  }

  String _escapeCsv(String value) {
    if (value.contains(',') || value.contains('"') || value.contains('\n')) {
      final escaped = value.replaceAll('"', '""');
      return '"$escaped"';
    }
    return value;
  }
}

class _ReportCategoryItem {
  const _ReportCategoryItem({
    required this.name,
    required this.amount,
    required this.percentage,
    required this.itemCount,
    required this.color,
  });

  final String name;
  final double amount;
  final double percentage;
  final int itemCount;
  final Color color;
}

class _MerchantReportItem {
  const _MerchantReportItem({
    required this.name,
    required this.totalSpend,
    required this.count,
    required this.avgSpend,
  });

  final String name;
  final double totalSpend;
  final int count;
  final double avgSpend;
}

class _MonthlyTrendItem {
  const _MonthlyTrendItem({
    required this.label,
    required this.totalSpend,
    required this.count,
  });

  final String label;
  final double totalSpend;
  final int count;
}

class _TimeframeChip extends StatelessWidget {
  const _TimeframeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? AppColors.primaryContainer : const Color(0xFFF3F4F6),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? const Color(0xFFFDE68A) : AppColors.border,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? AppColors.darkGoldText : AppColors.onPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

class _ScopePill extends StatelessWidget {
  const _ScopePill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: selected ? AppColors.onPrimary : const Color(0xFFF3F4F6),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? AppColors.onPrimary : AppColors.border,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: selected ? Colors.white : AppColors.mutedText,
            ),
          ),
        ),
      ),
    );
  }
}

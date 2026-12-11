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
enum _MerchantSort { bySpend, byFrequency }

class ReportsPage extends ConsumerStatefulWidget {
  const ReportsPage({super.key});

  @override
  ConsumerState<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends ConsumerState<ReportsPage> {
  _ReportTimeframe _timeframe = _ReportTimeframe.thisMonth;
  _ReportScope _scope = _ReportScope.all;
  _MerchantSort _merchantSort = _MerchantSort.bySpend;

  @override
  Widget build(BuildContext context) {
    final profileState = ref.watch(userProfileProvider);
    final profile = profileState.valueOrNull;
    final currencySymbol = profile?.currency == 'USD' ? 'USD \$' : 'CAD \$';

    final receiptsState = ref.watch(receiptsStreamProvider);
    final allReceipts = receiptsState.valueOrNull ?? const [];

    final filteredReceipts = _filterReceipts(allReceipts, _timeframe, _scope);
    final previousPeriodReceipts =
        _filterPreviousPeriodReceipts(allReceipts, _timeframe, _scope);

    final currentTotal = filteredReceipts.fold<double>(
      0.0,
      (sum, r) => sum + r.receipt.total,
    );
    final previousTotal = previousPeriodReceipts.fold<double>(
      0.0,
      (sum, r) => sum + r.receipt.total,
    );
    final spendDelta = currentTotal - previousTotal;
    final deltaPercent = previousTotal > 0
        ? (spendDelta / previousTotal) * 100
        : (currentTotal > 0 ? 100.0 : 0.0);

    final monthlyData = _calculateMonthlyTrends(filteredReceipts);
    final topMerchants =
        _calculateTopMerchants(filteredReceipts, _merchantSort);
    final categoryTaxBreakdown =
        _calculateCategoryTaxBreakdown(filteredReceipts);

    final totalTaxPaid = filteredReceipts.fold<double>(
      0.0,
      (sum, r) => sum + r.receipt.tax,
    );
    final totalBusinessSpend = filteredReceipts
        .where((r) => r.receipt.expenseType == 'business')
        .fold<double>(0.0, (sum, r) => sum + r.receipt.total);

    return Scaffold(
      backgroundColor: AppColors.appSurface,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          _buildHeader(context, filteredReceipts, currencySymbol),
          const SizedBox(height: 14),
          _buildFilterBar(context),
          const SizedBox(height: 16),
          _buildMonthOverMonthComparisonCard(
            context,
            currentTotal: currentTotal,
            previousTotal: previousTotal,
            spendDelta: spendDelta,
            deltaPercent: deltaPercent,
            monthlyData: monthlyData,
            currencySymbol: currencySymbol,
          ),
          const SizedBox(height: 18),
          _buildMerchantLeaderboardCard(
            context,
            merchants: topMerchants,
            currentSort: _merchantSort,
            onSortChanged: (sort) => setState(() => _merchantSort = sort),
            currencySymbol: currencySymbol,
          ),
          const SizedBox(height: 18),
          _buildTaxAndCategoryVarianceCard(
            context,
            categories: categoryTaxBreakdown,
            totalTaxPaid: totalTaxPaid,
            totalBusinessSpend: totalBusinessSpend,
            currencySymbol: currencySymbol,
          ),
          const SizedBox(height: 18),
          _buildStatementExportCard(
            context,
            receipts: filteredReceipts,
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Financial Reports',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                          fontSize: 22,
                        ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Audit summaries, tax deductibles & trends',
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
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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
                onTap: () =>
                    setState(() => _timeframe = _ReportTimeframe.thisMonth),
              ),
              const SizedBox(width: 6),
              _TimeframeChip(
                label: 'Last 3 Months',
                selected: _timeframe == _ReportTimeframe.last3Months,
                onTap: () =>
                    setState(() => _timeframe = _ReportTimeframe.last3Months),
              ),
              const SizedBox(width: 6),
              _TimeframeChip(
                label: 'Year to Date',
                selected: _timeframe == _ReportTimeframe.yearToDate,
                onTap: () =>
                    setState(() => _timeframe = _ReportTimeframe.yearToDate),
              ),
              const SizedBox(width: 6),
              _TimeframeChip(
                label: 'All Time',
                selected: _timeframe == _ReportTimeframe.allTime,
                onTap: () =>
                    setState(() => _timeframe = _ReportTimeframe.allTime),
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

  Widget _buildMonthOverMonthComparisonCard(
    BuildContext context, {
    required double currentTotal,
    required double previousTotal,
    required double spendDelta,
    required double deltaPercent,
    required List<_MonthlyTrendItem> monthlyData,
    required String currencySymbol,
  }) {
    final isIncrease = spendDelta > 0;
    final deltaBadgeBg = isIncrease
        ? AppColors.primaryContainer
        : const Color(0xFFDCFCE7);
    final deltaBadgeText = isIncrease
        ? AppColors.darkGoldText
        : const Color(0xFF166534);
    final deltaSign = isIncrease ? '+' : '';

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
                'Month-over-Month Comparison',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: AppColors.onPrimary,
                    ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: deltaBadgeBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '$deltaSign${_formatCurrency(spendDelta, currencySymbol)} ($deltaSign${deltaPercent.toStringAsFixed(1)}%)',
                  style: TextStyle(
                    color: deltaBadgeText,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.softGoldSurface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFFDE68A)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Active Period',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: AppColors.darkGoldText,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _formatCurrency(currentTotal, currencySymbol),
                        style: AppTheme.currencyTextStyle(
                          const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                            color: AppColors.onPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF9FAFB),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Prior Period',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: AppColors.mutedText,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _formatCurrency(previousTotal, currencySymbol),
                        style: AppTheme.currencyTextStyle(
                          const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                            color: AppColors.onPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            'PERIODIC TREND BREAKDOWN',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: AppColors.mutedText,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                ),
          ),
          const SizedBox(height: 10),
          if (monthlyData.isEmpty)
            _buildEmptyReportState(context)
          else
            Column(
              children: [
                for (final month in monthlyData) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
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
                                fontSize: 12,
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
                        const SizedBox(height: 5),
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

  Widget _buildMerchantLeaderboardCard(
    BuildContext context, {
    required List<_MerchantReportItem> merchants,
    required _MerchantSort currentSort,
    required ValueChanged<_MerchantSort> onSortChanged,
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
                'Merchant Leaderboard',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: AppColors.onPrimary,
                    ),
              ),
              SegmentedButton<_MerchantSort>(
                showSelectedIcon: false,
                style: ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  padding: const WidgetStatePropertyAll(
                    EdgeInsets.symmetric(horizontal: 6),
                  ),
                  textStyle: const WidgetStatePropertyAll(
                    TextStyle(fontSize: 10, fontWeight: FontWeight.w700),
                  ),
                  backgroundColor: WidgetStateProperty.resolveWith(
                    (states) => states.contains(WidgetState.selected)
                        ? AppColors.primaryContainer
                        : AppColors.card,
                  ),
                  foregroundColor:
                      const WidgetStatePropertyAll(AppColors.onPrimary),
                  side: const WidgetStatePropertyAll(
                    BorderSide(color: AppColors.border),
                  ),
                ),
                segments: const [
                  ButtonSegment(
                    value: _MerchantSort.bySpend,
                    label: Text('By Spend'),
                  ),
                  ButtonSegment(
                    value: _MerchantSort.byFrequency,
                    label: Text('By Frequency'),
                  ),
                ],
                selected: {currentSort},
                onSelectionChanged: (selection) =>
                    onSortChanged(selection.first),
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
                            color: i == 0
                                ? AppColors.primaryContainer
                                : const Color(0xFFF3F4F6),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: i == 0
                                  ? const Color(0xFFFDE68A)
                                  : AppColors.border,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            '#${i + 1}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: i == 0
                                  ? AppColors.darkGoldText
                                  : AppColors.onPrimary,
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

  Widget _buildTaxAndCategoryVarianceCard(
    BuildContext context, {
    required List<_ReportCategoryTaxItem> categories,
    required double totalTaxPaid,
    required double totalBusinessSpend,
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
                'Category Variance & Tax Deductibles',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: AppColors.onPrimary,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.softGoldSurface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFFDE68A)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Total Tax Paid',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: AppColors.darkGoldText,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _formatCurrency(totalTaxPaid, currencySymbol),
                        style: AppTheme.currencyTextStyle(
                          const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                            color: AppColors.onPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(width: 1, height: 32, color: const Color(0xFFFDE68A)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Business Deductible',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: AppColors.darkGoldText,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _formatCurrency(totalBusinessSpend, currencySymbol),
                        style: AppTheme.currencyTextStyle(
                          const TextStyle(
                            fontWeight: FontWeight.w800,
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
                              ],
                            ),
                            Text(
                              _formatCurrency(cat.totalSpend, currencySymbol),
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
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.primaryContainer,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                'Business: ${_formatCurrency(cat.businessSpend, currencySymbol)}',
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.darkGoldText,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF3F4F6),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                'Personal: ${_formatCurrency(cat.personalSpend, currencySymbol)}',
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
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
                            minHeight: 6,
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

  Widget _buildStatementExportCard(
    BuildContext context, {
    required List<ReceiptWithDetails> receipts,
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
            children: [
              const Icon(
                Icons.assignment_outlined,
                color: AppColors.darkGoldText,
                size: 20,
              ),
              const SizedBox(width: 8),
              Text(
                'Audit Statement & Data Export',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: AppColors.onPrimary,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Export full itemized receipt spreadsheets or copy clean plaintext audit statements formatted for accounting.',
            style: TextStyle(fontSize: 12, color: AppColors.mutedText),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => _exportCsv(receipts, currencySymbol),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.onPrimary,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.table_chart_outlined, size: 18),
                  label: const Text(
                    'Export CSV',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _copyTextSummary(receipts, currencySymbol),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.onPrimary,
                    side: const BorderSide(color: AppColors.border),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.copy_all_rounded, size: 18),
                  label: const Text(
                    'Copy Statement',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyReportState(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Column(
          children: [
            const Icon(
              Icons.analytics_outlined,
              size: 34,
              color: AppColors.mutedText,
            ),
            const SizedBox(height: 6),
            const Text(
              'No data for selected filter',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: AppColors.onPrimary,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 2),
            const Text(
              'Scan receipts or adjust filter settings above.',
              style: TextStyle(fontSize: 11, color: AppColors.mutedText),
            ),
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: () => context.push('/capture'),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.onPrimary,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              ),
              icon: const Icon(Icons.camera_alt_rounded, size: 15),
              label: const Text('Scan Receipt', style: TextStyle(fontSize: 12)),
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

  List<ReceiptWithDetails> _filterPreviousPeriodReceipts(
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
        final prevMonth = now.month == 1 ? 12 : now.month - 1;
        final prevYear = now.month == 1 ? now.year - 1 : now.year;
        if (receipt.receiptDate.year != prevYear ||
            receipt.receiptDate.month != prevMonth) {
          return false;
        }
      } else if (timeframe == _ReportTimeframe.last3Months) {
        final startPrev = now.subtract(const Duration(days: 180));
        final endPrev = now.subtract(const Duration(days: 90));
        if (receipt.receiptDate.isBefore(startPrev) ||
            receipt.receiptDate.isAfter(endPrev)) {
          return false;
        }
      } else if (timeframe == _ReportTimeframe.yearToDate) {
        final prevYear = now.year - 1;
        if (receipt.receiptDate.year != prevYear) {
          return false;
        }
      } else {
        return false;
      }

      return true;
    }).toList();
  }

  List<_ReportCategoryTaxItem> _calculateCategoryTaxBreakdown(
    List<ReceiptWithDetails> receipts,
  ) {
    final totals = <String, double>{};
    final businessTotals = <String, double>{};
    final personalTotals = <String, double>{};
    double grandTotal = 0;

    for (final r in receipts) {
      final isBiz = r.receipt.expenseType == 'business';
      if (r.items.isEmpty) {
        totals['Uncategorized'] =
            (totals['Uncategorized'] ?? 0) + r.receipt.total;
        if (isBiz) {
          businessTotals['Uncategorized'] =
              (businessTotals['Uncategorized'] ?? 0) + r.receipt.total;
        } else {
          personalTotals['Uncategorized'] =
              (personalTotals['Uncategorized'] ?? 0) + r.receipt.total;
        }
        grandTotal += r.receipt.total;
      } else {
        for (final item in r.items) {
          final name = item.categoryName.trim().isEmpty
              ? 'Uncategorized'
              : item.categoryName.trim();
          totals[name] = (totals[name] ?? 0) + item.lineTotal;
          if (isBiz) {
            businessTotals[name] = (businessTotals[name] ?? 0) + item.lineTotal;
          } else {
            personalTotals[name] = (personalTotals[name] ?? 0) + item.lineTotal;
          }
          grandTotal += item.lineTotal;
        }
      }
    }

    if (grandTotal <= 0) return const [];

    final list = totals.entries.map((entry) {
      return _ReportCategoryTaxItem(
        name: entry.key,
        totalSpend: entry.value,
        businessSpend: businessTotals[entry.key] ?? 0.0,
        personalSpend: personalTotals[entry.key] ?? 0.0,
        percentage: entry.value / grandTotal,
        color: _getCategoryColor(entry.key),
      );
    }).toList();

    list.sort((a, b) => b.totalSpend.compareTo(a.totalSpend));
    return list;
  }

  List<_MerchantReportItem> _calculateTopMerchants(
    List<ReceiptWithDetails> receipts,
    _MerchantSort sort,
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

    if (sort == _MerchantSort.bySpend) {
      list.sort((a, b) => b.totalSpend.compareTo(a.totalSpend));
    } else {
      list.sort((a, b) {
        final cmp = b.count.compareTo(a.count);
        return cmp != 0 ? cmp : b.totalSpend.compareTo(a.totalSpend);
      });
    }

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

    final sortedKeys = totals.keys.toList()..sort((a, b) => b.compareTo(a));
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
      _showMessengerSnackBar('No receipts available to export.');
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

    _showMessengerSnackBar(
      'CSV report copied to clipboard! (${receipts.length} receipts exported)',
    );
  }

  Future<void> _copyTextSummary(
    List<ReceiptWithDetails> receipts,
    String currencySymbol,
  ) async {
    if (receipts.isEmpty) {
      _showMessengerSnackBar('No receipts available for statement.');
      return;
    }

    final total = receipts.fold<double>(0.0, (sum, r) => sum + r.receipt.total);
    final totalTax = receipts.fold<double>(0.0, (sum, r) => sum + r.receipt.tax);
    final personal = receipts
        .where((r) => r.receipt.expenseType == 'personal')
        .fold<double>(0.0, (sum, r) => sum + r.receipt.total);
    final business = receipts
        .where((r) => r.receipt.expenseType == 'business')
        .fold<double>(0.0, (sum, r) => sum + r.receipt.total);

    final statement = '''
--- RECEIPTVAULT FINANCIAL AUDIT STATEMENT ---
Generated: ${DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now())}
Timeframe: ${_timeframe.name} | Scope: ${_scope.name}
Total Receipts Scanned: ${receipts.length}
Total Spend: ${_formatCurrency(total, currencySymbol)}
Personal Expenses: ${_formatCurrency(personal, currencySymbol)}
Business Expenses (Tax Deductible): ${_formatCurrency(business, currencySymbol)}
Total Tax Paid: ${_formatCurrency(totalTax, currencySymbol)}
----------------------------------------------
''';

    await Clipboard.setData(ClipboardData(text: statement));
    _showMessengerSnackBar('Text audit statement copied to clipboard!');
  }

  void _showMessengerSnackBar(String text) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(text),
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

class _ReportCategoryTaxItem {
  const _ReportCategoryTaxItem({
    required this.name,
    required this.totalSpend,
    required this.businessSpend,
    required this.personalSpend,
    required this.percentage,
    required this.color,
  });

  final String name;
  final double totalSpend;
  final double businessSpend;
  final double personalSpend;
  final double percentage;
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

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:receipt_vault_v2/app/theme.dart';
import 'package:receipt_vault_v2/data/providers.dart';
import 'package:receipt_vault_v2/data/repositories/receipt_repository.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

enum _ExportDateRange { thisMonth, last30Days, last3Months, yearToDate, allTime }
enum _ExportExpenseFilter { all, personal, business }
enum _ExportFormat { summaryText, detailedCsv }

class ExportPage extends ConsumerStatefulWidget {
  const ExportPage({super.key});

  @override
  ConsumerState<ExportPage> createState() => _ExportPageState();
}

class _ExportPageState extends ConsumerState<ExportPage> {
  _ExportDateRange _dateRange = _ExportDateRange.thisMonth;
  _ExportExpenseFilter _expenseFilter = _ExportExpenseFilter.all;
  _ExportFormat _format = _ExportFormat.summaryText;
  bool _includeTaxBreakdown = true;
  bool _includeItemized = true;

  @override
  Widget build(BuildContext context) {
    final profileState = ref.watch(userProfileProvider);
    final profile = profileState.valueOrNull;
    final currencySymbol = profile?.currency == 'USD' ? 'USD \$' : 'CAD \$';

    final receiptsState = ref.watch(receiptsStreamProvider);
    final allReceipts = receiptsState.valueOrNull ?? const [];
    final filteredReceipts =
        _filterReceipts(allReceipts, _dateRange, _expenseFilter);

    final totalSpend = filteredReceipts.fold<double>(
      0.0,
      (sum, r) => sum + r.receipt.total,
    );
    final receiptCount = filteredReceipts.length;

    final previewContent = _format == _ExportFormat.summaryText
        ? _generateSummaryText(filteredReceipts, currencySymbol)
        : _generateDetailedCsv(filteredReceipts);

    return Scaffold(
      backgroundColor: AppColors.appSurface,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          _buildHeader(context),
          const SizedBox(height: 14),
          _buildFilterOptionsCard(context),
          const SizedBox(height: 16),
          _buildPreviewAndCountCard(
            context,
            totalSpend: totalSpend,
            receiptCount: receiptCount,
            previewContent: previewContent,
            currencySymbol: currencySymbol,
          ),
          const SizedBox(height: 18),
          _buildShareActionsCard(
            context,
            receiptCount: receiptCount,
            previewContent: previewContent,
            filteredReceipts: filteredReceipts,
            currencySymbol: currencySymbol,
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Export & Share',
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
                fontSize: 22,
              ),
        ),
        const SizedBox(height: 2),
        Text(
          'Share expenses via Email, Text Message, WhatsApp, or CSV file',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppColors.mutedText,
              ),
        ),
      ],
    );
  }

  Widget _buildFilterOptionsCard(BuildContext context) {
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
          Text(
            'FILTER & CONTENT OPTIONS',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: AppColors.mutedText,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                ),
          ),
          const SizedBox(height: 12),
          Text(
            'Date Range',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.onPrimary,
                ),
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _OptionChip(
                  label: 'This Month',
                  selected: _dateRange == _ExportDateRange.thisMonth,
                  onTap: () => setState(() => _dateRange = _ExportDateRange.thisMonth),
                ),
                const SizedBox(width: 6),
                _OptionChip(
                  label: 'Last 30 Days',
                  selected: _dateRange == _ExportDateRange.last30Days,
                  onTap: () => setState(() => _dateRange = _ExportDateRange.last30Days),
                ),
                const SizedBox(width: 6),
                _OptionChip(
                  label: 'Last 3 Months',
                  selected: _dateRange == _ExportDateRange.last3Months,
                  onTap: () => setState(() => _dateRange = _ExportDateRange.last3Months),
                ),
                const SizedBox(width: 6),
                _OptionChip(
                  label: 'Year to Date',
                  selected: _dateRange == _ExportDateRange.yearToDate,
                  onTap: () => setState(() => _dateRange = _ExportDateRange.yearToDate),
                ),
                const SizedBox(width: 6),
                _OptionChip(
                  label: 'All Time',
                  selected: _dateRange == _ExportDateRange.allTime,
                  onTap: () => setState(() => _dateRange = _ExportDateRange.allTime),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Expense Type',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: AppColors.onPrimary,
                          ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        _ScopePill(
                          label: 'All',
                          selected: _expenseFilter == _ExportExpenseFilter.all,
                          onTap: () => setState(() => _expenseFilter = _ExportExpenseFilter.all),
                        ),
                        const SizedBox(width: 6),
                        _ScopePill(
                          label: 'Personal',
                          selected: _expenseFilter == _ExportExpenseFilter.personal,
                          onTap: () => setState(() => _expenseFilter = _ExportExpenseFilter.personal),
                        ),
                        const SizedBox(width: 6),
                        _ScopePill(
                          label: 'Business',
                          selected: _expenseFilter == _ExportExpenseFilter.business,
                          onTap: () => setState(() => _expenseFilter = _ExportExpenseFilter.business),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            'Export Format',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.onPrimary,
                ),
          ),
          const SizedBox(height: 6),
          SegmentedButton<_ExportFormat>(
            showSelectedIcon: false,
            style: ButtonStyle(
              visualDensity: VisualDensity.compact,
              padding: const WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: 10),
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
                value: _ExportFormat.summaryText,
                label: Text('Summary Text'),
                icon: Icon(Icons.notes_rounded, size: 16),
              ),
              ButtonSegment(
                value: _ExportFormat.detailedCsv,
                label: Text('Detailed CSV'),
                icon: Icon(Icons.table_chart_outlined, size: 16),
              ),
            ],
            selected: {_format},
            onSelectionChanged: (selection) =>
                setState(() => _format = selection.first),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: () => setState(() => _includeTaxBreakdown = !_includeTaxBreakdown),
                  child: Row(
                    children: [
                      Checkbox(
                        value: _includeTaxBreakdown,
                        onChanged: (val) => setState(() => _includeTaxBreakdown = val ?? true),
                        activeColor: AppColors.primary,
                        checkColor: AppColors.onPrimary,
                      ),
                      const SizedBox(width: 2),
                      const Text(
                        'Tax Breakdown',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: InkWell(
                  onTap: () => setState(() => _includeItemized = !_includeItemized),
                  child: Row(
                    children: [
                      Checkbox(
                        value: _includeItemized,
                        onChanged: (val) => setState(() => _includeItemized = val ?? true),
                        activeColor: AppColors.primary,
                        checkColor: AppColors.onPrimary,
                      ),
                      const SizedBox(width: 2),
                      const Text(
                        'Itemized Details',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPreviewAndCountCard(
    BuildContext context, {
    required double totalSpend,
    required int receiptCount,
    required String previewContent,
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
                'Matching Summary',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: AppColors.onPrimary,
                    ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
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
          const SizedBox(height: 10),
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
                        'Total Export Value',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: AppColors.darkGoldText,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _formatCurrency(totalSpend, currencySymbol),
                        style: AppTheme.currencyTextStyle(
                          const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 18,
                            color: AppColors.onPrimary,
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
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'LIVE PREVIEW',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: AppColors.mutedText,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                    ),
              ),
              IconButton(
                tooltip: 'Copy preview',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: receiptCount == 0
                    ? null
                    : () => _copyToClipboard(previewContent),
                icon: const Icon(Icons.copy_rounded, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (receiptCount == 0)
            _buildEmptyState(context)
          else
            Container(
              height: 170,
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF9FAFB),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  previewContent,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11,
                    height: 1.35,
                    color: AppColors.onPrimary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildShareActionsCard(
    BuildContext context, {
    required int receiptCount,
    required String previewContent,
    required List<ReceiptWithDetails> filteredReceipts,
    required String currencySymbol,
  }) {
    final enabled = receiptCount > 0;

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
          Text(
            'SHARE & SEND ACTIONS',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: AppColors.mutedText,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _ShareButton(
                  label: 'Email',
                  icon: Icons.email_outlined,
                  color: AppColors.primary,
                  textColor: AppColors.onPrimary,
                  enabled: enabled,
                  onTap: () => _shareViaEmail(previewContent),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ShareButton(
                  label: 'Text / SMS',
                  icon: Icons.sms_outlined,
                  color: const Color(0xFF2563EB),
                  textColor: Colors.white,
                  enabled: enabled,
                  onTap: () => _shareViaSms(previewContent),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ShareButton(
                  label: 'WhatsApp',
                  icon: Icons.chat_outlined,
                  color: const Color(0xFF16A34A),
                  textColor: Colors.white,
                  enabled: enabled,
                  onTap: () => _shareViaWhatsApp(previewContent),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed:
                      enabled ? () => _copyToClipboard(previewContent) : null,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.onPrimary,
                    side: const BorderSide(color: AppColors.border),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.content_copy_rounded, size: 18),
                  label: const Text(
                    'Copy Text',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed:
                      enabled ? () => _shareSystem(previewContent) : null,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.onPrimary,
                    side: const BorderSide(color: AppColors.border),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.share_rounded, size: 18),
                  label: const Text(
                    'Share File',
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

  Widget _buildEmptyState(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Column(
          children: [
            const Icon(
              Icons.filter_list_off_rounded,
              size: 38,
              color: AppColors.mutedText,
            ),
            const SizedBox(height: 8),
            const Text(
              'No receipts match selected filters',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: AppColors.onPrimary,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Adjust timeframe or scan a new receipt.',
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
    _ExportDateRange range,
    _ExportExpenseFilter filter,
  ) {
    final now = DateTime.now();
    return receipts.where((r) {
      final receipt = r.receipt;

      if (filter == _ExportExpenseFilter.personal &&
          receipt.expenseType != 'personal') {
        return false;
      }
      if (filter == _ExportExpenseFilter.business &&
          receipt.expenseType != 'business') {
        return false;
      }

      if (range == _ExportDateRange.thisMonth) {
        if (receipt.receiptDate.year != now.year ||
            receipt.receiptDate.month != now.month) {
          return false;
        }
      } else if (range == _ExportDateRange.last30Days) {
        final cutoff = now.subtract(const Duration(days: 30));
        if (receipt.receiptDate.isBefore(cutoff)) {
          return false;
        }
      } else if (range == _ExportDateRange.last3Months) {
        final cutoff = now.subtract(const Duration(days: 90));
        if (receipt.receiptDate.isBefore(cutoff)) {
          return false;
        }
      } else if (range == _ExportDateRange.yearToDate) {
        if (receipt.receiptDate.year != now.year) {
          return false;
        }
      }

      return true;
    }).toList();
  }

  String _generateSummaryText(
    List<ReceiptWithDetails> receipts,
    String currencySymbol,
  ) {
    if (receipts.isEmpty) return 'No receipts match selected filters.';

    final totalSpend =
        receipts.fold<double>(0.0, (sum, r) => sum + r.receipt.total);
    final totalTax =
        receipts.fold<double>(0.0, (sum, r) => sum + r.receipt.tax);
    final personalSpend = receipts
        .where((r) => r.receipt.expenseType == 'personal')
        .fold<double>(0.0, (sum, r) => sum + r.receipt.total);
    final businessSpend = receipts
        .where((r) => r.receipt.expenseType == 'business')
        .fold<double>(0.0, (sum, r) => sum + r.receipt.total);

    final categoryTotals = <String, double>{};
    final merchantTotals = <String, double>{};

    for (final r in receipts) {
      final merchant = r.receipt.merchantName.trim().isEmpty
          ? 'Unknown Merchant'
          : r.receipt.merchantName.trim();
      merchantTotals[merchant] =
          (merchantTotals[merchant] ?? 0) + r.receipt.total;

      if (r.items.isEmpty) {
        categoryTotals['Uncategorized'] =
            (categoryTotals['Uncategorized'] ?? 0) + r.receipt.total;
      } else {
        for (final item in r.items) {
          final cat = item.categoryName.trim().isEmpty
              ? 'Uncategorized'
              : item.categoryName.trim();
          categoryTotals[cat] = (categoryTotals[cat] ?? 0) + item.lineTotal;
        }
      }
    }

    final sortedCategories = categoryTotals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final sortedMerchants = merchantTotals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final buffer = StringBuffer()
      ..writeln('--- RECEIPTVAULT EXPENSE STATEMENT ---')
      ..writeln('Date Range: ${_dateRangeName(_dateRange)}')
      ..writeln('Expense Scope: ${_expenseFilterName(_expenseFilter)}')
      ..writeln('Total Receipts: ${receipts.length}')
      ..writeln('Total Spend: ${_formatCurrency(totalSpend, currencySymbol)}');

    if (_includeTaxBreakdown) {
      buffer
        ..writeln('Total Tax Paid: ${_formatCurrency(totalTax, currencySymbol)}')
        ..writeln(
          'Personal Share: ${_formatCurrency(personalSpend, currencySymbol)}',
        )
        ..writeln(
          'Business Deductible: ${_formatCurrency(businessSpend, currencySymbol)}',
        );
    }

    buffer.writeln('\n--- CATEGORY BREAKDOWN ---');
    for (final entry in sortedCategories) {
      buffer.writeln(
        '• ${entry.key}: ${_formatCurrency(entry.value, currencySymbol)}',
      );
    }

    buffer.writeln('\n--- TOP MERCHANTS ---');
    for (final entry in sortedMerchants.take(5)) {
      buffer.writeln(
        '• ${entry.key}: ${_formatCurrency(entry.value, currencySymbol)}',
      );
    }

    if (_includeItemized) {
      buffer.writeln('\n--- ITEMIZED RECEIPT LIST ---');
      for (final r in receipts) {
        final dateStr = DateFormat('yyyy-MM-dd').format(r.receipt.receiptDate);
        buffer.writeln(
          '• $dateStr | ${r.receipt.merchantName} | ${_formatCurrency(r.receipt.total, currencySymbol)} [${r.receipt.expenseType.toUpperCase()}]',
        );
        if (r.receipt.notes.isNotEmpty) {
          buffer.writeln('  Notes: ${r.receipt.notes}');
        }
      }
    }

    buffer.writeln('\nGenerated via ReceiptVault Offline App');
    return buffer.toString();
  }

  String _generateDetailedCsv(List<ReceiptWithDetails> receipts) {
    if (receipts.isEmpty) return 'No receipts match selected filters.';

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

    return buffer.toString();
  }

  Future<void> _shareViaEmail(String content) async {
    final uri = Uri(
      scheme: 'mailto',
      queryParameters: {
        'subject': 'ReceiptVault Expense Statement',
        'body': content,
      },
    );
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        await _copyToClipboard(content);
        _showMessengerSnackBar('Summary copied to clipboard for Email!');
      }
    } catch (_) {
      await _copyToClipboard(content);
      _showMessengerSnackBar('Summary copied to clipboard for Email!');
    }
  }

  Future<void> _shareViaSms(String content) async {
    final uri = Uri(
      scheme: 'sms',
      queryParameters: {'body': content},
    );
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        await _copyToClipboard(content);
        _showMessengerSnackBar('Summary copied to clipboard for Text / SMS!');
      }
    } catch (_) {
      await _copyToClipboard(content);
      _showMessengerSnackBar('Summary copied to clipboard for Text / SMS!');
    }
  }

  Future<void> _shareViaWhatsApp(String content) async {
    final uri =
        Uri.parse('https://wa.me/?text=${Uri.encodeComponent(content)}');
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        await _copyToClipboard(content);
        _showMessengerSnackBar('Summary copied to clipboard for WhatsApp!');
      }
    } catch (_) {
      await _copyToClipboard(content);
      _showMessengerSnackBar('Summary copied to clipboard for WhatsApp!');
    }
  }

  Future<void> _shareSystem(String content) async {
    try {
      // ignore: deprecated_member_use
      await Share.share(
        content,
        subject: 'ReceiptVault Expense Report',
      );
    } catch (_) {
      await _copyToClipboard(content);
    }
  }

  Future<void> _copyToClipboard(String content) async {
    await Clipboard.setData(ClipboardData(text: content));
    _showMessengerSnackBar('Content copied to clipboard!');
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

  String _dateRangeName(_ExportDateRange range) => switch (range) {
        _ExportDateRange.thisMonth => 'This Month',
        _ExportDateRange.last30Days => 'Last 30 Days',
        _ExportDateRange.last3Months => 'Last 3 Months',
        _ExportDateRange.yearToDate => 'Year to Date',
        _ExportDateRange.allTime => 'All Time',
      };

  String _expenseFilterName(_ExportExpenseFilter filter) => switch (filter) {
        _ExportExpenseFilter.all => 'All Expenses',
        _ExportExpenseFilter.personal => 'Personal Only',
        _ExportExpenseFilter.business => 'Business Only',
      };

  String _formatCurrency(double amount, String symbol) {
    final formatted = NumberFormat.currency(
      symbol: '',
      decimalDigits: 2,
    ).format(amount);
    return '$symbol $formatted';
  }

  String _escapeCsv(String value) {
    if (value.contains(',') || value.contains('"') || value.contains('\n')) {
      final escaped = value.replaceAll('"', '""');
      return '"$escaped"';
    }
    return value;
  }
}

class _OptionChip extends StatelessWidget {
  const _OptionChip({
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

class _ShareButton extends StatelessWidget {
  const _ShareButton({
    required this.label,
    required this.icon,
    required this.color,
    required this.textColor,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final Color textColor;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: enabled ? color : const Color(0xFFF3F4F6),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: enabled ? color : AppColors.border,
            ),
          ),
          child: Column(
            children: [
              Icon(
                icon,
                size: 20,
                color: enabled ? textColor : AppColors.mutedText,
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: enabled ? textColor : AppColors.mutedText,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

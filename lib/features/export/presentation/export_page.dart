import 'dart:async';
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:receipt_vault_v2/app/theme.dart';
import 'package:receipt_vault_v2/data/database/app_database.dart';
import 'package:receipt_vault_v2/data/providers.dart';
import 'package:receipt_vault_v2/data/repositories/receipt_repository.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';

enum _ExportDateRange { thisMonth, last30Days, last3Months, yearToDate, allTime, custom }
enum _ExportExpenseFilter { all, personal, business }
enum _ExportFormat { zip, csv, json }

class ExportPage extends ConsumerStatefulWidget {
  const ExportPage({super.key});

  @override
  ConsumerState<ExportPage> createState() => _ExportPageState();
}

class _ExportPageState extends ConsumerState<ExportPage> {
  _ExportDateRange _dateRange = _ExportDateRange.allTime;
  _ExportExpenseFilter _expenseFilter = _ExportExpenseFilter.all;
  _ExportFormat _format = _ExportFormat.zip;
  bool _includeImagesInZip = true;
  DateTime? _fromDate;
  DateTime? _toDate;
  bool _isImporting = false;

  void _applyDatePreset(_ExportDateRange preset) {
    final now = DateTime.now();
    setState(() {
      _dateRange = preset;
      switch (preset) {
        case _ExportDateRange.thisMonth:
          _fromDate = DateTime(now.year, now.month, 1);
          _toDate = DateTime(now.year, now.month + 1, 0);
        case _ExportDateRange.last30Days:
          _fromDate = now.subtract(const Duration(days: 30));
          _toDate = now;
        case _ExportDateRange.last3Months:
          _fromDate = now.subtract(const Duration(days: 90));
          _toDate = now;
        case _ExportDateRange.yearToDate:
          _fromDate = DateTime(now.year, 1, 1);
          _toDate = now;
        case _ExportDateRange.allTime:
        case _ExportDateRange.custom:
          _fromDate = null;
          _toDate = null;
      }
    });
  }

  Future<void> _pickFromDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _fromDate ?? now,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      setState(() {
        _dateRange = _ExportDateRange.custom;
        _fromDate = picked;
        if (_toDate != null && picked.isAfter(_toDate!)) {
          _toDate = picked;
        }
      });
    }
  }

  Future<void> _pickToDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _toDate ?? now,
      firstDate: _fromDate ?? DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      setState(() {
        _dateRange = _ExportDateRange.custom;
        _toDate = picked;
      });
    }
  }

  void _resetDates() {
    setState(() {
      _dateRange = _ExportDateRange.allTime;
      _fromDate = null;
      _toDate = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final profileState = ref.watch(userProfileProvider);
    final profile = profileState.valueOrNull;
    final trashDays =
        ref.watch(trashRetentionDaysProvider).valueOrNull ?? 30;

    final receiptsState = ref.watch(receiptsStreamProvider);
    final allReceipts = receiptsState.valueOrNull ?? const [];
    final filteredReceipts = _filterReceipts(allReceipts);

    final dateStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final defaultFileName = switch (_format) {
      _ExportFormat.zip => 'receiptvault_export_$dateStr.zip',
      _ExportFormat.csv => 'receiptvault_export_$dateStr.csv',
      _ExportFormat.json => 'receiptvault_export_$dateStr.json',
    };
    final mimeType = switch (_format) {
      _ExportFormat.zip => 'application/zip',
      _ExportFormat.csv => 'text/csv',
      _ExportFormat.json => 'application/json',
    };

    return Scaffold(
      backgroundColor: AppColors.appSurface,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        children: [
          _buildHeader(context),
          const SizedBox(height: 10),
          _buildExportCard(
            context,
            filteredReceipts: filteredReceipts,
            profile: profile,
            trashDays: trashDays,
            defaultFileName: defaultFileName,
            mimeType: mimeType,
            hasData: filteredReceipts.isNotEmpty,
          ),
          const SizedBox(height: 12),
          _buildImportCard(context),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Export & Import',
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
                fontSize: 20,
              ),
        ),
        const SizedBox(height: 1),
        Text(
          'Download receipts as ZIP archive with images, CSV spreadsheet, or JSON backup',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppColors.mutedText,
                fontSize: 11,
              ),
        ),
      ],
    );
  }

  Widget _buildExportCard(
    BuildContext context, {
    required List<ReceiptWithDetails> filteredReceipts,
    required UserProfile? profile,
    required int trashDays,
    required String defaultFileName,
    required String mimeType,
    required bool hasData,
  }) {
    final fromText = _fromDate == null
        ? 'From Date'
        : DateFormat('yyyy-MM-dd').format(_fromDate!);
    final toText = _toDate == null
        ? 'To Date'
        : DateFormat('yyyy-MM-dd').format(_toDate!);

    return Container(
      padding: const EdgeInsets.all(14),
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
                Icons.file_download_outlined,
                color: AppColors.darkGoldText,
                size: 18,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'EXPORT RECEIPTS',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppColors.darkGoldText,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                      ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Date Range Presets
          Text(
            'Date Range Presets',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  fontSize: 11,
                  color: AppColors.onPrimary,
                ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: _OptionChip(
                  label: 'This Month',
                  selected: _dateRange == _ExportDateRange.thisMonth,
                  onTap: () => _applyDatePreset(_ExportDateRange.thisMonth),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: _OptionChip(
                  label: 'Last 30 Days',
                  selected: _dateRange == _ExportDateRange.last30Days,
                  onTap: () => _applyDatePreset(_ExportDateRange.last30Days),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: _OptionChip(
                  label: 'Last 3 Months',
                  selected: _dateRange == _ExportDateRange.last3Months,
                  onTap: () => _applyDatePreset(_ExportDateRange.last3Months),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: _OptionChip(
                  label: 'Year to Date',
                  selected: _dateRange == _ExportDateRange.yearToDate,
                  onTap: () => _applyDatePreset(_ExportDateRange.yearToDate),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: _OptionChip(
                  label: 'All Time',
                  selected: _dateRange == _ExportDateRange.allTime,
                  onTap: () => _applyDatePreset(_ExportDateRange.allTime),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          // Custom From & To Date Pickers
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _pickFromDate,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _fromDate != null
                        ? AppColors.darkGoldText
                        : AppColors.onPrimary,
                    backgroundColor: _fromDate != null
                        ? AppColors.primaryContainer
                        : const Color(0xFFF9FAFB),
                    side: BorderSide(
                      color: _fromDate != null
                          ? const Color(0xFFFDE68A)
                          : AppColors.border,
                    ),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.calendar_today_rounded, size: 14),
                  label: Text(
                    fromText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _pickToDate,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _toDate != null
                        ? AppColors.darkGoldText
                        : AppColors.onPrimary,
                    backgroundColor: _toDate != null
                        ? AppColors.primaryContainer
                        : const Color(0xFFF9FAFB),
                    side: BorderSide(
                      color: _toDate != null
                          ? const Color(0xFFFDE68A)
                          : AppColors.border,
                    ),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.event_rounded, size: 14),
                  label: Text(
                    toText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              if (_fromDate != null || _toDate != null) ...[
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Clear custom dates',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  icon: const Icon(Icons.clear_rounded,
                      size: 18, color: AppColors.mutedText),
                  onPressed: _resetDates,
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          // Scope & Format Row
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Expense Scope',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontSize: 11,
                      color: AppColors.onPrimary,
                    ),
              ),
              const SizedBox(height: 4),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _ScopePill(
                      label: 'All',
                      selected: _expenseFilter == _ExportExpenseFilter.all,
                      onTap: () => setState(
                          () => _expenseFilter = _ExportExpenseFilter.all),
                    ),
                    const SizedBox(width: 4),
                    _ScopePill(
                      label: 'Personal',
                      selected:
                          _expenseFilter == _ExportExpenseFilter.personal,
                      onTap: () => setState(
                          () => _expenseFilter = _ExportExpenseFilter.personal),
                    ),
                    const SizedBox(width: 4),
                    _ScopePill(
                      label: 'Business',
                      selected:
                          _expenseFilter == _ExportExpenseFilter.business,
                      onTap: () => setState(
                          () => _expenseFilter = _ExportExpenseFilter.business),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Export Format',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  fontSize: 11,
                  color: AppColors.onPrimary,
                ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: _FormatOptionTile(
                  label: 'ZIP Archive (.zip)',
                  icon: Icons.folder_zip_outlined,
                  selected: _format == _ExportFormat.zip,
                  onTap: () => setState(() => _format = _ExportFormat.zip),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: _FormatOptionTile(
                  label: 'CSV (.csv)',
                  icon: Icons.table_chart_outlined,
                  selected: _format == _ExportFormat.csv,
                  onTap: () => setState(() => _format = _ExportFormat.csv),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: _FormatOptionTile(
                  label: 'JSON (.json)',
                  icon: Icons.code_rounded,
                  selected: _format == _ExportFormat.json,
                  onTap: () => setState(() => _format = _ExportFormat.json),
                ),
              ),
            ],
          ),
          if (_format == _ExportFormat.zip) ...[
            const SizedBox(height: 10),
            InkWell(
              onTap: () =>
                  setState(() => _includeImagesInZip = !_includeImagesInZip),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Checkbox(
                      value: _includeImagesInZip,
                      onChanged: (val) =>
                          setState(() => _includeImagesInZip = val ?? true),
                      activeColor: AppColors.primary,
                      checkColor: AppColors.onPrimary,
                    ),
                    const SizedBox(width: 4),
                    const Expanded(
                      child: Text(
                        'Include Full-Resolution Receipt Images in ZIP',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.onPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          // Save Button
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: !hasData
                      ? null
                      : () => _triggerExport(
                            filteredReceipts: filteredReceipts,
                            profile: profile,
                            trashDays: trashDays,
                            defaultFileName: defaultFileName,
                            mimeType: mimeType,
                          ),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.onPrimary,
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.save_alt_rounded, size: 18),
                  label: const Text(
                    'Choose Save Location & Export',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildImportCard(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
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
                Icons.unarchive_outlined,
                color: AppColors.darkGoldText,
                size: 18,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'IMPORT BACKUP (ZIP / JSON)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppColors.darkGoldText,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                      ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'Restore or merge receipts and image scans from a ReceiptVault ZIP archive or JSON file. Every record maintains its exact receipt image without mixing up data.',
            style: TextStyle(fontSize: 11, color: AppColors.mutedText),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _isImporting ? null : _pickAndImportFile,
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.onPrimary,
              side: const BorderSide(color: AppColors.border),
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: _isImporting
                ? const SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.file_open_outlined, size: 16),
            label: Text(
              _isImporting ? 'Importing Archive...' : 'Select ZIP / JSON File to Import',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  List<ReceiptWithDetails> _filterReceipts(List<ReceiptWithDetails> receipts) {
    return receipts.where((r) {
      final receipt = r.receipt;

      if (_expenseFilter == _ExportExpenseFilter.personal &&
          receipt.expenseType != 'personal') {
        return false;
      }
      if (_expenseFilter == _ExportExpenseFilter.business &&
          receipt.expenseType != 'business') {
        return false;
      }

      if (_fromDate != null) {
        final startOfDay =
            DateTime(_fromDate!.year, _fromDate!.month, _fromDate!.day);
        if (receipt.receiptDate.isBefore(startOfDay)) {
          return false;
        }
      }

      if (_toDate != null) {
        final endOfDay = DateTime(
          _toDate!.year,
          _toDate!.month,
          _toDate!.day,
          23,
          59,
          59,
          999,
        );
        if (receipt.receiptDate.isAfter(endOfDay)) {
          return false;
        }
      }

      return true;
    }).toList();
  }

  Future<void> _triggerExport({
    required List<ReceiptWithDetails> filteredReceipts,
    required UserProfile? profile,
    required int trashDays,
    required String defaultFileName,
    required String mimeType,
  }) async {
    Uint8List exportBytes;

    if (_format == _ExportFormat.zip) {
      exportBytes = _generateZipBytes(
        receipts: filteredReceipts,
        profile: profile,
        trashDays: trashDays,
      );
    } else if (_format == _ExportFormat.csv) {
      final csvText = _generateDetailedCsv(filteredReceipts);
      exportBytes = Uint8List.fromList(utf8.encode(csvText));
    } else {
      final jsonText = _generateJsonText(filteredReceipts, profile, trashDays);
      exportBytes = Uint8List.fromList(utf8.encode(jsonText));
    }

    await _saveExportBytes(
      defaultFileName: defaultFileName,
      bytes: exportBytes,
      mimeType: mimeType,
    );
  }

  Uint8List _generateZipBytes({
    required List<ReceiptWithDetails> receipts,
    required UserProfile? profile,
    required int trashDays,
  }) {
    final archive = Archive();

    final jsonMap = {
      'version': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'includeImages': _includeImagesInZip,
      'profile': profile == null
          ? null
          : {
              'id': profile.id,
              'fullName': profile.fullName,
              'email': profile.email,
              'businessName': profile.businessName,
              'province': profile.province,
              'currency': profile.currency,
              'monthlyBudget': profile.monthlyBudget,
            },
      'settings': {
        'trashRetentionDays': trashDays,
      },
      'receipts': receipts.map((r) {
        final attachmentList = <Map<String, dynamic>>[];
        if (_includeImagesInZip) {
          for (final att in r.attachments) {
            final zipPath = 'images/receipt_${r.receipt.id}_att_${att.id}.jpg';
            archive.addFile(
              ArchiveFile(zipPath, att.fileBytes.length, att.fileBytes),
            );
            attachmentList.add({
              'id': att.id,
              'fileName': att.fileName,
              'mimeType': att.mimeType,
              'segmentIndex': att.segmentIndex,
              'isStitched': att.isStitched,
              'zipImagePath': zipPath,
              'createdAt': att.createdAt.toIso8601String(),
            });
          }
        }

        return {
          'id': r.receipt.id,
          'merchantName': r.receipt.merchantName,
          'receiptNumber': r.receipt.receiptNumber,
          'receiptDate': r.receipt.receiptDate.toIso8601String(),
          'subtotal': r.receipt.subtotal,
          'tax': r.receipt.tax,
          'total': r.receipt.total,
          'currency': r.receipt.currency,
          'sourceType': r.receipt.sourceType,
          'expenseType': r.receipt.expenseType,
          'isSharedWithFamily': r.receipt.isSharedWithFamily,
          'isLongStitch': r.receipt.isLongStitch,
          'uploadedByUserId': r.receipt.uploadedByUserId,
          'uploadedByName': r.receipt.uploadedByName,
          'familyGroupId': r.receipt.familyGroupId,
          'rawOcrText': r.receipt.rawOcrText,
          'notes': r.receipt.notes,
          'createdAt': r.receipt.createdAt.toIso8601String(),
          'updatedAt': r.receipt.updatedAt.toIso8601String(),
          'items': r.items
              .map((item) => {
                    'id': item.id,
                    'itemName': item.itemName,
                    'itemCode': item.itemCode,
                    'quantity': item.quantity,
                    'unitPrice': item.unitPrice,
                    'lineTotal': item.lineTotal,
                    'categoryName': item.categoryName,
                    'sortOrder': item.sortOrder,
                  })
              .toList(),
          'attachments': attachmentList,
        };
      }).toList(),
    };

    final jsonString = const JsonEncoder.withIndent('  ').convert(jsonMap);
    final jsonBytes = utf8.encode(jsonString);
    archive.addFile(ArchiveFile('manifest.json', jsonBytes.length, jsonBytes));

    final encoder = ZipEncoder();
    final zipData = encoder.encode(archive);
    return Uint8List.fromList(zipData);
  }

  String _generateJsonText(
    List<ReceiptWithDetails> receipts,
    UserProfile? profile,
    int trashDays,
  ) {
    final map = {
      'version': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'profile': profile == null
          ? null
          : {
              'id': profile.id,
              'fullName': profile.fullName,
              'email': profile.email,
              'businessName': profile.businessName,
              'province': profile.province,
              'currency': profile.currency,
              'monthlyBudget': profile.monthlyBudget,
            },
      'settings': {
        'trashRetentionDays': trashDays,
      },
      'receipts': receipts
          .map((r) => {
                'id': r.receipt.id,
                'merchantName': r.receipt.merchantName,
                'receiptNumber': r.receipt.receiptNumber,
                'receiptDate': r.receipt.receiptDate.toIso8601String(),
                'subtotal': r.receipt.subtotal,
                'tax': r.receipt.tax,
                'total': r.receipt.total,
                'currency': r.receipt.currency,
                'sourceType': r.receipt.sourceType,
                'expenseType': r.receipt.expenseType,
                'isSharedWithFamily': r.receipt.isSharedWithFamily,
                'isLongStitch': r.receipt.isLongStitch,
                'uploadedByUserId': r.receipt.uploadedByUserId,
                'uploadedByName': r.receipt.uploadedByName,
                'familyGroupId': r.receipt.familyGroupId,
                'rawOcrText': r.receipt.rawOcrText,
                'notes': r.receipt.notes,
                'createdAt': r.receipt.createdAt.toIso8601String(),
                'updatedAt': r.receipt.updatedAt.toIso8601String(),
                'items': r.items
                    .map((item) => {
                          'id': item.id,
                          'itemName': item.itemName,
                          'itemCode': item.itemCode,
                          'quantity': item.quantity,
                          'unitPrice': item.unitPrice,
                          'lineTotal': item.lineTotal,
                          'categoryName': item.categoryName,
                          'sortOrder': item.sortOrder,
                        })
                    .toList(),
              })
          .toList(),
    };

    return const JsonEncoder.withIndent('  ').convert(map);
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

  Future<void> _saveExportBytes({
    required String defaultFileName,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    if (bytes.isEmpty) {
      _showMessengerSnackBar('No data available to export.');
      return;
    }

    try {
      final savePath = await FilePicker.saveFile(
        dialogTitle: 'Choose where to save export file',
        fileName: defaultFileName,
        bytes: bytes,
      );

      if (savePath == null) {
        _showMessengerSnackBar('Export cancelled.');
        return;
      }

      _showMessengerSnackBar('Export saved successfully!');
    } catch (_) {
      try {
        // ignore: deprecated_member_use
        await Share.shareXFiles(
          [XFile.fromData(bytes, name: defaultFileName, mimeType: mimeType)],
          subject: 'ReceiptVault Export - $defaultFileName',
        );
      } catch (_) {
        _showMessengerSnackBar('Could not save export file.');
      }
    }
  }

  Future<void> _pickAndImportFile() async {
    setState(() => _isImporting = true);
    try {
      final selectedFiles = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['zip', 'json'],
      );

      if (selectedFiles.isEmpty) {
        setState(() => _isImporting = false);
        return;
      }

      final file = selectedFiles.first;
      final bytes = await file.readAsBytes();

      if (bytes.isEmpty) {
        throw StateError('The selected backup file is empty.');
      }

      final ext = file.extension?.toLowerCase() ?? '';
      if (ext == 'zip' ||
          (bytes.length >= 4 && bytes[0] == 0x50 && bytes[1] == 0x4B)) {
        await _importZipData(bytes);
      } else {
        await _importJsonData(bytes);
      }
    } catch (error) {
      if (mounted) {
        _showMessengerSnackBar('Could not import file: $error');
      }
    } finally {
      if (mounted) setState(() => _isImporting = false);
    }
  }

  Future<void> _importZipData(Uint8List zipBytes) async {
    try {
      final archive = ZipDecoder().decodeBytes(zipBytes);
      final manifestFile = archive.findFile('manifest.json') ??
          archive.findFile('receipts_data.json');

      if (manifestFile == null) {
        throw const FormatException(
            'Invalid ZIP backup archive: manifest.json missing.');
      }

      final manifestBytes = manifestFile.content as List<int>;
      final jsonString = utf8.decode(manifestBytes);
      final map = jsonDecode(jsonString) as Map<String, dynamic>;
      final rawReceipts = map['receipts'] as List<dynamic>? ?? [];

      final imagesInZip = <String, Uint8List>{};
      for (final file in archive.files) {
        if (file.isFile &&
            file.name != 'manifest.json' &&
            file.name != 'receipts_data.json') {
          final content = file.content as List<int>;
          imagesInZip[file.name] = Uint8List.fromList(content);
        }
      }

      var importedReceipts = 0;
      var importedItems = 0;
      var importedImages = 0;

      for (final raw in rawReceipts) {
        final rMap = raw as Map<String, dynamic>;
        final receiptId = rMap['id'] as String? ?? const Uuid().v4();

        final receipt = Receipt(
          id: receiptId,
          merchantName: rMap['merchantName'] as String? ?? 'Imported Store',
          receiptNumber: rMap['receiptNumber'] as String?,
          receiptDate:
              DateTime.tryParse(rMap['receiptDate'] as String? ?? '') ??
                  DateTime.now(),
          subtotal: (rMap['subtotal'] as num? ?? 0.0).toDouble(),
          tax: (rMap['tax'] as num? ?? 0.0).toDouble(),
          total: (rMap['total'] as num? ?? 0.0).toDouble(),
          currency: rMap['currency'] as String? ?? 'CAD',
          sourceType: rMap['sourceType'] as String? ?? 'import',
          expenseType: rMap['expenseType'] as String? ?? 'personal',
          isSharedWithFamily: rMap['isSharedWithFamily'] as bool? ?? true,
          isLongStitch: rMap['isLongStitch'] as bool? ?? false,
          uploadedByUserId: rMap['uploadedByUserId'] as String? ?? 'local-user',
          uploadedByName: rMap['uploadedByName'] as String? ?? 'You',
          familyGroupId: rMap['familyGroupId'] as String?,
          rawOcrText: rMap['rawOcrText'] as String? ?? '',
          notes: rMap['notes'] as String? ?? '',
          createdAt: DateTime.tryParse(rMap['createdAt'] as String? ?? '') ??
              DateTime.now(),
          updatedAt: DateTime.tryParse(rMap['updatedAt'] as String? ?? '') ??
              DateTime.now(),
          isDeleted: false,
          deletedAt: null,
          syncStatus: 'pending',
        );

        final rawItems = rMap['items'] as List<dynamic>? ?? [];
        final items = <ReceiptItem>[];
        for (var idx = 0; idx < rawItems.length; idx++) {
          final iMap = rawItems[idx] as Map<String, dynamic>;
          items.add(
            ReceiptItem(
              id: iMap['id'] as String? ?? const Uuid().v4(),
              receiptId: receiptId,
              itemName: iMap['itemName'] as String? ?? 'Item',
              itemCode: iMap['itemCode'] as String?,
              quantity: (iMap['quantity'] as num? ?? 1.0).toDouble(),
              unitPrice: (iMap['unitPrice'] as num? ?? 0.0).toDouble(),
              lineTotal: (iMap['lineTotal'] as num? ?? 0.0).toDouble(),
              categoryName: iMap['categoryName'] as String? ?? 'Uncategorized',
              sortOrder: iMap['sortOrder'] as int? ?? idx,
            ),
          );
        }

        final rawAttachments = rMap['attachments'] as List<dynamic>? ?? [];
        final attachments = <ReceiptAttachment>[];
        for (final aRaw in rawAttachments) {
          final aMap = aRaw as Map<String, dynamic>;
          final zipPath = aMap['zipImagePath'] as String?;
          Uint8List? fileBytes;
          if (zipPath != null && imagesInZip.containsKey(zipPath)) {
            fileBytes = imagesInZip[zipPath];
          }
          if (fileBytes != null && fileBytes.isNotEmpty) {
            attachments.add(
              ReceiptAttachment(
                id: aMap['id'] as String? ?? const Uuid().v4(),
                receiptId: receiptId,
                fileName: aMap['fileName'] as String? ?? 'attachment.jpg',
                mimeType: aMap['mimeType'] as String? ?? 'image/jpeg',
                segmentIndex: aMap['segmentIndex'] as int? ?? 0,
                isStitched: aMap['isStitched'] as bool? ?? false,
                fileBytes: fileBytes,
                createdAt:
                    DateTime.tryParse(aMap['createdAt'] as String? ?? '') ??
                        DateTime.now(),
              ),
            );
            importedImages++;
          }
        }

        await ref.read(receiptRepositoryProvider).saveCompleteReceipt(
              receipt: receipt,
              items: items,
              attachments: attachments,
            );
        importedReceipts++;
        importedItems += items.length;
      }

      if (mounted) {
        _showMessengerSnackBar(
          'ZIP import complete! Restored $importedReceipts receipts ($importedItems items, $importedImages images).',
        );
      }
    } catch (error) {
      if (mounted) {
        _showMessengerSnackBar('Could not import ZIP archive: $error');
      }
    }
  }

  Future<void> _importJsonData(Uint8List jsonBytes) async {
    try {
      final jsonString = utf8.decode(jsonBytes);
      final map = jsonDecode(jsonString) as Map<String, dynamic>;
      final rawReceipts = map['receipts'] as List<dynamic>? ?? [];

      var importedCount = 0;
      var itemCount = 0;

      for (final raw in rawReceipts) {
        final rMap = raw as Map<String, dynamic>;
        final receiptId = rMap['id'] as String? ?? const Uuid().v4();
        final receipt = Receipt(
          id: receiptId,
          merchantName: rMap['merchantName'] as String? ?? 'Imported Store',
          receiptNumber: rMap['receiptNumber'] as String?,
          receiptDate:
              DateTime.tryParse(rMap['receiptDate'] as String? ?? '') ??
                  DateTime.now(),
          subtotal: (rMap['subtotal'] as num? ?? 0.0).toDouble(),
          tax: (rMap['tax'] as num? ?? 0.0).toDouble(),
          total: (rMap['total'] as num? ?? 0.0).toDouble(),
          currency: rMap['currency'] as String? ?? 'CAD',
          sourceType: rMap['sourceType'] as String? ?? 'import',
          expenseType: rMap['expenseType'] as String? ?? 'personal',
          isSharedWithFamily: rMap['isSharedWithFamily'] as bool? ?? true,
          isLongStitch: rMap['isLongStitch'] as bool? ?? false,
          uploadedByUserId: rMap['uploadedByUserId'] as String? ?? 'local-user',
          uploadedByName: rMap['uploadedByName'] as String? ?? 'You',
          familyGroupId: rMap['familyGroupId'] as String?,
          rawOcrText: rMap['rawOcrText'] as String? ?? '',
          notes: rMap['notes'] as String? ?? '',
          createdAt: DateTime.tryParse(rMap['createdAt'] as String? ?? '') ??
              DateTime.now(),
          updatedAt: DateTime.tryParse(rMap['updatedAt'] as String? ?? '') ??
              DateTime.now(),
          isDeleted: false,
          deletedAt: null,
          syncStatus: 'pending',
        );

        final rawItems = rMap['items'] as List<dynamic>? ?? [];
        final items = <ReceiptItem>[];
        for (var idx = 0; idx < rawItems.length; idx++) {
          final iMap = rawItems[idx] as Map<String, dynamic>;
          items.add(
            ReceiptItem(
              id: iMap['id'] as String? ?? const Uuid().v4(),
              receiptId: receiptId,
              itemName: iMap['itemName'] as String? ?? 'Item',
              itemCode: iMap['itemCode'] as String?,
              quantity: (iMap['quantity'] as num? ?? 1.0).toDouble(),
              unitPrice: (iMap['unitPrice'] as num? ?? 0.0).toDouble(),
              lineTotal: (iMap['lineTotal'] as num? ?? 0.0).toDouble(),
              categoryName: iMap['categoryName'] as String? ?? 'Uncategorized',
              sortOrder: iMap['sortOrder'] as int? ?? idx,
            ),
          );
        }

        await ref.read(receiptRepositoryProvider).saveCompleteReceipt(
              receipt: receipt,
              items: items,
              attachments: const [],
            );
        importedCount++;
        itemCount += items.length;
      }

      if (mounted) {
        _showMessengerSnackBar(
            'Import complete! Restored $importedCount receipts ($itemCount items).');
      }
    } catch (error) {
      if (mounted) {
        _showMessengerSnackBar('Could not import backup file: $error');
      }
    }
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

class _FormatOptionTile extends StatelessWidget {
  const _FormatOptionTile({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bgColor =
        selected ? AppColors.primaryContainer : const Color(0xFFF9FAFB);
    final borderColor = selected ? const Color(0xFFFDE68A) : AppColors.border;
    final textColor = selected ? AppColors.darkGoldText : AppColors.onPrimary;

    return Material(
      color: bgColor,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: borderColor, width: selected ? 1.5 : 1),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 15, color: textColor),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    color: textColor,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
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
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? AppColors.primaryContainer : const Color(0xFFF3F4F6),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? const Color(0xFFFDE68A) : AppColors.border,
            ),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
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
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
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

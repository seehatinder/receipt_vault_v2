import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/gestures.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:receipt_vault_v2/app/theme.dart';
import 'package:receipt_vault_v2/data/database/app_database.dart';
import 'package:receipt_vault_v2/data/providers.dart';
import 'package:receipt_vault_v2/data/repositories/receipt_repository.dart';
import 'package:receipt_vault_v2/features/receipts/presentation/widgets/receipt_fullscreen_viewer.dart';
import 'package:syncfusion_flutter_pdfviewer/pdfviewer.dart';
import 'package:uuid/uuid.dart';

class ReceiptDetailPage extends ConsumerWidget {
  const ReceiptDetailPage({required this.receiptId, super.key});

  final String receiptId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(receiptDetailProvider(receiptId));
    return Scaffold(
      appBar: AppBar(
        title: const Text('Receipt details'),
        actions: [
          state.valueOrNull == null
              ? const SizedBox.shrink()
              : IconButton(
                  tooltip: 'Delete receipt',
                  onPressed: () => _confirmDelete(context, ref),
                  icon: const Icon(Icons.delete_outline_rounded),
                ),
        ],
      ),
      body: state.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stackTrace) =>
            Center(child: Text('Could not load receipt: $error')),
        data: (details) {
          if (details == null) {
            return const Center(child: Text('This receipt no longer exists.'));
          }
          return _ReceiptDetailsView(details: details);
        },
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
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
      if (!context.mounted) return;
      context.go('/receipts');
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
                  if (context.mounted) {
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
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not move receipt to Deleted: $error')),
        );
      }
    }
  }
}

class _ReceiptDetailsView extends ConsumerWidget {
  const _ReceiptDetailsView({required this.details});

  final ReceiptWithDetails details;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final receipt = details.receipt;
    final currency = NumberFormat.currency(name: receipt.currency);
    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          const Material(
            color: AppColors.card,
            child: TabBar(
              tabs: [
                Tab(text: 'Items'),
                Tab(text: 'Receipt'),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [
                ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              receipt.merchantName,
                              style: Theme.of(context).textTheme.headlineSmall
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              DateFormat.yMMMMd().format(receipt.receiptDate),
                            ),
                            if (receipt.receiptNumber?.isNotEmpty ?? false)
                              Text('Receipt # ${receipt.receiptNumber}'),
                            const Divider(height: 28),
                            _AmountRow(
                              label: 'Subtotal',
                              amount: currency.format(receipt.subtotal),
                            ),
                            _AmountRow(
                              label: 'Tax',
                              amount: currency.format(receipt.tax),
                            ),
                            const SizedBox(height: 4),
                            _AmountRow(
                              label: 'Total',
                              amount: currency.format(receipt.total),
                              isTotal: true,
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              children: [
                                Chip(
                                  label: Text(
                                    receipt.expenseType == 'business'
                                        ? 'Business'
                                        : 'Personal',
                                  ),
                                  backgroundColor:
                                      receipt.expenseType == 'business'
                                      ? AppColors.businessBadgeBackground
                                      : AppColors.primaryContainer,
                                  labelStyle: TextStyle(
                                    color: receipt.expenseType == 'business'
                                        ? AppColors.businessBadgeText
                                        : AppColors.darkGoldText,
                                  ),
                                ),
                                Chip(
                                  label: Text(
                                    receipt.isSharedWithFamily
                                        ? 'Shared'
                                        : 'Private',
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Extracted Items',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () => _editItem(context, ref),
                          icon: const Icon(Icons.add_rounded),
                          label: const Text('Add Item'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (details.items.isEmpty)
                      const Card(
                        child: Padding(
                          padding: EdgeInsets.all(16),
                          child: Text(
                            'No line items were detected for this receipt.',
                          ),
                        ),
                      ),
                    for (final item in details.items)
                      Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          onTap: () => _editItem(context, ref, item),
                          title: Text(
                            item.itemName,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (item.itemCode?.isNotEmpty ?? false)
                                Padding(
                                  padding: const EdgeInsets.only(
                                    top: 4,
                                    bottom: 3,
                                  ),
                                  child: Chip(
                                    visualDensity: VisualDensity.compact,
                                    label: Text('#${item.itemCode}'),
                                    backgroundColor: AppColors.primaryContainer,
                                    side: BorderSide.none,
                                  ),
                                ),
                              Text(
                                '${item.quantity} × ${currency.format(item.unitPrice)} · ${item.categoryName}',
                              ),
                            ],
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                currency.format(item.lineTotal),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              PopupMenuButton<String>(
                                tooltip: 'Item actions',
                                onSelected: (action) {
                                  if (action == 'edit') {
                                    _editItem(context, ref, item);
                                  }
                                  if (action == 'delete') {
                                    _deleteItem(context, ref, item);
                                  }
                                },
                                itemBuilder: (context) => const [
                                  PopupMenuItem(
                                    value: 'edit',
                                    child: Text('Edit item'),
                                  ),
                                  PopupMenuItem(
                                    value: 'delete',
                                    child: Text('Delete item'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (receipt.notes.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        'Notes',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(receipt.notes),
                    ],
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: ReceiptAttachmentSection(
                    attachments: details.attachments,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _editItem(
    BuildContext context,
    WidgetRef ref, [
    ReceiptItem? item,
  ]) async {
    late final List<Category> categoryRows;
    try {
      categoryRows = await ref.read(receiptCategoriesProvider.future);
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not load item categories: $error')),
      );
      return;
    }
    if (!context.mounted) return;
    final categories = categoryRows.map((row) => row.name).toList();
    final draft = await showDialog<_ItemDraft>(
      context: context,
      builder: (context) => _ReceiptItemDialog(
        name: item?.itemName ?? '',
        itemCode: item?.itemCode ?? '',
        quantity: item?.quantity.toString() ?? '1',
        unitPrice: item?.unitPrice.toStringAsFixed(2) ?? '',
        category: item?.categoryName ?? 'Uncategorized',
        categories: categories,
      ),
    );
    if (draft == null) return;
    final quantity = double.parse(draft.quantity);
    final unitPrice = double.parse(draft.unitPrice);
    final updatedItem = ReceiptItem(
      id: item?.id ?? const Uuid().v4(),
      receiptId: details.receipt.id,
      itemName: draft.name,
      itemCode: draft.itemCode.isEmpty ? null : draft.itemCode,
      quantity: quantity,
      unitPrice: unitPrice,
      lineTotal: quantity * unitPrice,
      categoryName: draft.category,
      sortOrder: item?.sortOrder ?? details.items.length,
    );
    try {
      await ref.read(receiptRepositoryProvider).upsertReceiptItem(updatedItem);
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not save item: $error')));
    }
  }

  Future<void> _deleteItem(
    BuildContext context,
    WidgetRef ref,
    ReceiptItem item,
  ) async {
    try {
      await ref.read(receiptRepositoryProvider).deleteReceiptItem(item.id);
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not delete item: $error')));
    }
  }
}

class ReceiptAttachmentSection extends StatefulWidget {
  const ReceiptAttachmentSection({required this.attachments, super.key});

  final List<ReceiptAttachment> attachments;

  @override
  State<ReceiptAttachmentSection> createState() =>
      _ReceiptAttachmentSectionState();
}

class _ReceiptAttachmentSectionState extends State<ReceiptAttachmentSection> {
  bool _showOriginals = false;
  int _selectedOriginal = 0;
  String? _selectedPdfId;
  late final PdfViewerController _pdfController = PdfViewerController();

  bool _isPdf(ReceiptAttachment attachment) =>
      attachment.mimeType == 'application/pdf' ||
      attachment.fileName.toLowerCase().endsWith('.pdf');

  void _resetPdfZoom() {
    _pdfController.zoomLevel = 1;
  }

  @override
  Widget build(BuildContext context) {
    final stitched = widget.attachments
        .where((attachment) => attachment.isStitched)
        .toList();
    final originals =
        widget.attachments
            .where(
              (attachment) => !attachment.isStitched && !_isPdf(attachment),
            )
            .toList()
          ..sort(
            (left, right) => left.segmentIndex.compareTo(right.segmentIndex),
          );
    final pdfs = widget.attachments.where(_isPdf).toList();

    if (widget.attachments.isEmpty) {
      return const Card(
        color: AppColors.card,
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text('No receipt image or PDF attached'),
        ),
      );
    }

    final showPictureToggle = originals.length > 1;
    final displayOriginal = _showOriginals && originals.isNotEmpty;
    final selectedPdf = pdfs.any((pdf) => pdf.id == _selectedPdfId)
        ? pdfs.firstWhere((pdf) => pdf.id == _selectedPdfId)
        : null;
    final current =
        selectedPdf ??
        (displayOriginal
            ? originals[_selectedOriginal.clamp(0, originals.length - 1)]
            : stitched.isNotEmpty
            ? stitched.first
            : originals.isNotEmpty
            ? originals.first
            : pdfs.first);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showPictureToggle)
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: [
              const ButtonSegment(
                value: false,
                label: Text('Combined Receipt'),
              ),
              ButtonSegment(
                value: true,
                label: Text('Original Pictures (${originals.length})'),
              ),
            ],
            selected: {_showOriginals},
            onSelectionChanged: (value) => setState(() {
              _showOriginals = value.first;
              _selectedOriginal = 0;
              _selectedPdfId = null;
            }),
          ),
        if (_showOriginals && originals.length > 1) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (var index = 0; index < originals.length; index++)
                ChoiceChip(
                  label: Text('Part ${index + 1}'),
                  selected: index == _selectedOriginal,
                  onSelected: (_) => setState(() {
                    _selectedOriginal = index;
                    _selectedPdfId = null;
                  }),
                ),
            ],
          ),
        ],
        if (pdfs.length > 1 ||
            (pdfs.isNotEmpty &&
                (originals.isNotEmpty || stitched.isNotEmpty))) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final pdf in pdfs)
                ChoiceChip(
                  label: Text(pdf.fileName, overflow: TextOverflow.ellipsis),
                  selected: current.id == pdf.id,
                  onSelected: (_) => setState(() {
                    _selectedPdfId = pdf.id;
                    _showOriginals = false;
                  }),
                ),
            ],
          ),
        ],
        const SizedBox(height: 8),
        Expanded(
          child: _isPdf(current)
              ? _PdfReceiptViewer(
                  attachment: current,
                  controller: _pdfController,
                  onResetZoom: _resetPdfZoom,
                )
              : _InteractiveReceiptImage(attachment: current),
        ),
      ],
    );
  }
}

class _InteractiveReceiptImage extends StatefulWidget {
  const _InteractiveReceiptImage({required this.attachment});

  final ReceiptAttachment attachment;

  @override
  State<_InteractiveReceiptImage> createState() =>
      _InteractiveReceiptImageState();
}

class _InteractiveReceiptImageState extends State<_InteractiveReceiptImage> {
  final TransformationController _controller = TransformationController();

  double get _scale => _controller.value.getMaxScaleOnAxis();

  void _zoom(double factor, Offset focalPoint) {
    final nextScale = (_scale * factor).clamp(1.0, 5.0).toDouble();
    final appliedFactor = nextScale / _scale;
    _controller.value = _controller.value.clone()
      ..translateByDouble(focalPoint.dx, focalPoint.dy, 0, 1)
      ..scaleByDouble(appliedFactor, appliedFactor, 1, 1)
      ..translateByDouble(-focalPoint.dx, -focalPoint.dy, 0, 1);
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final factor = event.scrollDelta.dy < 0 ? 1.12 : 1 / 1.12;
    _zoom(factor, event.localPosition);
  }

  Future<void> _openFullscreen() => showDialog<void>(
    context: context,
    builder: (_) => ReceiptFullscreenViewer(attachment: widget.attachment),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: AppColors.appSurface,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppColors.border),
    ),
    clipBehavior: Clip.antiAlias,
    child: LayoutBuilder(
      builder: (context, constraints) => Listener(
        onPointerSignal: _handlePointerSignal,
        child: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                onDoubleTap: _openFullscreen,
                child: InteractiveViewer(
                  transformationController: _controller,
                  minScale: 1,
                  maxScale: 5,
                  panEnabled: true,
                  scaleEnabled: true,
                  trackpadScrollCausesScale: true,
                  boundaryMargin: const EdgeInsets.all(60),
                  child: SizedBox(
                    width: constraints.maxWidth,
                    height: constraints.maxHeight,
                    child: Image.memory(
                      widget.attachment.fileBytes,
                      fit: BoxFit.contain,
                      errorBuilder: (context, error, stackTrace) =>
                          const Center(
                            child: Text(
                              'Could not display this receipt image.',
                            ),
                          ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: Material(
                color: AppColors.card,
                elevation: 1,
                borderRadius: BorderRadius.circular(12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Zoom out',
                      onPressed: () => _zoom(
                        1 / 1.25,
                        Offset(
                          constraints.maxWidth / 2,
                          constraints.maxHeight / 2,
                        ),
                      ),
                      icon: const Icon(Icons.remove_rounded),
                    ),
                    TextButton(
                      onPressed: () => _controller.value = Matrix4.identity(),
                      child: const Text('Reset'),
                    ),
                    IconButton(
                      tooltip: 'Zoom in',
                      onPressed: () => _zoom(
                        1.25,
                        Offset(
                          constraints.maxWidth / 2,
                          constraints.maxHeight / 2,
                        ),
                      ),
                      icon: const Icon(Icons.add_rounded),
                    ),
                    IconButton(
                      tooltip: 'Full screen',
                      onPressed: _openFullscreen,
                      icon: const Icon(Icons.fullscreen_rounded),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _PdfReceiptViewer extends StatefulWidget {
  const _PdfReceiptViewer({
    required this.attachment,
    required this.controller,
    required this.onResetZoom,
  });

  final ReceiptAttachment attachment;
  final PdfViewerController controller;
  final VoidCallback onResetZoom;

  @override
  State<_PdfReceiptViewer> createState() => _PdfReceiptViewerState();
}

class _PdfReceiptViewerState extends State<_PdfReceiptViewer> {
  Future<void> _openFullscreen() => showDialog<void>(
    context: context,
    builder: (_) => ReceiptFullscreenViewer(attachment: widget.attachment),
  );

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppColors.border),
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: Row(
            children: [
              const Icon(
                Icons.picture_as_pdf_rounded,
                color: AppColors.darkGoldText,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  widget.attachment.fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              IconButton(
                tooltip: 'Reset zoom',
                onPressed: widget.onResetZoom,
                icon: const Icon(Icons.zoom_out_map_rounded),
              ),
              IconButton(
                tooltip: 'Full screen',
                onPressed: _openFullscreen,
                icon: const Icon(Icons.fullscreen_rounded),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: SfPdfViewer.memory(
            widget.attachment.fileBytes,
            controller: widget.controller,
            enableDoubleTapZooming: true,
            enableTextSelection: true,
            maxZoomLevel: 5,
          ),
        ),
      ],
    ),
  );
}

class _AmountRow extends StatelessWidget {
  const _AmountRow({
    required this.label,
    required this.amount,
    this.isTotal = false,
  });

  final String label;
  final String amount;
  final bool isTotal;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(fontWeight: isTotal ? FontWeight.w700 : null),
          ),
        ),
        Text(
          amount,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: isTotal ? 18 : null,
          ),
        ),
      ],
    ),
  );
}

class _ItemDraft {
  const _ItemDraft({
    required this.name,
    required this.itemCode,
    required this.quantity,
    required this.unitPrice,
    required this.category,
  });

  final String name;
  final String itemCode;
  final String quantity;
  final String unitPrice;
  final String category;
}

class _ReceiptItemDialog extends StatefulWidget {
  const _ReceiptItemDialog({
    required this.name,
    required this.itemCode,
    required this.quantity,
    required this.unitPrice,
    required this.category,
    required this.categories,
  });

  final String name;
  final String itemCode;
  final String quantity;
  final String unitPrice;
  final String category;
  final List<String> categories;

  @override
  State<_ReceiptItemDialog> createState() => _ReceiptItemDialogState();
}

class _ReceiptItemDialogState extends State<_ReceiptItemDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.name);
  late final _itemCode = TextEditingController(text: widget.itemCode);
  late final _quantity = TextEditingController(text: widget.quantity);
  late final _unitPrice = TextEditingController(text: widget.unitPrice);
  late String _category = widget.categories.contains(widget.category)
      ? widget.category
      : (widget.categories.isEmpty ? 'Uncategorized' : widget.categories.last);

  @override
  void dispose() {
    _name.dispose();
    _itemCode.dispose();
    _quantity.dispose();
    _unitPrice.dispose();
    super.dispose();
  }

  double? _number(String? value) =>
      value == null ? null : double.tryParse(value.trim());

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.name.isEmpty ? 'Add item' : 'Edit item'),
    content: Form(
      key: _formKey,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Item Name'),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Enter an item name'
                  : null,
            ),
            TextField(
              controller: _itemCode,
              decoration: const InputDecoration(
                labelText: 'Item Number / Code (optional)',
              ),
            ),
            TextFormField(
              controller: _quantity,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(labelText: 'Quantity'),
              validator: (value) {
                final number = _number(value);
                return number == null || number <= 0
                    ? 'Enter a quantity above zero'
                    : null;
              },
            ),
            TextFormField(
              controller: _unitPrice,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(labelText: 'Price per item'),
              validator: (value) =>
                  _number(value) == null ? 'Enter a valid price' : null,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _category,
              decoration: const InputDecoration(labelText: 'Category'),
              items:
                  (widget.categories.isEmpty
                          ? const ['Uncategorized']
                          : widget.categories)
                      .map(
                        (category) => DropdownMenuItem(
                          value: category,
                          child: Text(category),
                        ),
                      )
                      .toList(),
              onChanged: (value) {
                if (value != null) setState(() => _category = value);
              },
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (!_formKey.currentState!.validate()) return;
          Navigator.pop(
            context,
            _ItemDraft(
              name: _name.text.trim(),
              itemCode: _itemCode.text.trim(),
              quantity: _quantity.text.trim(),
              unitPrice: _unitPrice.text.trim(),
              category: _category,
            ),
          );
        },
        child: const Text('Save'),
      ),
    ],
  );
}

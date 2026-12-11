import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:receipt_vault_v2/app/theme.dart';
import 'package:receipt_vault_v2/data/database/app_database.dart';
import 'package:receipt_vault_v2/data/providers.dart';
import 'package:receipt_vault_v2/data/services/merchant_logo_service.dart';
import 'package:receipt_vault_v2/data/services/receipt_ocr_service.dart';
import 'package:receipt_vault_v2/features/receipts/presentation/receipt_attachment_preview.dart';
import 'package:receipt_vault_v2/features/settings/presentation/settings_drawer.dart';
import 'package:uuid/uuid.dart';

class SaveReceiptModal extends ConsumerStatefulWidget {
  const SaveReceiptModal({required this.result, super.key});

  final ReceiptCaptureResult result;

  @override
  ConsumerState<SaveReceiptModal> createState() => _SaveReceiptModalState();
}

class _SaveReceiptModalState extends ConsumerState<SaveReceiptModal> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _merchant;
  late final TextEditingController _receiptNumber;
  late final TextEditingController _subtotal;
  late final TextEditingController _tax;
  late final TextEditingController _total;
  late final TextEditingController _notes;
  late DateTime _date;
  late String _currency;
  String _expenseType = 'personal';
  bool _shareWithFamily = true;
  bool _saving = false;
  late MerchantLogoResult? _merchantLogoResult;
  late final List<_EditableItem> _items;

  @override
  void initState() {
    super.initState();
    final result = widget.result;
    _merchant = TextEditingController(text: result.merchantName);
    _receiptNumber = TextEditingController(text: result.receiptNumber ?? '');
    _subtotal = TextEditingController(text: result.subtotal.toStringAsFixed(2));
    _tax = TextEditingController(text: result.tax.toStringAsFixed(2));
    _total = TextEditingController(text: result.total.toStringAsFixed(2));
    _notes = TextEditingController();
    _date = result.receiptDate;
    _currency = result.currency;
    final preferences = ref.read(settingsPreferencesProvider);
    _expenseType = preferences.businessExpense ? 'business' : 'personal';
    _merchantLogoResult = result.merchantLogoResult;
    _items = result.items.map(_EditableItem.fromParsed).toList();
  }

  @override
  void dispose() {
    _merchant.dispose();
    _receiptNumber.dispose();
    _subtotal.dispose();
    _tax.dispose();
    _total.dispose();
    _notes.dispose();
    for (final item in _items) {
      item.dispose();
    }
    super.dispose();
  }

  Future<void> _selectDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(1990),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (selected != null && mounted) setState(() => _date = selected);
  }

  Future<void> _overrideMerchant() async {
    final controller = TextEditingController(text: _merchant.text);
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Change merchant'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Merchant name',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.onPrimary,
            ),
            child: const Text('Use merchant'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value == null || value.trim().isEmpty || !mounted) return;
    setState(() {
      _merchant.text = value.trim();
      _merchantLogoResult = _merchantLogoResult?.copyWith(
        merchantName: value.trim(),
        confidence: 1,
        matchSource: 'manual',
      );
    });
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final profile = ref.read(userProfileProvider).valueOrNull;
      final group = ref.read(familyGroupProvider).valueOrNull;
      final receiptId = const Uuid().v4();
      final items = <ReceiptItem>[];
      for (var index = 0; index < _items.length; index++) {
        final item = _items[index];
        final name = item.name.text.trim();
        final quantity = _parseNumber(item.quantity.text) ?? 1;
        final unitPrice = _parseNumber(item.unitPrice.text);
        if (name.isEmpty || unitPrice == null || quantity <= 0) continue;
        items.add(
          ReceiptItem(
            id: const Uuid().v4(),
            receiptId: receiptId,
            itemName: name,
            itemCode: _optionalCode(item.itemCode.text),
            quantity: quantity,
            unitPrice: unitPrice,
            lineTotal: quantity * unitPrice,
            categoryName: item.category,
            sortOrder: index,
          ),
        );
      }

      final receipt = Receipt(
        id: receiptId,
        merchantName: _merchant.text.trim(),
        receiptNumber: _receiptNumber.text.trim().isEmpty
            ? null
            : _receiptNumber.text.trim(),
        receiptDate: _date,
        subtotal: _parseNumber(_subtotal.text)!,
        tax: _parseNumber(_tax.text)!,
        total: _parseNumber(_total.text)!,
        currency: _currency,
        sourceType: widget.result.sourceType,
        expenseType: _expenseType,
        isSharedWithFamily: _shareWithFamily,
        isLongStitch: widget.result.isLongStitch,
        uploadedByUserId: profile?.id ?? 'local-user',
        uploadedByName: profile?.fullName ?? 'You',
        familyGroupId: _shareWithFamily ? group?.id : null,
        rawOcrText: widget.result.rawText,
        notes: _notes.text.trim(),
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        isDeleted: false,
        deletedAt: null,
        syncStatus: 'pending',
      );
      final attachments = widget.result.attachments
          .map(
            (attachment) => ReceiptAttachment(
              id: attachment.id,
              receiptId: receiptId,
              fileName: attachment.fileName,
              mimeType: attachment.mimeType,
              segmentIndex: attachment.segmentIndex,
              isStitched: attachment.isStitched,
              fileBytes: attachment.fileBytes,
              createdAt: attachment.createdAt,
            ),
          )
          .toList();
      await ref
          .read(receiptRepositoryProvider)
          .saveCompleteReceipt(
            receipt: receipt,
            items: items,
            attachments: attachments,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'Receipt & ${items.length} items saved to local vault',
            ),
          ),
        );
      Navigator.of(context).pop(receiptId);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('Could not save receipt: $error')),
        );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  double? _parseNumber(String value) =>
      double.tryParse(value.trim().replaceAll(',', ''));

  String? _optionalCode(String value) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  double get _itemsSubtotal => _items.fold<double>(0, (total, item) {
    final quantity = _parseNumber(item.quantity.text) ?? 0;
    final unitPrice = _parseNumber(item.unitPrice.text) ?? 0;
    return total + quantity * unitPrice;
  });

  Future<void> _editItem({int? index}) async {
    final existing = index == null ? null : _items[index];
    late final List<Category> categories;
    try {
      categories = await ref.read(receiptCategoriesProvider.future);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not load item categories: $error')),
      );
      return;
    }
    if (!mounted) return;
    final draft = await showDialog<_ItemDraft>(
      context: context,
      builder: (context) => _ReceiptItemEditor(
        name: existing?.name.text ?? '',
        itemCode: existing?.itemCode.text ?? '',
        quantity: existing?.quantity.text ?? '1',
        unitPrice: existing?.unitPrice.text ?? '',
        category: existing?.category ?? 'Uncategorized',
        categories: categories.map((category) => category.name).toList(),
        onPriceChanged: (quantity, unitPrice) {
          final subtotal = _items.fold<double>(0, (total, item) {
            if (index != null && item == _items[index]) return total;
            return total +
                (_parseNumber(item.quantity.text) ?? 0) *
                    (_parseNumber(item.unitPrice.text) ?? 0);
          });
          final updatedSubtotal = subtotal + quantity * unitPrice;
          _subtotal.text = updatedSubtotal.toStringAsFixed(2);
          _total.text = (updatedSubtotal + (_parseNumber(_tax.text) ?? 0))
              .toStringAsFixed(2);
        },
      ),
    );
    if (!mounted) return;
    if (draft == null) {
      setState(() {
        _subtotal.text = _itemsSubtotal.toStringAsFixed(2);
        _total.text = (_itemsSubtotal + (_parseNumber(_tax.text) ?? 0))
            .toStringAsFixed(2);
      });
      return;
    }
    final updated = _EditableItem(
      category: draft.category,
      name: draft.name,
      itemCode: draft.itemCode,
      quantity: draft.quantity,
      unitPrice: draft.unitPrice,
    );
    setState(() {
      if (index == null) {
        _items.add(updated);
      } else {
        _items[index].dispose();
        _items[index] = updated;
      }
      _subtotal.text = _itemsSubtotal.toStringAsFixed(2);
      _total.text = (_itemsSubtotal + (_parseNumber(_tax.text) ?? 0))
          .toStringAsFixed(2);
    });
  }

  String? _requiredNumber(String? value) {
    if (value == null || _parseNumber(value) == null) {
      return 'Enter a valid amount';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: FractionallySizedBox(
        heightFactor: 0.94,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Review receipt',
                      style: Theme.of(context).textTheme.titleLarge
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: _saving ? null : () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Form(
                key: _formKey,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                  children: [
                    if (widget.result.attachments.isNotEmpty) ...[
                      Text(
                        'Scanned receipt',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      for (final attachment in widget.result.attachments)
                        ReceiptAttachmentPreview(
                          attachment: attachment,
                          height: 240,
                        ),
                      const SizedBox(height: 12),
                    ],
                    if (_merchantLogoResult case final identification?) ...[
                      _MerchantIdentificationCard(
                        result: identification,
                        onOverride: _overrideMerchant,
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (widget.result.isAiProcessed) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.primaryContainer,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFFDE68A)),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.auto_awesome_rounded,
                              size: 15,
                              color: AppColors.darkGoldText,
                            ),
                            SizedBox(width: 6),
                            Text(
                              'AI Scan Enhanced Extraction',
                              style: TextStyle(
                                color: AppColors.darkGoldText,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextFormField(
                      controller: _merchant,
                      decoration: const InputDecoration(
                        labelText: 'Merchant',
                        border: OutlineInputBorder(),
                      ),
                      validator: (value) =>
                          value == null || value.trim().isEmpty
                          ? 'Merchant is required'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _selectDate,
                            icon: const Icon(Icons.calendar_today_outlined),
                            label: Text(DateFormat.yMMMd().format(_date)),
                          ),
                        ),
                        const SizedBox(width: 10),
                        DropdownButton<String>(
                          value: _currency,
                          items: const [
                            DropdownMenuItem(value: 'CAD', child: Text('CAD')),
                            DropdownMenuItem(value: 'USD', child: Text('USD')),
                          ],
                          onChanged: (value) {
                            if (value != null) {
                              setState(() => _currency = value);
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _receiptNumber,
                      decoration: const InputDecoration(
                        labelText: 'Receipt / Invoice #',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(child: _amountField('Subtotal', _subtotal)),
                        const SizedBox(width: 8),
                        Expanded(child: _amountField('GST/HST', _tax)),
                        const SizedBox(width: 8),
                        Expanded(child: _amountField('Total', _total)),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'Expense type',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 8),
                    SegmentedButton<String>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: 'personal',
                          label: Text('Personal'),
                        ),
                        ButtonSegment(
                          value: 'business',
                          label: Text('Business'),
                        ),
                      ],
                      selected: {_expenseType},
                      onSelectionChanged: (value) =>
                          setState(() => _expenseType = value.first),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Share with family'),
                      subtitle: const Text(
                        'Turn off to keep this receipt private',
                      ),
                      value: _shareWithFamily,
                      activeTrackColor: AppColors.primary,
                      onChanged: (value) =>
                          setState(() => _shareWithFamily = value),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Items (${_items.length})',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: _saving ? null : () => _editItem(),
                          icon: const Icon(Icons.add_rounded),
                          label: const Text('Add Item'),
                        ),
                      ],
                    ),
                    if (_items.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          'No line items were detected. Add them here.',
                        ),
                      ),
                    for (var index = 0; index < _items.length; index++)
                      _buildItemRow(index),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _notes,
                      minLines: 2,
                      maxLines: 4,
                      decoration: const InputDecoration(
                        labelText: 'Notes',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    if (widget.result.rawText.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Card(
                        color: AppColors.softGoldSurface,
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Full scanned text',
                                style: Theme.of(context).textTheme.titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 8),
                              Container(
                                constraints: const BoxConstraints(
                                  maxHeight: 220,
                                ),
                                width: double.infinity,
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: AppColors.card,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: AppColors.border),
                                ),
                                child: SingleChildScrollView(
                                  child: SelectableText(
                                    widget.result.rawText,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            SafeArea(
              top: false,
              minimum: const EdgeInsets.fromLTRB(20, 10, 20, 14),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.onPrimary,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                  ),
                  icon: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.save_outlined),
                  label: const Text('Save & Categorize Receipt'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _amountField(String label, TextEditingController controller) {
    return TextFormField(
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: label,
        prefixText: _currency == 'CAD' ? r'$' : r'US$',
        border: const OutlineInputBorder(),
      ),
      validator: _requiredNumber,
    );
  }

  Widget _buildItemRow(int index) {
    final item = _items[index];
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        onTap: _saving ? null : () => _editItem(index: index),
        title: Text(
          item.name.text.isEmpty ? 'Unnamed item' : item.name.text,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (item.itemCode.text.trim().isNotEmpty)
                Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text('#${item.itemCode.text.trim()}'),
                  backgroundColor: AppColors.primaryContainer,
                  side: BorderSide.none,
                ),
              Text(
                '${_parseNumber(item.quantity.text) ?? 1} × ${NumberFormat.currency(name: _currency).format(_parseNumber(item.unitPrice.text) ?? 0)} · ${item.category}',
              ),
            ],
          ),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              NumberFormat.currency(name: _currency).format(
                (_parseNumber(item.quantity.text) ?? 1) *
                    (_parseNumber(item.unitPrice.text) ?? 0),
              ),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            IconButton(
              tooltip: 'Remove item',
              onPressed: _saving
                  ? null
                  : () => setState(() {
                      _items.removeAt(index).dispose();
                      _subtotal.text = _itemsSubtotal.toStringAsFixed(2);
                      _total.text =
                          (_itemsSubtotal + (_parseNumber(_tax.text) ?? 0))
                              .toStringAsFixed(2);
                    }),
              icon: const Icon(Icons.delete_outline_rounded),
            ),
          ],
        ),
      ),
    );
  }
}

class _EditableItem {
  _EditableItem({
    required this.category,
    String name = '',
    String itemCode = '',
    String quantity = '1',
    String unitPrice = '0.00',
  }) : name = TextEditingController(text: name),
       itemCode = TextEditingController(text: itemCode),
       quantity = TextEditingController(text: quantity),
       unitPrice = TextEditingController(text: unitPrice);

  factory _EditableItem.fromParsed(ParsedReceiptItem item) => _EditableItem(
    category: item.categoryName,
    name: item.name,
    itemCode: item.itemCode ?? '',
    quantity: item.quantity.toString(),
    unitPrice: item.unitPrice.toStringAsFixed(2),
  );

  final TextEditingController name;
  final TextEditingController itemCode;
  final TextEditingController quantity;
  final TextEditingController unitPrice;
  String category;

  void dispose() {
    name.dispose();
    itemCode.dispose();
    quantity.dispose();
    unitPrice.dispose();
  }
}

class _MerchantIdentificationCard extends StatelessWidget {
  const _MerchantIdentificationCard({
    required this.result,
    required this.onOverride,
  });

  final MerchantLogoResult result;
  final VoidCallback onOverride;

  String get _sourceDescription => switch (result.matchSource) {
    'logo_ai' => 'Matched via logo graphic & receipt header',
    'manual' => 'Manually verified',
    _ => 'Matched via receipt header',
  };

  @override
  Widget build(BuildContext context) {
    final confidence = (result.confidence * 100).round();
    return Card(
      color: AppColors.softGoldSurface,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            color: AppColors.primaryContainer,
            child: const Row(
              children: [
                Icon(
                  Icons.verified_rounded,
                  size: 18,
                  color: Color(0xFF15803D),
                ),
                SizedBox(width: 7),
                Text(
                  'Merchant Identified',
                  style: TextStyle(
                    color: AppColors.darkGoldText,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    width: 58,
                    height: 58,
                    child: result.logoCropBytes == null
                        ? const ColoredBox(
                            color: AppColors.primaryContainer,
                            child: Icon(
                              Icons.storefront_outlined,
                              color: AppColors.darkGoldText,
                            ),
                          )
                        : Image.memory(
                            result.logoCropBytes!,
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) =>
                                const ColoredBox(
                                  color: AppColors.primaryContainer,
                                  child: Icon(
                                    Icons.storefront_outlined,
                                    color: AppColors.darkGoldText,
                                  ),
                                ),
                          ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        result.merchantName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _sourceDescription,
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: AppColors.mutedText),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primaryContainer,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Text(
                    '$confidence% Confidence',
                    style: const TextStyle(
                      color: AppColors.darkGoldText,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: onOverride,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.darkGoldText,
                visualDensity: VisualDensity.compact,
              ),
              child: const Text('Wrong store? Change ▾'),
            ),
          ),
        ],
      ),
    );
  }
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

class _ReceiptItemEditor extends StatefulWidget {
  const _ReceiptItemEditor({
    required this.name,
    required this.itemCode,
    required this.quantity,
    required this.unitPrice,
    required this.category,
    required this.categories,
    required this.onPriceChanged,
  });

  final String name;
  final String itemCode;
  final String quantity;
  final String unitPrice;
  final String category;
  final List<String> categories;
  final void Function(double quantity, double unitPrice) onPriceChanged;

  @override
  State<_ReceiptItemEditor> createState() => _ReceiptItemEditorState();
}

class _ReceiptItemEditorState extends State<_ReceiptItemEditor> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name = TextEditingController(
    text: widget.name,
  );
  late final TextEditingController _itemCode = TextEditingController(
    text: widget.itemCode,
  );
  late final TextEditingController _quantity = TextEditingController(
    text: widget.quantity,
  );
  late final TextEditingController _unitPrice = TextEditingController(
    text: widget.unitPrice,
  );
  late String _category = widget.categories.contains(widget.category)
      ? widget.category
      : (widget.categories.isEmpty ? 'Uncategorized' : widget.categories.last);

  @override
  void initState() {
    super.initState();
    _quantity.addListener(_notifyPriceChange);
    _unitPrice.addListener(_notifyPriceChange);
  }

  @override
  void dispose() {
    _name.dispose();
    _itemCode.dispose();
    _quantity.dispose();
    _unitPrice.dispose();
    super.dispose();
  }

  double? _number(String value) => double.tryParse(value.trim());

  void _notifyPriceChange() {
    final quantity = _number(_quantity.text);
    final unitPrice = _number(_unitPrice.text);
    if (quantity == null || quantity <= 0 || unitPrice == null) return;
    widget.onPriceChanged(quantity, unitPrice);
  }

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
              autofocus: true,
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
                final number = value == null ? null : _number(value);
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
              validator: (value) => value == null || _number(value) == null
                  ? 'Enter a valid price'
                  : null,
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
        child: const Text('Done'),
      ),
    ],
  );
}

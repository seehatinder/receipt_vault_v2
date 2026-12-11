import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:receipt_vault_v2/app/theme.dart';
import 'package:receipt_vault_v2/data/providers.dart';
import 'package:receipt_vault_v2/data/repositories/receipt_repository.dart';

class DeletedReceiptsPage extends ConsumerStatefulWidget {
  const DeletedReceiptsPage({super.key});

  @override
  ConsumerState<DeletedReceiptsPage> createState() =>
      _DeletedReceiptsPageState();
}

class _DeletedReceiptsPageState extends ConsumerState<DeletedReceiptsPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.invalidate(purgeExpiredDeletedReceiptsProvider);
    });
  }

  @override
  Widget build(BuildContext context) {
    final deletedState = ref.watch(deletedReceiptsStreamProvider);
    final retentionDays =
        ref.watch(trashRetentionDaysProvider).valueOrNull ?? 30;
    final receipts = deletedState.valueOrNull ?? const <ReceiptWithDetails>[];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Deleted Receipts'),
        actions: [
          if (receipts.isNotEmpty)
            TextButton(
              onPressed: () => _emptyDeleted(context),
              child: const Text('Empty Deleted'),
            ),
        ],
      ),
      body: deletedState.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) =>
            Center(child: Text('Could not load deleted receipts: $error')),
        data: (items) => items.isEmpty
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('Deleted receipts will appear here.'),
                ),
              )
            : ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) => _DeletedReceiptCard(
                  details: items[index],
                  retentionDays: retentionDays,
                  onRestore: () => _restore(items[index].receipt.id),
                  onDelete: () =>
                      _permanentlyDelete(context, items[index].receipt.id),
                ),
              ),
      ),
    );
  }

  Future<void> _restore(String receiptId) async {
    try {
      await ref.read(receiptRepositoryProvider).restoreReceipt(receiptId);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Receipt restored.')));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not restore receipt: $error')),
        );
      }
    }
  }

  Future<void> _permanentlyDelete(
    BuildContext context,
    String receiptId,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete permanently?'),
        content: const Text(
          'This receipt and its items and attachments cannot be recovered.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete Permanently'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref
          .read(receiptRepositoryProvider)
          .permanentlyDeleteReceipt(receiptId);
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not delete receipt: $error')),
        );
      }
    }
  }

  Future<void> _emptyDeleted(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Empty Deleted Receipts?'),
        content: const Text(
          'All deleted receipts and their attachments will be permanently removed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Empty Deleted'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref.read(receiptRepositoryProvider).emptyDeletedReceipts();
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not empty Deleted Receipts: $error')),
        );
      }
    }
  }
}

class _DeletedReceiptCard extends StatelessWidget {
  const _DeletedReceiptCard({
    required this.details,
    required this.retentionDays,
    required this.onRestore,
    required this.onDelete,
  });

  final ReceiptWithDetails details;
  final int retentionDays;
  final VoidCallback onRestore;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final receipt = details.receipt;
    final currency = NumberFormat.currency(name: receipt.currency);
    final deletedAt = receipt.deletedAt ?? DateTime.now();
    final expiresAt = deletedAt.add(Duration(days: retentionDays));
    final remaining = expiresAt.difference(DateTime.now());
    final daysRemaining = remaining.isNegative
        ? 0
        : remaining.inDays +
              (remaining.inMicroseconds % Duration(days: 1).inMicroseconds == 0
                  ? 0
                  : 1);

    return Card(
      color: AppColors.card,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        receipt.merchantName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 4),
                      Text(DateFormat.yMMMd().format(receipt.receiptDate)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  currency.format(receipt.total),
                  style: Theme.of(context).textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: 10),
            DecoratedBox(
              decoration: BoxDecoration(
                color: AppColors.softGoldSurface,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: AppColors.primaryContainer),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                child: Text(
                  'Deletes in $daysRemaining days',
                  style: const TextStyle(
                    color: AppColors.darkGoldText,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: onRestore,
                  icon: const Icon(Icons.restore_rounded),
                  label: const Text('Restore'),
                ),
                OutlinedButton.icon(
                  onPressed: onDelete,
                  icon: const Icon(Icons.delete_forever_outlined),
                  label: const Text('Delete Permanently'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.error,
                    side: BorderSide(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

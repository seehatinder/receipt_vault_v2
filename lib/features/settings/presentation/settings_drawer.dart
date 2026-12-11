import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:receipt_vault_v2/app/profile_avatar.dart';
import 'package:receipt_vault_v2/app/theme.dart';
import 'package:receipt_vault_v2/data/providers.dart';

final settingsPreferencesProvider = ChangeNotifierProvider<SettingsPreferences>(
  (ref) {
    return SettingsPreferences();
  },
);

class SettingsPreferences extends ChangeNotifier {
  bool _businessExpense = false;
  bool _autoEnhanceScans = true;

  bool get businessExpense => _businessExpense;
  bool get autoEnhanceScans => _autoEnhanceScans;

  void setBusinessExpense(bool value) {
    _businessExpense = value;
    notifyListeners();
  }

  void setAutoEnhanceScans(bool value) {
    _autoEnhanceScans = value;
    notifyListeners();
  }
}

class SettingsDrawer extends ConsumerWidget {
  const SettingsDrawer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preferences = ref.watch(settingsPreferencesProvider);
    final profileState = ref.watch(userProfileProvider);
    final profile = profileState.valueOrNull;
    final familyGroupState = ref.watch(familyGroupProvider);
    final familyGroup = familyGroupState.valueOrNull;
    final familyMembersState = familyGroup == null
        ? null
        : ref.watch(familyMembersProvider(familyGroup.id));
    final retentionDays =
        ref.watch(trashRetentionDaysProvider).valueOrNull ?? 30;
    final autoSaveReceipt =
        ref.watch(autoSaveReceiptProvider).valueOrNull ?? false;
    final multiReceiptScan =
        ref.watch(multiReceiptScanProvider).valueOrNull ?? false;
    final deletedCount =
        ref.watch(deletedReceiptsStreamProvider).valueOrNull?.length ?? 0;
    final profileName = profileState.when(
      data: (user) => user?.fullName ?? 'Set up your profile',
      loading: () => 'Loading profile...',
      error: (_, _) => 'Profile unavailable',
    );
    final currency = profileState.when(
      data: (user) => user == null
          ? 'Not set'
          : user.currency == 'USD'
          ? 'USD \$'
          : 'CAD \$',
      loading: () => 'Loading...',
      error: (_, _) => 'Unavailable',
    );
    final taxRate = profileState.when(
      data: (user) => user == null ? 'Not set' : _taxLabel(user.province),
      loading: () => 'Loading...',
      error: (_, _) => 'Unavailable',
    );
    final familySummary = familyGroupState.when(
      data: (group) {
        if (group == null) return 'No family group';
        final displayName = group.name;
        return familyMembersState?.when(
              data: (members) =>
                  '$displayName — ${members.where((member) => member.status == 'active').length} members',
              loading: () => '$displayName — loading members...',
              error: (_, _) => '$displayName — member list unavailable',
            ) ??
            displayName;
      },
      loading: () => 'Loading household...',
      error: (_, _) => 'Household unavailable',
    );
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Drawer(
        width: 308,
        backgroundColor: AppColors.card,
        surfaceTintColor: Colors.transparent,
        elevation: 12,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.horizontal(right: Radius.circular(28)),
        ),
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 12, 18),
                child: Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: () {
                          Navigator.of(context).pop();
                          context.push('/profile');
                        },
                        borderRadius: BorderRadius.circular(12),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              ProfileAvatar(
                                avatarBytes: profile?.avatarBytes,
                                initials: initialsForName(profileName),
                                radius: 24,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      profileName,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      'Edit Profile  ›',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            color: AppColors.mutedText,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close settings',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(left: 4, bottom: 8),
                      child: Text(
                        'PREFERENCES',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: AppColors.mutedText,
                          letterSpacing: 1,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    _SettingRow(
                      icon: Icons.currency_exchange_rounded,
                      title: 'Default Currency',
                      value: currency,
                      onTap: () {
                        Navigator.of(context).pop();
                        context.push('/profile');
                      },
                    ),
                    _SettingRow(
                      icon: Icons.category_rounded,
                      title: 'Default Expense Type',
                      subtitle: preferences.businessExpense
                          ? 'Business'
                          : 'Personal',
                      trailing: _ExpenseTypeToggle(
                        isBusiness: preferences.businessExpense,
                        onChanged: ref
                            .read(settingsPreferencesProvider)
                            .setBusinessExpense,
                      ),
                    ),
                    _SettingRow(
                      icon: Icons.percent_rounded,
                      title: 'Default Tax Rate',
                      value: taxRate,
                      onTap: () {
                        Navigator.of(context).pop();
                        context.push('/profile');
                      },
                    ),
                    _SettingRow(
                      icon: Icons.auto_fix_high_rounded,
                      title: 'Auto-Enhance Scans',
                      subtitle: 'Improve clarity automatically',
                      trailing: Switch.adaptive(
                        value: preferences.autoEnhanceScans,
                        activeTrackColor: AppColors.primary,
                        onChanged: ref
                            .read(settingsPreferencesProvider)
                            .setAutoEnhanceScans,
                      ),
                    ),
                    _SettingRow(
                      icon: Icons.save_alt_rounded,
                      title: 'Auto-Save Receipt',
                      subtitle: 'Skip review & save in background',
                      trailing: Switch.adaptive(
                        value: autoSaveReceipt,
                        activeTrackColor: AppColors.primary,
                        onChanged: (enabled) {
                          ref
                              .read(receiptRepositoryProvider)
                              .updateAutoSaveReceipt(enabled);
                        },
                      ),
                    ),
                    _SettingRow(
                      icon: Icons.dynamic_feed_rounded,
                      title: 'Multiple Receipt Scan',
                      subtitle: 'Return to Capture after saving',
                      trailing: Switch.adaptive(
                        value: multiReceiptScan,
                        activeTrackColor: AppColors.primary,
                        onChanged: (enabled) {
                          ref
                              .read(receiptRepositoryProvider)
                              .updateMultiReceiptScan(enabled);
                        },
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Divider(height: 1),
                    ),
                    _SettingRow(
                      icon: Icons.groups_rounded,
                      title: 'Family Group',
                      subtitle: familySummary,
                      onTap: () {
                        Navigator.of(context).pop();
                        context.go('/family');
                      },
                    ),
                    _SettingRow(
                      icon: Icons.delete_outline_rounded,
                      title: 'Deleted Receipts',
                      subtitle: '$deletedCount receipts',
                      onTap: () {
                        Navigator.of(context).pop();
                        context.push('/deleted');
                      },
                    ),
                    _SettingRow(
                      icon: Icons.delete_sweep_outlined,
                      title: 'Deleted Receipts Retention',
                      subtitle:
                          'Automatically removed after $retentionDays days',
                      onTap: () => _showTrashRetentionDialog(
                        context,
                        ref,
                        retentionDays,
                      ),
                    ),
                    _SettingRow(
                      icon: Icons.backup_rounded,
                      title: 'Backup & Restore DB',
                      subtitle: 'Manage your local backup',
                      onTap: () => showDialog<void>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: const Text('Backup & Restore'),
                          content: const Text(
                            'Database backup and restore will be available soon.',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: const Text('Close'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.softGoldSurface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFFDE68A)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.storage_rounded,
                            size: 18,
                            color: AppColors.darkGoldText,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Offline SQLite Storage',
                              style: Theme.of(context).textTheme.labelLarge
                                  ?.copyWith(
                                    color: AppColors.darkGoldText,
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: const LinearProgressIndicator(
                          value: 0.37,
                          minHeight: 6,
                          backgroundColor: Color(0xFFFDE68A),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '18.4 MB',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.darkGoldText,
                          fontWeight: FontWeight.w600,
                        ),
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

  String _taxLabel(String? province) => switch (province) {
    'Ontario' => 'HST 13%',
    'Alberta' => 'GST 5%',
    'British Columbia' => 'PST/GST 12%',
    'Quebec' => 'GST/QST 14.975%',
    'Nova Scotia' => 'HST 15%',
    _ => 'HST 13%',
  };

  void _showTrashRetentionDialog(
    BuildContext context,
    WidgetRef ref,
    int currentDays,
  ) {
    final customController = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Deleted Receipts Retention'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Select how long soft-deleted receipts are kept before being permanently erased:',
              style: TextStyle(color: AppColors.mutedText, fontSize: 13),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [7, 14, 30, 60, 90].map((days) {
                final selected = currentDays == days;
                return ChoiceChip(
                  label: Text('$days Days'),
                  selected: selected,
                  selectedColor: AppColors.primaryContainer,
                  onSelected: (_) {
                    ref
                        .read(receiptRepositoryProvider)
                        .updateTrashRetentionDays(days);
                    Navigator.pop(context);
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: customController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Custom Days',
                border: OutlineInputBorder(),
                suffixText: 'days',
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Deleted receipts are automatically removed after X days.',
              style: TextStyle(fontSize: 11, color: AppColors.mutedText),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final val = int.tryParse(customController.text.trim());
              if (val != null && val >= 1) {
                ref
                    .read(receiptRepositoryProvider)
                    .updateTrashRetentionDays(val);
                Navigator.pop(context);
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({
    required this.icon,
    required this.title,
    this.value,
    this.subtitle,
    this.trailing,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String? value;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final content = Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: AppColors.softGoldSurface,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(icon, size: 19, color: AppColors.darkGoldText),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
              if (value != null || subtitle != null) ...[
                const SizedBox(height: 3),
                Text(
                  value ?? subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall
                      ?.copyWith(color: AppColors.mutedText),
                ),
              ],
            ],
          ),
        ),
        if (value != null)
          const Icon(
            Icons.chevron_right_rounded,
            color: AppColors.mutedText,
            size: 20,
          )
        else if (trailing != null)
          trailing!
        else if (onTap != null)
          const Icon(
            Icons.chevron_right_rounded,
            color: AppColors.mutedText,
            size: 20,
          ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 9),
            child: content,
          ),
        ),
      ),
    );
  }
}

class _ExpenseTypeToggle extends StatelessWidget {
  const _ExpenseTypeToggle({required this.isBusiness, required this.onChanged});

  final bool isBusiness;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<bool>(
      showSelectedIcon: false,
      style: ButtonStyle(
        visualDensity: VisualDensity.compact,
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 7),
        ),
        textStyle: const WidgetStatePropertyAll(
          TextStyle(fontSize: 10, fontWeight: FontWeight.w600),
        ),
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? AppColors.primaryContainer
              : AppColors.card,
        ),
        foregroundColor: const WidgetStatePropertyAll(AppColors.onPrimary),
        side: const WidgetStatePropertyAll(BorderSide(color: AppColors.border)),
      ),
      segments: const [
        ButtonSegment(value: false, label: Text('Personal')),
        ButtonSegment(value: true, label: Text('Business')),
      ],
      selected: {isBusiness},
      onSelectionChanged: (selection) => onChanged(selection.first),
    );
  }
}

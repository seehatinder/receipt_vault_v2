import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:receipt_vault_v2/app/profile_avatar.dart';
import 'package:receipt_vault_v2/app/theme.dart';
import 'package:receipt_vault_v2/data/database/app_database.dart';
import 'package:receipt_vault_v2/data/providers.dart';
import 'package:receipt_vault_v2/data/repositories/receipt_repository.dart';

enum _Timeframe { thisMonth, last30Days, allTime }
enum _ScopeFilter { all, personal, business }

class HouseholdDashboardPage extends ConsumerStatefulWidget {
  const HouseholdDashboardPage({super.key});

  @override
  ConsumerState<HouseholdDashboardPage> createState() =>
      _HouseholdDashboardPageState();
}

class _HouseholdDashboardPageState
    extends ConsumerState<HouseholdDashboardPage> {
  _Timeframe _timeframe = _Timeframe.thisMonth;
  _ScopeFilter _scope = _ScopeFilter.all;

  @override
  Widget build(BuildContext context) {
    final profileState = ref.watch(userProfileProvider);
    final groupState = ref.watch(familyGroupProvider);
    final receiptsState = ref.watch(receiptsStreamProvider);

    final profile = profileState.valueOrNull;
    final currencySymbol = profile?.currency == 'USD' ? 'USD \$' : 'CAD \$';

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

    final categories = _calculateCategories(filteredReceipts);
    final topCategory = categories.isNotEmpty ? categories.first : null;

    final recentReceipts = List<ReceiptWithDetails>.of(filteredReceipts)
      ..sort(
        (left, right) =>
            right.receipt.receiptDate.compareTo(left.receipt.receiptDate),
      );
    final topRecent = recentReceipts.take(5).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
          _buildHeader(context, profileState, profile),
          const SizedBox(height: 14),
          _buildFilterBar(context),
          const SizedBox(height: 16),
          _buildKpiGrid(
            context,
            totalSpend: totalSpend,
            receiptCount: receiptCount,
            personalSpend: personalSpend,
            businessSpend: businessSpend,
            avgSpend: avgSpend,
            topCategory: topCategory,
            currencySymbol: currencySymbol,
          ),
          const SizedBox(height: 18),
          _buildQuickActionBar(context),
          const SizedBox(height: 20),
          _buildTopCategoriesSection(
            context,
            categories: categories,
            totalSpend: totalSpend,
            currencySymbol: currencySymbol,
          ),
          const SizedBox(height: 20),
          _buildRecentReceiptsSection(
            context,
            receipts: topRecent,
            currencySymbol: currencySymbol,
          ),
          const SizedBox(height: 20),
          groupState.when(
            loading: () => const SizedBox(height: 120),
            error: (error, _) => _ErrorCard(error: error),
            data: (household) {
              if (household == null) {
                return const _InfoCard(
                  title: 'No family group yet',
                  message: 'Create or join a household to see shared activity.',
                );
              }
              return _HouseholdSummary(
                groupId: household.id,
                name: household.name,
                linkedProfile: profile,
              );
            },
          ),
        ],
      );
  }

  Widget _buildHeader(
    BuildContext context,
    AsyncValue<UserProfile?> profileState,
    UserProfile? profile,
  ) {
    return profileState.when(
      loading: () => const SizedBox(height: 48),
      error: (error, _) => Text('Could not load profile: $error'),
      data: (user) => Row(
        children: [
          ProfileAvatar(
            avatarBytes: user?.avatarBytes,
            initials: initialsForName(user?.fullName ?? 'Vault'),
            radius: 24,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Dashboard',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: AppColors.mutedText,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  user == null ? 'Welcome to ReceiptVault' : user.fullName,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                    fontSize: 20,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterBar(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _FilterChip(
                      label: 'This Month',
                      selected: _timeframe == _Timeframe.thisMonth,
                      onTap: () => setState(() => _timeframe = _Timeframe.thisMonth),
                    ),
                    const SizedBox(width: 6),
                    _FilterChip(
                      label: 'Last 30 Days',
                      selected: _timeframe == _Timeframe.last30Days,
                      onTap: () => setState(() => _timeframe = _Timeframe.last30Days),
                    ),
                    const SizedBox(width: 6),
                    _FilterChip(
                      label: 'All Time',
                      selected: _timeframe == _Timeframe.allTime,
                      onTap: () => setState(() => _timeframe = _Timeframe.allTime),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            _ScopePill(
              label: 'All',
              selected: _scope == _ScopeFilter.all,
              onTap: () => setState(() => _scope = _ScopeFilter.all),
            ),
            const SizedBox(width: 6),
            _ScopePill(
              label: 'Personal',
              selected: _scope == _ScopeFilter.personal,
              onTap: () => setState(() => _scope = _ScopeFilter.personal),
            ),
            const SizedBox(width: 6),
            _ScopePill(
              label: 'Business',
              selected: _scope == _ScopeFilter.business,
              onTap: () => setState(() => _scope = _ScopeFilter.business),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildKpiGrid(
    BuildContext context, {
    required double totalSpend,
    required int receiptCount,
    required double personalSpend,
    required double businessSpend,
    required double avgSpend,
    required _CategorySpend? topCategory,
    required String currencySymbol,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth > 580;
        final totalFormatted = _formatCurrency(totalSpend, currencySymbol);
        final personalFormatted = _formatCurrency(personalSpend, currencySymbol);
        final businessFormatted = _formatCurrency(businessSpend, currencySymbol);
        final avgFormatted = _formatCurrency(avgSpend, currencySymbol);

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
                'Tracked in local database',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.mutedText,
                  fontSize: 11,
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

        final avgTopCard = Container(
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
                'AVERAGE & TOP CATEGORY',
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
                        Text(
                          'Avg / Receipt',
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: AppColors.mutedText,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          avgFormatted,
                          style: AppTheme.currencyTextStyle(
                            const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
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
                        Text(
                          'Top Category',
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: AppColors.mutedText,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          topCategory?.name ?? 'None',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            color: AppColors.onPrimary,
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
          return Column(
            children: [
              totalCard,
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: splitCard),
                  const SizedBox(width: 12),
                  Expanded(child: avgTopCard),
                ],
              ),
            ],
          );
        }

        return Column(
          children: [
            totalCard,
            const SizedBox(height: 10),
            splitCard,
            const SizedBox(height: 10),
            avgTopCard,
          ],
        );
      },
    );
  }

  Widget _buildQuickActionBar(BuildContext context) {
    return Row(
      children: [
        Expanded(
          flex: 3,
          child: FilledButton.icon(
            onPressed: () => context.push('/capture'),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.onPrimary,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            icon: const Icon(Icons.camera_alt_rounded, size: 20),
            label: const Text(
              'Scan Receipt',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 2,
          child: OutlinedButton.icon(
            onPressed: () => context.go('/receipts'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.onPrimary,
              side: const BorderSide(color: AppColors.border),
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            icon: const Icon(Icons.receipt_long_rounded, size: 18),
            label: const Text(
              'Receipts',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTopCategoriesSection(
    BuildContext context, {
    required List<_CategorySpend> categories,
    required double totalSpend,
    required String currencySymbol,
  }) {
    final top4 = categories.take(4).toList();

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
                'Top Categories',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: AppColors.onPrimary,
                ),
              ),
              if (categories.length > 4)
                Text(
                  '${categories.length} total',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: AppColors.mutedText,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          if (top4.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'No category breakdown available for selected filter.',
                style: TextStyle(color: AppColors.mutedText, fontSize: 12),
              ),
            )
          else
            for (final cat in top4) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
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
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                        Text(
                          '${_formatCurrency(cat.amount, currencySymbol)} (${(cat.percentage * 100).toStringAsFixed(0)}%)',
                          style: AppTheme.currencyTextStyle(
                            const TextStyle(
                              fontWeight: FontWeight.w700,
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
    );
  }

  Widget _buildRecentReceiptsSection(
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
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Recent Receipts',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: AppColors.onPrimary,
                ),
              ),
              TextButton(
                onPressed: () => context.go('/receipts'),
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('See All ›'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (receipts.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Column(
                  children: [
                    const Icon(
                      Icons.receipt_long_outlined,
                      size: 38,
                      color: AppColors.mutedText,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'No receipts found for this period.',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: AppColors.onPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Scan a receipt to start tracking.',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.mutedText,
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: () => context.push('/capture'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: AppColors.onPrimary,
                      ),
                      icon: const Icon(Icons.camera_alt_rounded, size: 16),
                      label: const Text('Scan Receipt'),
                    ),
                  ],
                ),
              ),
            )
          else
            Column(
              children: [
                for (var i = 0; i < receipts.length; i++) ...[
                  if (i > 0) const Divider(height: 1, color: AppColors.border),
                  InkWell(
                    onTap: () =>
                        context.push('/receipts/${receipts[i].receipt.id}'),
                    borderRadius: BorderRadius.circular(10),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 10,
                        horizontal: 4,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: AppColors.softGoldSurface,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: const Color(0xFFFDE68A),
                              ),
                            ),
                            alignment: Alignment.center,
                            child: const Icon(
                              Icons.storefront_rounded,
                              size: 20,
                              color: AppColors.darkGoldText,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  receipts[i].receipt.merchantName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                    color: AppColors.onPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _formatCurrency(
                                    receipts[i].receipt.total,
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
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              _ExpensePill(
                                isBusiness:
                                    receipts[i].receipt.expenseType ==
                                    'business',
                              ),
                              const SizedBox(height: 4),
                              Text(
                                DateFormat('MMM d, yyyy').format(
                                  receipts[i].receipt.receiptDate,
                                ),
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppColors.mutedText,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }

  List<ReceiptWithDetails> _filterReceipts(
    List<ReceiptWithDetails> receipts,
    _Timeframe timeframe,
    _ScopeFilter scope,
  ) {
    final now = DateTime.now();
    return receipts.where((r) {
      final receipt = r.receipt;
      if (scope == _ScopeFilter.personal && receipt.expenseType != 'personal') {
        return false;
      }
      if (scope == _ScopeFilter.business && receipt.expenseType != 'business') {
        return false;
      }

      if (timeframe == _Timeframe.thisMonth) {
        if (receipt.receiptDate.year != now.year ||
            receipt.receiptDate.month != now.month) {
          return false;
        }
      } else if (timeframe == _Timeframe.last30Days) {
        final cutoff = now.subtract(const Duration(days: 30));
        if (receipt.receiptDate.isBefore(cutoff)) {
          return false;
        }
      }
      return true;
    }).toList();
  }

  List<_CategorySpend> _calculateCategories(
    List<ReceiptWithDetails> receipts,
  ) {
    final totals = <String, double>{};
    double grandTotal = 0;

    for (final r in receipts) {
      if (r.items.isEmpty) {
        totals['Uncategorized'] =
            (totals['Uncategorized'] ?? 0) + r.receipt.total;
        grandTotal += r.receipt.total;
      } else {
        for (final item in r.items) {
          final name = item.categoryName.trim().isEmpty
              ? 'Uncategorized'
              : item.categoryName.trim();
          totals[name] = (totals[name] ?? 0) + item.lineTotal;
          grandTotal += item.lineTotal;
        }
      }
    }

    if (grandTotal <= 0) return const [];

    final list = totals.entries.map((entry) {
      return _CategorySpend(
        name: entry.key,
        amount: entry.value,
        percentage: entry.value / grandTotal,
        color: _getCategoryColor(entry.key),
      );
    }).toList();

    list.sort((a, b) => b.amount.compareTo(a.amount));
    return list;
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
}

class _CategorySpend {
  const _CategorySpend({
    required this.name,
    required this.amount,
    required this.percentage,
    required this.color,
  });

  final String name;
  final double amount;
  final double percentage;
  final Color color;
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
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

class _ExpensePill extends StatelessWidget {
  const _ExpensePill({required this.isBusiness});

  final bool isBusiness;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: isBusiness
            ? AppColors.primaryContainer
            : const Color(0xFFF3F4F6),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        isBusiness ? 'Business' : 'Personal',
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: isBusiness ? AppColors.darkGoldText : AppColors.mutedText,
        ),
      ),
    );
  }
}

class _HouseholdSummary extends ConsumerWidget {
  const _HouseholdSummary({
    required this.groupId,
    required this.name,
    required this.linkedProfile,
  });

  final String groupId;
  final String name;
  final UserProfile? linkedProfile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final members = ref.watch(familyMembersProvider(groupId));

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: members.when(
          loading: () => const SizedBox(height: 32),
          error: (error, stackTrace) => Text('Could not load members: $error'),
          data: (familyMembers) {
            final activeCount = familyMembers
                .where((member) => member.status == 'active')
                .length;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Icon(
                      Icons.groups_rounded,
                      color: AppColors.darkGoldText,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '$activeCount active family members',
                        style: Theme.of(context).textTheme.bodyLarge
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
                if (familyMembers.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final member in familyMembers.where(
                          (member) => member.status == 'active',
                        ))
                          SizedBox(
                            width: 68,
                            child: Column(
                              children: [
                                ProfileAvatar(
                                  avatarBytes: resolveMemberAvatar(
                                    member,
                                    linkedProfile,
                                  ),
                                  initials: initialsForName(member.name),
                                  radius: 18,
                                  backgroundColor: AppColors.primaryContainer,
                                  textColor: AppColors.darkGoldText,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  member.name.split(' ').first,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.labelSmall,
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () => context.go('/family'),
                    icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                    label: const Text('Manage family'),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.title, required this.message});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(message),
          ],
        ),
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) =>
      _InfoCard(title: 'Could not load household', message: error.toString());
}

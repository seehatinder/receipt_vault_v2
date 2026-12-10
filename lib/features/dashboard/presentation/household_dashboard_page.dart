import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:receipt_vault_v2/app/profile_avatar.dart';
import 'package:receipt_vault_v2/app/theme.dart';
import 'package:receipt_vault_v2/data/database/app_database.dart';
import 'package:receipt_vault_v2/data/providers.dart';

class HouseholdDashboardPage extends ConsumerWidget {
  const HouseholdDashboardPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(userProfileProvider);
    final group = ref.watch(familyGroupProvider);

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        profile.when(
          loading: () => const LinearProgressIndicator(),
          error: (error, stackTrace) => Text('Could not load profile: $error'),
          data: (user) => user == null
              ? const Text('Create a profile to get started.')
              : Row(
                  children: [
                    ProfileAvatar(
                      avatarBytes: user.avatarBytes,
                      initials: initialsForName(user.fullName),
                      radius: 26,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Welcome back,',
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(color: AppColors.mutedText),
                          ),
                          Text(
                            user.fullName,
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
        ),
        const SizedBox(height: 24),
        group.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, stackTrace) => _ErrorCard(error: error),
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
              linkedProfile: profile.valueOrNull,
            );
          },
        ),
      ],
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
        padding: const EdgeInsets.all(20),
        child: members.when(
          loading: () => const LinearProgressIndicator(),
          error: (error, stackTrace) => Text('Could not load members: $error'),
          data: (familyMembers) {
            final activeCount = familyMembers
                .where((member) => member.status == 'active')
                .length;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 12),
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
                const SizedBox(height: 8),
                Text(
                  'Member count updates automatically from your local vault.',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: AppColors.mutedText),
                ),
                if (familyMembers.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final member in familyMembers.where(
                          (member) => member.status == 'active',
                        ))
                          SizedBox(
                            width: 72,
                            child: Column(
                              children: [
                                ProfileAvatar(
                                  avatarBytes: resolveMemberAvatar(
                                    member,
                                    linkedProfile,
                                  ),
                                  initials: initialsForName(member.name),
                                  radius: 20,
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
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () => context.go('/family'),
                    icon: const Icon(Icons.arrow_forward_rounded),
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
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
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

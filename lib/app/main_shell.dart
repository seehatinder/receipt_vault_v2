import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:receipt_vault_v2/app/profile_avatar.dart';
import 'package:receipt_vault_v2/app/theme.dart';
import 'package:receipt_vault_v2/data/providers.dart';
import 'package:receipt_vault_v2/features/settings/presentation/settings_drawer.dart';

class MainShell extends ConsumerWidget {
  const MainShell({required this.navigationShell, super.key});

  final StatefulNavigationShell navigationShell;

  static const _titles = ['Dashboard', 'Receipts', 'Family', 'Reports'];

  void _goToBranch(int index) {
    navigationShell.goBranch(
      index,
      initialLocation: index == navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isAddingFamilyMember = GoRouterState.of(context).uri.path
        .startsWith('/family/add-member/');
    final title = isAddingFamilyMember
        ? 'Add family member'
        : _titles[navigationShell.currentIndex];
    final profileState = ref.watch(userProfileProvider);
    final profile = profileState.valueOrNull;

    return Scaffold(
      appBar: AppBar(
        leading: isAddingFamilyMember
            ? IconButton(
                tooltip: 'Back',
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () => context.go('/family'),
              )
            : Builder(
                builder: (context) => IconButton(
                  tooltip: 'Open settings',
                  icon: const Icon(Icons.menu_rounded),
                  onPressed: () => Scaffold.of(context).openDrawer(),
                ),
              ),
        title: Text(title),
        actions: isAddingFamilyMember
            ? null
            : [
                IconButton(
                  tooltip: 'Share or export',
                  onPressed: () {
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        const SnackBar(content: Text('Export is coming soon.')),
                      );
                  },
                  icon: const Icon(Icons.ios_share_rounded),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 16),
                  child: IconButton(
                    tooltip: profileState.hasError
                        ? 'Profile unavailable: ${profileState.error}'
                        : 'Open profile',
                    onPressed: () => context.push('/profile'),
                    icon: ProfileAvatar(
                      avatarBytes: profile?.avatarBytes,
                      initials: initialsForName(profile?.fullName ?? ''),
                      radius: 20,
                    ),
                  ),
                ),
              ],
      ),
      drawer: isAddingFamilyMember ? null : const SettingsDrawer(),
      drawerEnableOpenDragGesture: true,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: SizedBox.expand(child: navigationShell),
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      floatingActionButton: isAddingFamilyMember
          ? null
          : FloatingActionButton(
              tooltip: 'Capture receipt',
              onPressed: () => context.go('/capture'),
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.onPrimary,
              shape: const CircleBorder(
                side: BorderSide(color: Colors.white, width: 3),
              ),
              child: const Icon(Icons.camera_alt_rounded),
            ),
      bottomNavigationBar: isAddingFamilyMember
          ? null
          : _BottomNavigation(
              currentIndex: navigationShell.currentIndex,
              onTap: _goToBranch,
            ),
    );
  }
}

class _BottomNavigation extends StatelessWidget {
  const _BottomNavigation({required this.currentIndex, required this.onTap});

  final int currentIndex;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return BottomAppBar(
      color: AppColors.card,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      height: 78,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          _NavigationItem(
            label: 'Dashboard',
            icon: Icons.dashboard_rounded,
            selected: currentIndex == 0,
            onTap: () => onTap(0),
          ),
          _NavigationItem(
            label: 'Receipts',
            icon: Icons.receipt_long_rounded,
            selected: currentIndex == 1,
            onTap: () => onTap(1),
          ),
          const Expanded(child: SizedBox()),
          _NavigationItem(
            label: 'Family',
            icon: Icons.groups_rounded,
            selected: currentIndex == 2,
            onTap: () => onTap(2),
          ),
          _NavigationItem(
            label: 'Reports',
            icon: Icons.bar_chart_rounded,
            selected: currentIndex == 3,
            onTap: () => onTap(3),
          ),
        ],
      ),
    );
  }
}

class _NavigationItem extends StatelessWidget {
  const _NavigationItem({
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
    final activeColor = selected ? AppColors.onPrimary : AppColors.mutedText;

    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: SizedBox(
            height: 68,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? AppColors.primaryContainer
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Icon(icon, size: 22, color: activeColor),
                ),
                const SizedBox(height: 3),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: activeColor,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

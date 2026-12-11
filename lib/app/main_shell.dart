import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:receipt_vault_v2/app/profile_avatar.dart';
import 'package:receipt_vault_v2/app/theme.dart';
import 'package:receipt_vault_v2/data/providers.dart';
import 'package:receipt_vault_v2/features/settings/presentation/settings_drawer.dart';

class MainShell extends ConsumerStatefulWidget {
  const MainShell({required this.navigationShell, super.key});

  static final familyNavigatorKey = GlobalKey<NavigatorState>();

  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell> {
  bool _drawerOpen = false;
  static const _titles = ['Dashboard', 'Receipts', 'Family', 'Reports'];

  void _goToBranch(int index) {
    widget.navigationShell.goBranch(
      index,
      initialLocation: index == widget.navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<void>>(purgeExpiredDeletedReceiptsProvider, (
      previous,
      next,
    ) {
      if (next.hasError) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not clear expired receipts: ${next.error}'),
          ),
        );
      }
    });
    ref.watch(purgeExpiredDeletedReceiptsProvider);
    final isAddingFamilyMember = GoRouterState.of(context).uri.path
        .startsWith('/family/add-member/');
    final profileState = ref.watch(userProfileProvider);
    final profile = profileState.valueOrNull;

    final shell = widget.navigationShell;
    final canPopInnerNavigator =
        GoRouter.of(context).canPop() ||
        (shell.currentIndex == 2 &&
            MainShell.familyNavigatorKey.currentState?.canPop() == true) ||
        _drawerOpen;
    final canPop = shell.currentIndex == 0 || canPopInnerNavigator;
    return PopScope<Object?>(
      canPop: canPop,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (shell.currentIndex == 2 &&
            MainShell.familyNavigatorKey.currentState?.canPop() == true) {
          MainShell.familyNavigatorKey.currentState!.pop();
        } else if (canPopInnerNavigator && !_drawerOpen) {
          context.pop();
        } else if (shell.currentIndex != 0) {
          shell.goBranch(0, initialLocation: true);
        }
      },
      child: Scaffold(
        onDrawerChanged: (isOpened) {
          if (_drawerOpen != isOpened && mounted) {
            setState(() => _drawerOpen = isOpened);
          }
        },
        appBar: isAddingFamilyMember
            ? null
            : AppBar(
                leading: Builder(
                  builder: (context) => IconButton(
                    tooltip: 'Open settings',
                    icon: const Icon(Icons.menu_rounded),
                    onPressed: () => Scaffold.of(context).openDrawer(),
                  ),
                ),
                title: Text(_titles[shell.currentIndex]),
                actions: [
                  IconButton(
                    tooltip: 'Share or export',
                    onPressed: () {
                      ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          const SnackBar(
                            content: Text('Export is coming soon.'),
                          ),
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
            child: SizedBox.expand(child: shell),
          ),
        ),
        bottomNavigationBar: isAddingFamilyMember
            ? null
            : _BottomNavigation(
                currentIndex: shell.currentIndex,
                onTap: _goToBranch,
                onCapture: () => context.push('/capture'),
              ),
      ),
    );
  }
}

class _BottomNavigation extends StatelessWidget {
  const _BottomNavigation({
    required this.currentIndex,
    required this.onTap,
    required this.onCapture,
  });

  final int currentIndex;
  final ValueChanged<int> onTap;
  final VoidCallback onCapture;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: SizedBox(
      height: 86,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 64,
            child: BottomAppBar(
              color: AppColors.card,
              surfaceTintColor: Colors.transparent,
              elevation: 8,
              height: 70,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: _NavigationItem(
                      label: 'Dashboard',
                      icon: Icons.dashboard_rounded,
                      selected: currentIndex == 0,
                      onTap: () => onTap(0),
                    ),
                  ),
                  Expanded(
                    child: _NavigationItem(
                      label: 'Receipts',
                      icon: Icons.receipt_long_rounded,
                      selected: currentIndex == 1,
                      onTap: () => onTap(1),
                    ),
                  ),
                  const SizedBox(width: 76),
                  Expanded(
                    child: _NavigationItem(
                      label: 'Family',
                      icon: Icons.groups_rounded,
                      selected: currentIndex == 2,
                      onTap: () => onTap(2),
                    ),
                  ),
                  Expanded(
                    child: _NavigationItem(
                      label: 'Reports',
                      icon: Icons.bar_chart_rounded,
                      selected: currentIndex == 3,
                      onTap: () => onTap(3),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            bottom: 4,
            left: 0,
            right: 0,
            height: 80,
            child: Center(child: _CaptureNavigationButton(onTap: onCapture)),
          ),
        ],
      ),
    ),
  );
}

class _CaptureNavigationButton extends StatelessWidget {
  const _CaptureNavigationButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Capture',
    child: Container(
      width: 74,
      height: 74,
      decoration: BoxDecoration(
        color: AppColors.primary,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 3.5),
        boxShadow: const [
          BoxShadow(
            color: Color(0x26000000),
            blurRadius: 8,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: const Center(
            child: Icon(
              Icons.camera_alt_rounded,
              size: 34,
              color: AppColors.onPrimary,
            ),
          ),
        ),
      ),
    ),
  );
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

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: SizedBox(
          key: ValueKey('navigation-item-$label'),
          height: 64,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 52,
                height: 34,
                decoration: BoxDecoration(
                  color: selected
                      ? AppColors.primaryContainer
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: 24, color: activeColor),
              ),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: activeColor,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

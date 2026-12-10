import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:receipt_vault_v2/app/main_shell.dart';
import 'package:receipt_vault_v2/features/dashboard/presentation/household_dashboard_page.dart';
import 'package:receipt_vault_v2/features/family/presentation/family_group_page.dart';
import 'package:receipt_vault_v2/features/profile/presentation/edit_profile_page.dart';
import 'package:receipt_vault_v2/features/splash/presentation/splash_page.dart';

final GoRouter appRouter = GoRouter(
  initialLocation: '/',
  routes: [
    GoRoute(path: '/', builder: (context, state) => const SplashPage()),
    StatefulShellRoute.indexedStack(
      builder: (context, state, navigationShell) =>
          MainShell(navigationShell: navigationShell),
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/dashboard',
              builder: (context, state) => const HouseholdDashboardPage(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/receipts',
              builder: (context, state) =>
                  const _TabPlaceholderPage(title: 'Receipts'),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/family',
              builder: (context, state) => const FamilyGroupPage(),
              routes: [
                GoRoute(
                  path: 'add-member/:groupId',
                  builder: (context, state) => AddFamilyMemberPage(
                    groupId: state.pathParameters['groupId']!,
                  ),
                ),
              ],
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/reports',
              builder: (context, state) =>
                  const _TabPlaceholderPage(title: 'Reports'),
            ),
          ],
        ),
      ],
    ),
    GoRoute(
      path: '/capture',
      builder: (context, state) => const _PlaceholderPage(title: 'Capture'),
    ),
    GoRoute(
      path: '/profile',
      builder: (context, state) => const EditProfilePage(),
    ),
  ],
);

class _TabPlaceholderPage extends StatelessWidget {
  const _TabPlaceholderPage({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(
        '$title coming soon',
        style: Theme.of(context).textTheme.titleMedium,
      ),
    );
  }
}

class _PlaceholderPage extends StatelessWidget {
  const _PlaceholderPage({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Center(
        child: Text(
          '$title coming soon',
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
    );
  }
}

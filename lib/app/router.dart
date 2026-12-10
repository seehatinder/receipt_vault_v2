import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:receipt_vault_v2/features/splash/presentation/splash_page.dart';

final GoRouter appRouter = GoRouter(
  initialLocation: '/',
  routes: [
    GoRoute(
      path: '/',
      builder: (context, state) => const SplashPage(),
    ),
    GoRoute(
      path: '/dashboard',
      builder: (context, state) => const _PlaceholderPage(title: 'Dashboard'),
    ),
    GoRoute(
      path: '/receipts',
      builder: (context, state) => const _PlaceholderPage(title: 'Receipts'),
    ),
    GoRoute(
      path: '/analytics',
      builder: (context, state) => const _PlaceholderPage(title: 'Analytics'),
    ),
    GoRoute(
      path: '/settings',
      builder: (context, state) => const _PlaceholderPage(title: 'Settings'),
    ),
  ],
);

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

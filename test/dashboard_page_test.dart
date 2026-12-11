import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_vault_v2/data/database/app_database.dart';
import 'package:receipt_vault_v2/data/providers.dart';
import 'package:receipt_vault_v2/features/dashboard/presentation/household_dashboard_page.dart';

import 'support/test_data.dart';

void main() {
  testWidgets('Dashboard renders KPI cards, quick actions, categories and recent receipts', (
    tester,
  ) async {
    final database = AppDatabase(executor: NativeDatabase.memory());
    await seedTestData(database);
    addTearDown(() async {
      await database.close();
    });

    final container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(database)],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: HouseholdDashboardPage()),
        ),
      ),
    );

    await tester.pump();

    // 1. Check Header and Filters
    expect(find.text('Dashboard'), findsOneWidget);
    expect(find.text('Alex Jordan'), findsOneWidget);
    expect(find.text('This Month'), findsOneWidget);
    expect(find.text('Last 30 Days'), findsOneWidget);
    expect(find.text('All Time'), findsOneWidget);

    // 2. Check KPI Card Labels
    expect(find.text('TOTAL SPEND'), findsOneWidget);
    expect(find.text('PERSONAL vs. BUSINESS'), findsOneWidget);
    expect(find.text('AVERAGE & TOP CATEGORY'), findsOneWidget);

    // 3. Check Quick Action Buttons
    expect(find.text('Scan Receipt'), findsOneWidget);
    expect(find.text('Receipts'), findsOneWidget);

    // 4. Check Top Categories & Recent Receipts
    expect(find.text('Top Categories', skipOffstage: false), findsOneWidget);
    expect(find.text('Recent Receipts', skipOffstage: false), findsOneWidget);
  });
}

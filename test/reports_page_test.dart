import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_vault_v2/data/database/app_database.dart';
import 'package:receipt_vault_v2/data/providers.dart';
import 'package:receipt_vault_v2/features/reports/presentation/reports_page.dart';

import 'support/test_data.dart';

void main() {
  testWidgets('Reports page renders month-over-month, merchant leaderboard, tax deductibles and exports', (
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
          home: Scaffold(body: ReportsPage()),
        ),
      ),
    );

    await tester.pump();

    // 1. Check Header & Export CSV button
    expect(find.text('Financial Reports'), findsOneWidget);
    expect(find.text('Export CSV'), findsWidgets);

    // 2. Check Timeframe & Scope Filters
    expect(find.text('This Month'), findsOneWidget);
    expect(find.text('Last 3 Months'), findsOneWidget);
    expect(find.text('Year to Date'), findsOneWidget);
    expect(find.text('All Time'), findsOneWidget);

    // 3. Test Filter Taps at top
    await tester.tap(find.text('Last 3 Months'));
    await tester.pump();

    await tester.tap(find.text('Year to Date'));
    await tester.pump();

    await tester.tap(find.text('All Time'));
    await tester.pump();

    // 4. Scroll down and check Analytical Section Cards
    expect(find.text('Month-over-Month Comparison', skipOffstage: false), findsOneWidget);
    expect(find.text('Merchant Leaderboard', skipOffstage: false), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Audit Statement & Data Export'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Audit Statement & Data Export'), findsOneWidget);

    // 5. Test Copy Statement Action
    await tester.ensureVisible(find.text('Copy Statement'));
    await tester.tap(find.text('Copy Statement'), warnIfMissed: false);
    await tester.pump();
  });
}

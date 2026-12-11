import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_vault_v2/data/database/app_database.dart';
import 'package:receipt_vault_v2/data/providers.dart';
import 'package:receipt_vault_v2/features/reports/presentation/reports_page.dart';

import 'support/test_data.dart';

void main() {
  testWidgets('Reports page renders executive summary, filters, category breakdown and CSV export', (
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
    expect(find.text('Spending Reports'), findsOneWidget);
    expect(find.text('Export CSV'), findsOneWidget);

    // 2. Check Timeframe & Scope Filters
    expect(find.text('This Month'), findsOneWidget);
    expect(find.text('Last 3 Months'), findsOneWidget);
    expect(find.text('Year to Date'), findsOneWidget);
    expect(find.text('All Time'), findsOneWidget);

    // 3. Check Executive Summary
    expect(find.text('TOTAL SPEND'), findsOneWidget);
    expect(find.text('PERSONAL vs. BUSINESS'), findsOneWidget);

    // 4. Check Section Cards
    expect(find.text('Spending by Category', skipOffstage: false), findsOneWidget);
    expect(find.text('Top Merchants', skipOffstage: false), findsOneWidget);
    expect(find.text('Monthly Spend Breakdown', skipOffstage: false), findsOneWidget);

    // 5. Test Filter Taps
    await tester.tap(find.text('Last 3 Months'));
    await tester.pump();

    await tester.tap(find.text('Year to Date'));
    await tester.pump();

    await tester.tap(find.text('All Time'));
    await tester.pump();

    // 6. Test Export CSV Button
    await tester.tap(find.text('Export CSV'));
    await tester.pump();
  });
}

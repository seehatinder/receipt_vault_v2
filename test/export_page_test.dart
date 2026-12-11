import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_vault_v2/data/database/app_database.dart';
import 'package:receipt_vault_v2/data/providers.dart';
import 'package:receipt_vault_v2/features/export/presentation/export_page.dart';

import 'support/test_data.dart';

void main() {
  testWidgets('Export page renders filters, format toggle, live preview, and share buttons', (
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
          home: Scaffold(body: ExportPage()),
        ),
      ),
    );

    await tester.pump();

    // 1. Check Title & Filter Options
    expect(find.text('Export & Share'), findsOneWidget);
    expect(find.text('This Month'), findsOneWidget);
    expect(find.text('Last 30 Days'), findsOneWidget);
    expect(find.text('Last 3 Months'), findsOneWidget);
    expect(find.text('Year to Date'), findsOneWidget);
    expect(find.text('All Time'), findsOneWidget);

    // 2. Check Format Toggle & Options
    expect(find.text('Summary Text'), findsOneWidget);
    expect(find.text('Detailed CSV'), findsOneWidget);
    expect(find.text('Tax Breakdown'), findsOneWidget);
    expect(find.text('Itemized Details'), findsOneWidget);

    // 3. Check Live Preview & Share Buttons
    expect(find.text('LIVE PREVIEW'), findsOneWidget);
    expect(find.text('Email', skipOffstage: false), findsOneWidget);
    expect(find.text('Text / SMS', skipOffstage: false), findsOneWidget);
    expect(find.text('WhatsApp', skipOffstage: false), findsOneWidget);
    expect(find.text('Copy Text', skipOffstage: false), findsOneWidget);
    expect(find.text('Share File', skipOffstage: false), findsOneWidget);

    // 4. Test Toggling Format to Detailed CSV
    await tester.tap(find.text('Detailed CSV'));
    await tester.pump();

    // 5. Test Toggling Filters
    await tester.tap(find.text('All Time'), warnIfMissed: false);
    await tester.pump();

    // 6. Test Tapping Copy Text
    await tester.tap(find.text('Copy Text', skipOffstage: false), warnIfMissed: false);
    await tester.pump();
  });
}

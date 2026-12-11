import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_vault_v2/data/database/app_database.dart';
import 'package:receipt_vault_v2/data/providers.dart';
import 'package:receipt_vault_v2/features/export/presentation/export_page.dart';

import 'support/test_data.dart';

void main() {
  testWidgets('Export page renders ZIP, CSV, JSON format options, save action, and import card', (
    tester,
  ) async {
    final database = AppDatabase(executor: NativeDatabase.memory());
    await seedTestData(database);

    await database.into(database.receipts).insert(
      ReceiptsCompanion.insert(
        id: 'test-receipt-1',
        merchantName: 'Metro Grocery',
        receiptDate: DateTime.now(),
        subtotal: 50.0,
        tax: 6.5,
        total: 56.5,
        sourceType: 'camera',
        expenseType: 'personal',
        uploadedByUserId: 'test-user',
        uploadedByName: 'Alex Jordan',
        rawOcrText: 'METRO GROCERY TOTAL 56.50',
      ),
    );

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
    expect(find.text('Export & Import'), findsOneWidget);
    expect(find.text('This Month'), findsOneWidget);
    expect(find.text('Last 30 Days'), findsOneWidget);
    expect(find.text('Last 3 Months'), findsOneWidget);
    expect(find.text('Year to Date'), findsOneWidget);
    expect(find.text('All Time'), findsOneWidget);

    // 2. Check Custom From & To Date buttons
    expect(find.text('From Date'), findsOneWidget);
    expect(find.text('To Date'), findsOneWidget);

    // 3. Check Format Option Tiles (ZIP, CSV & JSON)
    expect(find.text('ZIP Archive (.zip)'), findsOneWidget);
    expect(find.text('CSV (.csv)'), findsOneWidget);
    expect(find.text('JSON (.json)'), findsOneWidget);
    expect(find.text('Include Full-Resolution Receipt Images in ZIP'), findsOneWidget);

    // 4. Check Save Action & Import Card
    expect(find.text('Choose Save Location & Export', skipOffstage: false), findsOneWidget);
    expect(find.text('Select ZIP / JSON File to Import', skipOffstage: false), findsOneWidget);

    // 5. Test Toggling Format to CSV
    await tester.tap(find.text('CSV (.csv)'));
    await tester.pump();

    // 6. Test Toggling Format to JSON
    await tester.tap(find.text('JSON (.json)'));
    await tester.pump();

    // 7. Test Toggling Format to ZIP
    await tester.tap(find.text('ZIP Archive (.zip)'));
    await tester.pump();
  });
}

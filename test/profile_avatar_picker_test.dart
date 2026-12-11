import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_vault_v2/app/theme.dart';
import 'package:receipt_vault_v2/data/database/app_database.dart';
import 'package:receipt_vault_v2/data/providers.dart';
import 'package:receipt_vault_v2/features/profile/presentation/edit_profile_page.dart';

import 'support/test_data.dart';

void main() {
  testWidgets('Profile photo picker presents Take a Selfie and Choose Image options', (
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
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: EditProfilePage()),
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // Tap the profile photo camera icon button
    final cameraButton = find.byTooltip('Choose profile photo');
    expect(cameraButton, findsOneWidget);
    await tester.tap(cameraButton);
    await tester.pumpAndSettle();

    // Verify modal bottom sheet presents both Take a Selfie and Choose Image options
    expect(find.text('Change Profile Photo'), findsOneWidget);
    expect(find.text('Take a Selfie'), findsOneWidget);
    expect(find.text('Choose Image'), findsOneWidget);
  });
}

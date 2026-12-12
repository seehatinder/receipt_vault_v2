// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:receipt_vault_v2/data/database/app_database.dart';
import 'package:receipt_vault_v2/data/providers.dart';
import 'package:receipt_vault_v2/domain/models/family_role.dart';
import 'package:receipt_vault_v2/main.dart';

import 'support/test_data.dart';

void main() {
  testWidgets('profile and family changes persist and update the app', (
    tester,
  ) async {
    final database = AppDatabase(executor: NativeDatabase.memory());
    await seedTestData(database);
    addTearDown(database.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(database)],
        child: const ReceiptVaultApp(),
      ),
    );

    // Skip the splash screen logic test checks to ensure we get to Dashboard
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    // Now skip the create profile step
    final skipButton = find.text('Skip for now');
    if (skipButton.evaluate().isNotEmpty) {
      await tester.tap(skipButton);
      await tester.pumpAndSettle();
    }

    await tester.scrollUntilVisible(
      find.text('4 active family members'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('4 active family members', skipOffstage: false), findsOneWidget);
    final captureButton = find.bySemanticsLabel('Capture');
    final captureBounds = tester.getRect(captureButton);
    final navigationBarBounds = tester.getRect(find.byType(BottomAppBar));
    expect(captureBounds.width, 74);
    expect(captureBounds.height, 74);
    expect(captureBounds.bottom, closeTo(navigationBarBounds.bottom, 10));
    expect(navigationBarBounds.top - captureBounds.top, closeTo(17, 1));
    for (final label in ['Dashboard', 'Receipts', 'Family', 'Export']) {
      expect(
        tester.getRect(find.byKey(ValueKey('navigation-item-$label'))).bottom,
        closeTo(captureBounds.bottom, 10),
      );
    }
    final captureIcon = tester.widget<Icon>(
      find.descendant(
        of: find.bySemanticsLabel('Capture'),
        matching: find.byIcon(Icons.camera_alt_rounded),
      ),
    );
    expect(captureIcon.size, 34);

    await tester.tap(find.byTooltip('Open profile'));
    await tester.pumpAndSettle();

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Casey Smith');
    await tester.enterText(fields.at(1), 'casey@example.com');
    await tester.enterText(fields.at(2), 'Casey Home');
    await tester.enterText(fields.at(3), '2500');
    await tester.drag(find.byType(ListView), const Offset(0, -700));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save Profile Changes'));
    await tester.pumpAndSettle();

    expect(find.text('Profile saved to local vault'), findsOneWidget);
    expect(find.text('CS'), findsWidgets);

    await tester.tap(find.byTooltip('Open settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit Profile  ›'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('4 active family members', skipOffstage: false), findsOneWidget);
    expect(find.text('Family members'), findsNothing);

    await tester.tap(find.byTooltip('Open settings'));
    await tester.pumpAndSettle();
    expect(find.text('Casey Smith'), findsOneWidget);
    expect(find.text('Offline SQLite Storage'), findsOneWidget);
    await tester.drag(
      find.descendant(
        of: find.byType(Drawer),
        matching: find.byType(ListView),
      ),
      const Offset(0, -300),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(Drawer),
        matching: find.text('Family Group'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Smith Family'), findsOneWidget);
    expect(find.text('Family members'), findsOneWidget);
    expect(
      find.text('4 active members · Invite code ABCD1234'),
      findsOneWidget,
    );
    expect(find.textContaining('Casey Smith'), findsOneWidget);
    expect(find.text('casey@example.com'), findsOneWidget);

    await tester.tap(find.byTooltip('Open settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit Profile  ›'));
    await tester.pumpAndSettle();
    expect(find.text('Edit Profile'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('4 active family members', skipOffstage: false), findsOneWidget);
    expect(find.text('Family members'), findsNothing);
    expect(find.text('Smith Family'), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(BottomAppBar),
        matching: find.text('Dashboard'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Smith Family'), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(BottomAppBar),
        matching: find.text('Family'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('+ Add Member'));
    await tester.pumpAndSettle();

    expect(find.text('Add Family Member'), findsOneWidget);
    expect(find.byType(BottomAppBar), findsNothing);
    expect(find.byTooltip('Capture receipt'), findsNothing);
    expect(find.byTooltip('Close'), findsOneWidget);
    expect(find.byIcon(Icons.photo_camera_rounded), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Family members'), findsOneWidget);
    expect(find.byType(BottomAppBar), findsOneWidget);

    await tester.tap(find.text('+ Add Member'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'Robin Jordan');
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'robin@example.com',
    );
    await tester.drag(find.byType(ListView).last, const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add Member'));
    await tester.pumpAndSettle();

    expect(find.text('Robin Jordan added to Smith Family'), findsOneWidget);
    expect((await database.select(database.familyMembers).get()).length, 5);
    await tester.drag(find.byType(ListView), const Offset(0, -700));
    await tester.pumpAndSettle();
    expect(find.text('Robin Jordan'), findsOneWidget);

    final robinCard = find.ancestor(
      of: find.text('Robin Jordan'),
      matching: find.byType(Card),
    );
    await tester.tap(
      find.descendant(
        of: robinCard.first,
        matching: find.byType(DropdownButton<FamilyRole>),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Child').last);
    await tester.pumpAndSettle();
    final robin = await (database.select(
      database.familyMembers,
    )..where((member) => member.name.equals('Robin Jordan'))).getSingle();
    expect(robin.role, FamilyRole.child.name);

    await tester.tap(find.byTooltip('Remove Morgan Jordan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(
      await (database.select(database.familyMembers)
            ..where((member) => member.name.equals('Morgan Jordan')))
          .getSingleOrNull(),
      isNull,
    );

    await tester.tap(
      find.descendant(
        of: find.byType(BottomAppBar),
        matching: find.text('Dashboard'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('4 active family members', skipOffstage: false), findsOneWidget);

    final savedProfile = await database
        .select(database.userProfiles)
        .getSingle();
    expect(savedProfile.fullName, 'Casey Smith');
    expect(savedProfile.businessName, 'Casey Home');
    expect(savedProfile.monthlyBudget, 2500);
    expect(
      (await database.select(database.familyGroups).getSingle()).name,
      'Smith Family',
    );
    final savedFamilyOwner = await (database.select(
      database.familyMembers,
    )..where((member) => member.userId.equals(savedProfile.id))).getSingle();
    expect(savedFamilyOwner.name, savedProfile.fullName);
    expect(savedFamilyOwner.email, savedProfile.email);

    expect(
      (await database.customSelect('PRAGMA foreign_keys').getSingle())
          .data['foreign_keys'],
      1,
    );
    expect(
      (await database
              .customSelect(
                "SELECT sql FROM sqlite_master WHERE name = 'family_members'",
              )
              .getSingle())
          .data['sql'],
      allOf(
        contains('REFERENCES family_groups'),
        contains('ON DELETE CASCADE'),
      ),
    );
    await database.delete(database.familyGroups).go();
    expect(await database.select(database.familyMembers).get(), isEmpty);

    // Fake past onboarding by setting the hasCompletedProfileSetup to true directly
    await database.into(database.appSettings).insertOnConflictUpdate(
      const AppSettingsCompanion(hasCompletedProfileSetup: Value(true)),
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}

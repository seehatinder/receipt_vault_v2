import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_vault_v2/data/database/app_database.dart';

void main() {
  test('new databases start empty', () async {
    final database = AppDatabase(executor: NativeDatabase.memory());
    addTearDown(database.close);

    expect(await database.select(database.userProfiles).get(), isEmpty);
    expect(await database.select(database.familyGroups).get(), isEmpty);
    expect(await database.select(database.familyMembers).get(), isEmpty);
    expect(database.schemaVersion, 10);
  });

  test(
    'version 5 receipt tables gain item code and stitched attachment columns',
    () async {
      final executor = NativeDatabase.memory(
        setup: (database) {
          database.execute('''
          CREATE TABLE receipts (
            id TEXT NOT NULL PRIMARY KEY
          )
        ''');
          database.execute('''
          CREATE TABLE receipt_items (
            id TEXT NOT NULL PRIMARY KEY,
            receipt_id TEXT NOT NULL,
            item_name TEXT NOT NULL,
            quantity REAL NOT NULL DEFAULT 1.0,
            unit_price REAL NOT NULL,
            line_total REAL NOT NULL,
            category_name TEXT NOT NULL,
            sort_order INTEGER NOT NULL DEFAULT 0
          )
        ''');
          database.execute('''
          CREATE TABLE receipt_attachments (
            id TEXT NOT NULL PRIMARY KEY,
            receipt_id TEXT NOT NULL,
            file_name TEXT NOT NULL,
            mime_type TEXT NOT NULL,
            segment_index INTEGER NOT NULL DEFAULT 0,
            file_bytes BLOB NOT NULL,
            created_at INTEGER NOT NULL
          )
        ''');
          database.execute('PRAGMA user_version = 5');
        },
      );
      final database = AppDatabase(executor: executor);
      addTearDown(database.close);

      final columns = await database
          .customSelect('PRAGMA table_info(receipt_items)')
          .get();
      expect(
        columns.map((row) => row.read<String>('name')),
        contains('item_code'),
      );
      final attachmentColumns = await database
          .customSelect('PRAGMA table_info(receipt_attachments)')
          .get();
      expect(
        attachmentColumns.map((row) => row.read<String>('name')),
        contains('is_stitched'),
      );
      final receiptColumns = await database
          .customSelect('PRAGMA table_info(receipts)')
          .get();
      expect(
        receiptColumns.map((row) => row.read<String>('name')),
        containsAll(['is_deleted', 'deleted_at', 'sync_status']),
      );
      expect(
        (await database.select(database.appSettings).get())
            .single
            .trashRetentionDays,
        30,
      );
    },
  );

  test('upgrade removes seeded records and preserves unrelated data', () async {
    final executor = NativeDatabase.memory(
      setup: (database) {
        database.execute('''
          CREATE TABLE user_profiles (
            id TEXT NOT NULL PRIMARY KEY,
            full_name TEXT NOT NULL,
            email TEXT NOT NULL,
            business_name TEXT NOT NULL,
            province TEXT NOT NULL,
            currency TEXT NOT NULL,
            monthly_budget REAL NOT NULL,
            avatar_bytes BLOB NULL,
            updated_at INTEGER NOT NULL
          )
        ''');
        database.execute('''
          CREATE TABLE family_groups (
            id TEXT NOT NULL PRIMARY KEY,
            name TEXT NOT NULL,
            created_by TEXT NOT NULL,
            invite_code TEXT NOT NULL UNIQUE,
            status TEXT NOT NULL,
            created_date INTEGER NOT NULL
          )
        ''');
        database.execute('''
          CREATE TABLE family_members (
            id TEXT NOT NULL PRIMARY KEY,
            family_group_id TEXT NOT NULL REFERENCES family_groups (id) ON DELETE CASCADE,
            user_id TEXT NOT NULL,
            name TEXT NOT NULL,
            email TEXT NOT NULL,
            role TEXT NOT NULL,
            status TEXT NOT NULL,
            avatar_bytes BLOB NULL,
            joined_date INTEGER NOT NULL
          )
        ''');
        database.execute('''
          INSERT INTO user_profiles VALUES (
            'profile-alex-jordan', 'Alex Jordan', 'alex@example.com',
            'Jordan Household', 'Ontario', 'CAD', 0, NULL, 0
          )
        ''');
        database.execute('''
          INSERT INTO user_profiles VALUES (
            'profile-kept', 'Kept User', 'kept@example.com',
            'Kept Home', 'Ontario', 'CAD', 0, NULL, 0
          )
        ''');
        database.execute('''
          INSERT INTO family_groups VALUES (
            'family-jordan-household', 'Jordan Household',
            'profile-alex-jordan', 'ABCD1234', 'active', 0
          )
        ''');
        database.execute('''
          INSERT INTO family_groups VALUES (
            'family-kept', 'Kept Household',
            'profile-kept', 'KEEP1234', 'active', 0
          )
        ''');
        database.execute('''
          INSERT INTO family_members VALUES (
            'member-seeded', 'family-jordan-household',
            'profile-alex-jordan', 'Alex Jordan', 'alex@example.com',
            'owner', 'active', NULL, 0
          )
        ''');
        database.execute('''
          INSERT INTO family_members VALUES (
            'member-kept', 'family-kept',
            'profile-kept', 'Kept User', 'kept@example.com',
            'owner', 'active', NULL, 0
          )
        ''');
        database.execute('PRAGMA user_version = 2');
      },
    );
    final database = AppDatabase(executor: executor);
    addTearDown(database.close);

    expect(
      await (database.select(
        database.userProfiles,
      )..where((profile) => profile.id.equals('profile-alex-jordan'))).get(),
      isEmpty,
    );
    expect(
      await (database.select(
        database.familyGroups,
      )..where((group) => group.id.equals('family-jordan-household'))).get(),
      isEmpty,
    );
    expect(
      await (database.select(database.familyMembers)..where(
            (member) => member.familyGroupId.equals('family-jordan-household'),
          ))
          .get(),
      isEmpty,
    );
    expect(
      (await database.select(database.userProfiles).get()).single.id,
      'profile-kept',
    );
    expect(
      (await database.select(database.familyGroups).get()).single.id,
      'family-kept',
    );
    expect(
      (await database.select(database.familyMembers).get()).single.id,
      'member-kept',
    );
  });
}

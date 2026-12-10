import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'app_database.g.dart';

class UserProfiles extends Table {
  TextColumn get id => text()();
  TextColumn get fullName => text()();
  TextColumn get email => text()();
  TextColumn get businessName => text()();
  TextColumn get province => text()();
  TextColumn get currency => text()();
  RealColumn get monthlyBudget => real()();
  BlobColumn get avatarBytes => blob().nullable()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class FamilyGroups extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get createdBy => text()();
  TextColumn get inviteCode => text().unique()();
  TextColumn get status => text()();
  DateTimeColumn get createdDate => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class FamilyMembers extends Table {
  TextColumn get id => text()();
  TextColumn get familyGroupId => text().customConstraint(
    'NOT NULL REFERENCES family_groups (id) ON DELETE CASCADE',
  )();
  TextColumn get userId => text()();
  TextColumn get name => text()();
  TextColumn get email => text()();
  TextColumn get role => text().customConstraint(
    "NOT NULL CHECK (role IN ('owner', 'admin', 'member', 'child'))",
  )();
  TextColumn get status => text().customConstraint(
    "NOT NULL CHECK (status IN ('pending', 'active', 'revoked'))",
  )();
  BlobColumn get avatarBytes => blob().nullable()();
  DateTimeColumn get joinedDate => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DriftDatabase(tables: [UserProfiles, FamilyGroups, FamilyMembers])
class AppDatabase extends _$AppDatabase {
  AppDatabase({QueryExecutor? executor})
    : super(
        executor ??
            driftDatabase(
              name: 'receipt_vault_db',
              web: DriftWebOptions(
                sqlite3Wasm: Uri.parse('sqlite3.wasm'),
                driftWorker: Uri.parse('drift_worker.js'),
              ),
            ),
      );

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (migrator) async {
      await migrator.createAll();
    },
    onUpgrade: (migrator, from, to) async {
      if (from < 1) {
        await migrator.createAll();
      }
      if (from < 2) {
        await migrator.addColumn(familyMembers, familyMembers.avatarBytes);
      }
      if (from < 3) {
        await customStatement(
          "DELETE FROM family_members WHERE family_group_id = 'family-jordan-household'",
        );
        await customStatement(
          "DELETE FROM family_groups WHERE id = 'family-jordan-household'",
        );
        await customStatement(
          "DELETE FROM user_profiles WHERE id = 'profile-alex-jordan'",
        );
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}

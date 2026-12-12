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

class Receipts extends Table {
  TextColumn get id => text()();
  TextColumn get merchantName => text()();
  TextColumn get receiptNumber => text().nullable()();
  DateTimeColumn get receiptDate => dateTime()();
  RealColumn get subtotal => real()();
  RealColumn get tax => real()();
  RealColumn get total => real()();
  TextColumn get currency => text().withDefault(const Constant('CAD'))();
  TextColumn get sourceType => text()();
  TextColumn get expenseType => text()();
  BoolColumn get isSharedWithFamily =>
      boolean().withDefault(const Constant(true))();
  BoolColumn get isLongStitch => boolean().withDefault(const Constant(false))();
  TextColumn get uploadedByUserId => text()();
  TextColumn get uploadedByName => text()();
  TextColumn get familyGroupId => text().nullable()();
  TextColumn get rawOcrText => text()();
  TextColumn get notes => text().withDefault(const Constant(''))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class ReceiptItems extends Table {
  TextColumn get id => text()();
  TextColumn get receiptId => text().customConstraint(
    'NOT NULL REFERENCES receipts (id) ON DELETE CASCADE',
  )();
  TextColumn get itemName => text()();
  TextColumn get itemCode => text().nullable()();
  RealColumn get quantity => real().withDefault(const Constant(1.0))();
  RealColumn get unitPrice => real()();
  RealColumn get lineTotal => real()();
  TextColumn get categoryName => text()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class Categories extends Table {
  TextColumn get id => text()();
  TextColumn get name => text().unique()();
  TextColumn get icon => text()();
  IntColumn get color => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class ItemCategories extends Table {
  TextColumn get itemId => text().customConstraint(
    'NOT NULL REFERENCES receipt_items (id) ON DELETE CASCADE',
  )();
  TextColumn get categoryId => text().customConstraint(
    'NOT NULL REFERENCES categories (id) ON DELETE CASCADE',
  )();

  @override
  Set<Column<Object>> get primaryKey => {itemId, categoryId};
}

class ReceiptAttachments extends Table {
  TextColumn get id => text()();
  TextColumn get receiptId => text().customConstraint(
    'NOT NULL REFERENCES receipts (id) ON DELETE CASCADE',
  )();
  TextColumn get fileName => text()();
  TextColumn get mimeType => text()();
  IntColumn get segmentIndex => integer().withDefault(const Constant(0))();
  BoolColumn get isStitched => boolean().withDefault(const Constant(false))();
  BlobColumn get fileBytes => blob()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class AppSettings extends Table {
  IntColumn get id => integer()();
  IntColumn get trashRetentionDays =>
      integer().withDefault(const Constant(30))();
  BoolColumn get autoSaveReceipt =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get multiReceiptScan =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get hasCompletedProfileSetup =>
      boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DriftDatabase(
  tables: [
    UserProfiles,
    FamilyGroups,
    FamilyMembers,
    Receipts,
    ReceiptItems,
    Categories,
    ItemCategories,
    ReceiptAttachments,
    AppSettings,
  ],
)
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
  int get schemaVersion => 10;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (migrator) async {
      await migrator.createAll();
      await seedDefaultsIfEmpty();
      await _ensureAppSettings();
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
      if (from < 4) {
        await migrator.createTable(receipts);
        await migrator.createTable(receiptItems);
        await migrator.createTable(categories);
        await migrator.createTable(itemCategories);
        await migrator.createTable(receiptAttachments);
      }
      if (from < 5) {
        await seedDefaultsIfEmpty();
      }
      if (from >= 4 && from < 6) {
        await migrator.addColumn(receiptItems, receiptItems.itemCode);
      }
      if (from >= 4 && from < 7) {
        await migrator.addColumn(
          receiptAttachments,
          receiptAttachments.isStitched,
        );
      }
      if (from >= 4 && from < 8) {
        await migrator.addColumn(receipts, receipts.isDeleted);
        await migrator.addColumn(receipts, receipts.deletedAt);
        await migrator.addColumn(receipts, receipts.syncStatus);
      }
      if (from >= 1 && from < 8) {
        await migrator.createTable(appSettings);
      }
      if (from < 8) {
        await _ensureAppSettings();
      }
      if (from >= 8 && from < 9) {
        await migrator.addColumn(appSettings, appSettings.autoSaveReceipt);
        await migrator.addColumn(appSettings, appSettings.multiReceiptScan);
      }
      if (from >= 8 && from < 10) {
        await migrator.addColumn(appSettings, appSettings.hasCompletedProfileSetup);
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
      await _ensureAppSettings();
    },
  );

  Future<void> seedDefaultsIfEmpty() async {
    if (await select(categories).get().then((rows) => rows.isNotEmpty)) return;
    const categorySeed = [
      ('grocery', 'Grocery', 'shopping_cart', 0xFF16A34A),
      ('fuel', 'Fuel', 'local_gas_station', 0xFF2563EB),
      ('electronics', 'Electronics', 'devices', 0xFF7C3AED),
      ('health', 'Health', 'health_and_safety', 0xFFDC2626),
      ('restaurant', 'Restaurant', 'restaurant', 0xFFEA580C),
      ('travel', 'Travel', 'flight', 0xFF0891B2),
      ('utilities', 'Utilities', 'bolt', 0xFFCA8A04),
      ('uncategorized', 'Uncategorized', 'category', 0xFF6B7280),
    ];
    await batch((batch) {
      for (final (id, name, icon, color) in categorySeed) {
        batch.insert(
          categories,
          CategoriesCompanion.insert(
            id: id,
            name: name,
            icon: icon,
            color: color,
          ),
        );
      }
    });
  }

  Future<void> _ensureAppSettings() async {
    await into(appSettings).insert(
      AppSettingsCompanion.insert(id: const Value(1)),
      mode: InsertMode.insertOrIgnore,
    );
  }
}

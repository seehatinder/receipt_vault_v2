import 'package:drift/drift.dart';
import 'package:receipt_vault_v2/data/database/app_database.dart';

class ProfileRepository {
  const ProfileRepository(this._database);

  final AppDatabase _database;

  Stream<UserProfile?> watchUserProfile() {
    return (_database.select(_database.userProfiles)
          ..orderBy([(profile) => OrderingTerm.desc(profile.updatedAt)])
          ..limit(1))
        .watchSingleOrNull()
        .map(
          (profile) => profile == null
              ? null
              : UserProfile(
                  id: profile.id,
                  fullName: profile.fullName,
                  email: profile.email,
                  businessName: profile.businessName,
                  province: profile.province,
                  currency: profile.currency,
                  monthlyBudget: profile.monthlyBudget,
                  avatarBytes: profile.avatarBytes,
                  updatedAt: profile.updatedAt,
                ),
        );
  }

  Future<void> saveUserProfile(UserProfile profile) async {
    await _database.transaction(() async {
      await _database
          .into(_database.userProfiles)
          .insertOnConflictUpdate(
            UserProfilesCompanion(
              id: Value(profile.id),
              fullName: Value(profile.fullName),
              email: Value(profile.email),
              businessName: Value(profile.businessName),
              province: Value(profile.province),
              currency: Value(profile.currency),
              monthlyBudget: Value(profile.monthlyBudget),
              avatarBytes: Value(profile.avatarBytes),
              updatedAt: Value(profile.updatedAt),
            ),
          );

      await (_database.update(
        _database.familyMembers,
      )..where((member) => member.userId.equals(profile.id))).write(
        FamilyMembersCompanion(
          name: Value(profile.fullName),
          email: Value(profile.email),
          avatarBytes: Value(profile.avatarBytes),
        ),
      );

      final nameParts = profile.fullName.trim().split(RegExp(r'\s+'));
      final lastName = nameParts.isEmpty ? '' : nameParts.last;
      if (lastName.isNotEmpty) {
        await (_database.update(_database.familyGroups)
              ..where((group) => group.createdBy.equals(profile.id)))
            .write(FamilyGroupsCompanion(name: Value('$lastName Family')));
      }
    });
  }
}

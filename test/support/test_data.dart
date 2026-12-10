import 'package:receipt_vault_v2/data/database/app_database.dart';

Future<void> seedTestData(AppDatabase database) async {
  final now = DateTime.utc(2026, 12, 10);
  const profileId = 'profile-alex-jordan';
  const groupId = 'family-jordan-household';

  await database.batch((batch) {
    batch.insert(
      database.userProfiles,
      UserProfilesCompanion.insert(
        id: profileId,
        fullName: 'Alex Jordan',
        email: 'alex.jordan@example.com',
        businessName: 'Jordan Household',
        province: 'Ontario',
        currency: 'CAD',
        monthlyBudget: 0,
        updatedAt: now,
      ),
    );
    batch.insert(
      database.familyGroups,
      FamilyGroupsCompanion.insert(
        id: groupId,
        name: 'Jordan Household',
        createdBy: profileId,
        inviteCode: 'ABCD1234',
        status: 'active',
        createdDate: now,
      ),
    );

    final members = [
      (
        id: 'test-owner',
        userId: profileId,
        name: 'Alex Jordan',
        email: 'alex.jordan@example.com',
        role: 'owner',
      ),
      (
        id: 'test-admin',
        userId: 'user-taylor-jordan',
        name: 'Taylor Jordan',
        email: 'taylor.jordan@example.com',
        role: 'admin',
      ),
      (
        id: 'test-member',
        userId: 'user-morgan-jordan',
        name: 'Morgan Jordan',
        email: 'morgan.jordan@example.com',
        role: 'member',
      ),
      (
        id: 'test-child',
        userId: 'user-riley-jordan',
        name: 'Riley Jordan',
        email: 'riley.jordan@example.com',
        role: 'child',
      ),
    ];

    for (final member in members) {
      batch.insert(
        database.familyMembers,
        FamilyMembersCompanion.insert(
          id: member.id,
          familyGroupId: groupId,
          userId: member.userId,
          name: member.name,
          email: member.email,
          role: member.role,
          status: 'active',
          joinedDate: now,
        ),
      );
    }
  });
}

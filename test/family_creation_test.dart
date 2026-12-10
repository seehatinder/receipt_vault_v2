import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_vault_v2/data/database/app_database.dart';
import 'package:receipt_vault_v2/data/repositories/family_repository.dart';

void main() {
  test('creates a surname family and owner from a saved profile', () async {
    final database = AppDatabase(executor: NativeDatabase.memory());
    addTearDown(database.close);
    final now = DateTime.utc(2026, 12, 10);
    const profileId = 'profile-test';
    await database
        .into(database.userProfiles)
        .insert(
          UserProfilesCompanion.insert(
            id: profileId,
            fullName: 'Jamie Rivera',
            email: 'jamie@example.com',
            businessName: '',
            province: 'Ontario',
            currency: 'CAD',
            monthlyBudget: 0,
            updatedAt: now,
          ),
        );
    final profile = await database.select(database.userProfiles).getSingle();
    final repository = FamilyRepository(database);

    final group = await repository.ensureFamilyGroup(profile);
    expect(group.name, 'Rivera Family');
    expect(group.createdBy, profileId);

    final members = await database.select(database.familyMembers).get();
    expect(members, hasLength(1));
    expect(members.single.userId, profileId);
    expect(members.single.role, 'owner');
    expect(members.single.status, 'active');

    final sameGroup = await repository.ensureFamilyGroup(profile);
    expect(sameGroup.id, group.id);
    expect(await database.select(database.familyMembers).get(), hasLength(1));
  });
}

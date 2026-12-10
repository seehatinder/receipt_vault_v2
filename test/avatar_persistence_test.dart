import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_vault_v2/app/profile_avatar.dart';
import 'package:receipt_vault_v2/data/database/app_database.dart';
import 'package:receipt_vault_v2/data/repositories/family_repository.dart';
import 'package:receipt_vault_v2/data/repositories/profile_repository.dart';
import 'support/test_data.dart';

void main() {
  late AppDatabase database;
  late ProfileRepository profileRepository;
  late FamilyRepository familyRepository;

  setUp(() async {
    database = AppDatabase(executor: NativeDatabase.memory());
    profileRepository = ProfileRepository(database);
    familyRepository = FamilyRepository(database);
    await seedTestData(database);
  });

  tearDown(() async {
    await database.close();
  });

  test('profile avatar persists through profile edits and streams', () async {
    final initial = await database.select(database.userProfiles).getSingle();
    final avatar = Uint8List.fromList([1, 2, 3, 4]);
    await profileRepository.saveUserProfile(
      initial.copyWith(avatarBytes: Value(avatar)),
    );

    final saved = (await profileRepository.watchUserProfile().first)!;
    expect(saved.avatarBytes, avatar);

    await profileRepository.saveUserProfile(
      saved.copyWith(fullName: 'Alex Updated'),
    );

    final reloaded = (await profileRepository.watchUserProfile().first)!;
    expect(reloaded.fullName, 'Alex Updated');
    expect(reloaded.avatarBytes, avatar);
    final owner = await (database.select(
      database.familyMembers,
    )..where((member) => member.userId.equals(reloaded.id))).getSingle();
    expect(owner.avatarBytes, avatar);
    expect(resolveMemberAvatar(owner, reloaded), avatar);
  });

  test('family member avatars can be added, updated, and cleared', () async {
    final group = await database.select(database.familyGroups).getSingle();
    final avatar = Uint8List.fromList([5, 6, 7]);
    final member = FamilyMember(
      id: 'avatar-member',
      familyGroupId: group.id,
      userId: 'avatar-user',
      name: 'Photo Member',
      email: 'photo@example.com',
      role: 'member',
      status: 'active',
      avatarBytes: avatar,
      joinedDate: DateTime.now(),
    );

    await familyRepository.addFamilyMember(member);
    var saved = await (database.select(
      database.familyMembers,
    )..where((row) => row.id.equals(member.id))).getSingle();
    expect(saved.avatarBytes, avatar);

    final updatedAvatar = Uint8List.fromList([8, 9]);
    await familyRepository.updateMemberAvatar(member.id, updatedAvatar);
    saved = await (database.select(
      database.familyMembers,
    )..where((row) => row.id.equals(member.id))).getSingle();
    expect(saved.avatarBytes, updatedAvatar);

    await familyRepository.updateMemberAvatar(member.id, null);
    saved = await (database.select(
      database.familyMembers,
    )..where((row) => row.id.equals(member.id))).getSingle();
    expect(saved.avatarBytes, isNull);
  });
}

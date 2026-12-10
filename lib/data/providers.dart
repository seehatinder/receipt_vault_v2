import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:receipt_vault_v2/data/database/app_database.dart';
import 'package:receipt_vault_v2/data/repositories/family_repository.dart';
import 'package:receipt_vault_v2/data/repositories/profile_repository.dart';

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final database = AppDatabase();
  ref.onDispose(database.close);
  return database;
});

final profileRepositoryProvider = Provider<ProfileRepository>((ref) {
  return ProfileRepository(ref.watch(appDatabaseProvider));
});

final familyRepositoryProvider = Provider<FamilyRepository>((ref) {
  return FamilyRepository(ref.watch(appDatabaseProvider));
});

final userProfileProvider = StreamProvider<UserProfile?>((ref) {
  return ref.watch(profileRepositoryProvider).watchUserProfile();
});

final familyGroupProvider = StreamProvider<FamilyGroup?>((ref) {
  return ref.watch(familyRepositoryProvider).watchFamilyGroup();
});

final familyMembersProvider = StreamProvider.family<List<FamilyMember>, String>(
  (ref, groupId) {
    return ref.watch(familyRepositoryProvider).watchFamilyMembers(groupId);
  },
);

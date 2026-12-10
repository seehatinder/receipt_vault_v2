import 'package:drift/drift.dart';
import 'package:receipt_vault_v2/data/database/app_database.dart';
import 'package:receipt_vault_v2/domain/models/family_role.dart';
import 'package:uuid/uuid.dart';

class FamilyRepository {
  const FamilyRepository(this._database);

  final AppDatabase _database;

  Stream<FamilyGroup?> watchFamilyGroup() {
    return (_database.select(_database.familyGroups)
          ..orderBy([(group) => OrderingTerm.desc(group.createdDate)])
          ..limit(1))
        .watchSingleOrNull();
  }

  Future<FamilyGroup> ensureFamilyGroup(UserProfile profile) {
    return _database.transaction(() async {
      final existing =
          await (_database.select(_database.familyGroups)
                ..where((group) => group.createdBy.equals(profile.id))
                ..limit(1))
              .getSingleOrNull();
      if (existing != null) return existing;

      final now = DateTime.now();
      final uuid = const Uuid();
      final groupId = uuid.v4();
      final inviteCode = uuid
          .v4()
          .replaceAll('-', '')
          .substring(0, 8)
          .toUpperCase();
      final nameParts = profile.fullName.trim().split(RegExp(r'\s+'));
      final lastName = nameParts.isEmpty ? '' : nameParts.last;
      final groupName = lastName.isEmpty ? 'My Family' : '$lastName Family';

      final group = FamilyGroupsCompanion.insert(
        id: groupId,
        name: groupName,
        createdBy: profile.id,
        inviteCode: inviteCode,
        status: 'active',
        createdDate: now,
      );
      await _database.into(_database.familyGroups).insert(group);
      await _database
          .into(_database.familyMembers)
          .insert(
            FamilyMembersCompanion.insert(
              id: uuid.v4(),
              familyGroupId: groupId,
              userId: profile.id,
              name: profile.fullName,
              email: profile.email,
              role: FamilyRole.owner.name,
              status: 'active',
              avatarBytes: Value(profile.avatarBytes),
              joinedDate: now,
            ),
          );
      return (_database.select(
        _database.familyGroups,
      )..where((row) => row.id.equals(groupId))).getSingle();
    });
  }

  Stream<List<FamilyMember>> watchFamilyMembers(String groupId) {
    return (_database.select(_database.familyMembers)
          ..where((member) => member.familyGroupId.equals(groupId))
          ..orderBy([(member) => OrderingTerm.asc(member.joinedDate)]))
        .watch();
  }

  Future<void> addFamilyMember(FamilyMember member) async {
    await _database
        .into(_database.familyMembers)
        .insert(member.toCompanion(true));
  }

  Future<void> updateMemberAvatar(
    String memberId,
    Uint8List? avatarBytes,
  ) async {
    final updatedRows =
        await (_database.update(_database.familyMembers)
              ..where((member) => member.id.equals(memberId)))
            .write(FamilyMembersCompanion(avatarBytes: Value(avatarBytes)));
    if (updatedRows == 0) {
      throw StateError('Family member $memberId no longer exists.');
    }
  }

  Future<void> updateMemberRole(String memberId, FamilyRole newRole) async {
    final updatedRows =
        await (_database.update(_database.familyMembers)
              ..where((member) => member.id.equals(memberId)))
            .write(FamilyMembersCompanion(role: Value(newRole.name)));
    if (updatedRows == 0) {
      throw StateError('Family member $memberId no longer exists.');
    }
  }

  Future<void> removeFamilyMember(String memberId) async {
    final removedRows = await (_database.delete(
      _database.familyMembers,
    )..where((member) => member.id.equals(memberId))).go();
    if (removedRows == 0) {
      throw StateError('Family member $memberId no longer exists.');
    }
  }
}

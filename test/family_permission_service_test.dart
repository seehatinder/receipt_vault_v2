import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_vault_v2/domain/models/family_role.dart';
import 'package:receipt_vault_v2/domain/services/family_permission_service.dart';

void main() {
  const permissions = FamilyPermissionService();

  test('only active owners and admins can invite members', () {
    expect(permissions.canAddMembers(FamilyRole.owner, 'active'), isTrue);
    expect(permissions.canAddMembers(FamilyRole.admin, 'active'), isTrue);
    expect(permissions.canAddMembers(FamilyRole.member, 'active'), isFalse);
    expect(permissions.canAddMembers(FamilyRole.admin, 'revoked'), isFalse);
  });

  test('only an owner can manage non-owner family members', () {
    expect(
      permissions.canManageMember(
        actorUserId: 'owner',
        actorRole: FamilyRole.owner,
        actorStatus: 'active',
        targetUserId: 'member',
        targetRole: FamilyRole.member,
      ),
      isTrue,
    );
    expect(
      permissions.canManageMember(
        actorUserId: 'admin',
        actorRole: FamilyRole.admin,
        actorStatus: 'active',
        targetUserId: 'member',
        targetRole: FamilyRole.member,
      ),
      isFalse,
    );
    expect(
      permissions.canManageMember(
        actorUserId: 'owner',
        actorRole: FamilyRole.owner,
        actorStatus: 'active',
        targetUserId: 'owner',
        targetRole: FamilyRole.owner,
      ),
      isFalse,
    );
  });
}

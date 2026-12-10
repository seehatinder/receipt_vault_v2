import 'package:receipt_vault_v2/domain/models/family_role.dart';

class FamilyPermissionService {
  const FamilyPermissionService();

  bool canAddMembers(FamilyRole? actorRole, String? actorStatus) {
    if (actorStatus != 'active') return false;
    return actorRole == FamilyRole.owner || actorRole == FamilyRole.admin;
  }

  bool canManageMember({
    required String? actorUserId,
    required FamilyRole? actorRole,
    required String? actorStatus,
    required String targetUserId,
    required FamilyRole? targetRole,
  }) {
    return actorUserId != null &&
        actorStatus == 'active' &&
        actorRole == FamilyRole.owner &&
        targetRole != FamilyRole.owner &&
        targetUserId != actorUserId;
  }
}

enum FamilyRole {
  owner,
  admin,
  member,
  child;

  String get label => switch (this) {
    FamilyRole.owner => 'Owner',
    FamilyRole.admin => 'Admin',
    FamilyRole.member => 'Member',
    FamilyRole.child => 'Child',
  };

  static FamilyRole? fromDatabase(String value) {
    for (final role in values) {
      if (role.name == value) return role;
    }
    return null;
  }
}

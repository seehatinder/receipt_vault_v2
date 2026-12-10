import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:receipt_vault_v2/app/theme.dart';
import 'package:receipt_vault_v2/data/database/app_database.dart';

Uint8List? resolveMemberAvatar(
  FamilyMember member,
  UserProfile? linkedProfile,
) {
  // TODO: When cloud sync is added, resolve avatarBytes by joining FamilyMembers.userId -> UserProfiles.id
  if (linkedProfile?.id == member.userId) {
    final profileAvatar = linkedProfile?.avatarBytes;
    if (profileAvatar != null && profileAvatar.isNotEmpty) {
      return profileAvatar;
    }
  }

  final memberAvatar = member.avatarBytes;
  return memberAvatar == null || memberAvatar.isEmpty ? null : memberAvatar;
}

String initialsForName(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((part) => part.isNotEmpty)
      .take(2);
  final initials = parts.map((part) => part[0].toUpperCase()).join();
  return initials.isEmpty ? 'AJ' : initials;
}

class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    required this.avatarBytes,
    required this.initials,
    this.radius = 20,
    this.backgroundColor,
    this.textColor,
    this.showBorder = true,
    super.key,
  });

  final Uint8List? avatarBytes;
  final String initials;
  final double radius;
  final Color? backgroundColor;
  final Color? textColor;
  final bool showBorder;

  @override
  Widget build(BuildContext context) {
    final bytes = avatarBytes;
    final hasImage = bytes != null && bytes.isNotEmpty;
    final avatar = CircleAvatar(
      radius: radius,
      backgroundColor: backgroundColor ?? AppColors.primary,
      foregroundColor: textColor ?? Colors.white,
      backgroundImage: bytes != null && bytes.isNotEmpty
          ? MemoryImage(bytes)
          : null,
      child: hasImage
          ? null
          : Text(
              initials,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: textColor ?? Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
    );

    if (!showBorder) return avatar;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white,
      ),
      child: avatar,
    );
  }
}

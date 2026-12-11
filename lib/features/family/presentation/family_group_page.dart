import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:receipt_vault_v2/app/profile_avatar.dart';
import 'package:receipt_vault_v2/app/theme.dart';
import 'package:receipt_vault_v2/data/database/app_database.dart';
import 'package:receipt_vault_v2/data/providers.dart';
import 'package:receipt_vault_v2/domain/models/family_role.dart';
import 'package:receipt_vault_v2/domain/services/family_permission_service.dart';
import 'package:uuid/uuid.dart';

class FamilyGroupPage extends ConsumerStatefulWidget {
  const FamilyGroupPage({super.key});

  @override
  ConsumerState<FamilyGroupPage> createState() => _FamilyGroupPageState();
}

class _FamilyGroupPageState extends ConsumerState<FamilyGroupPage> {
  String? _creatingForProfileId;
  String? _creationError;
  bool _creating = false;

  void _ensureFamilyGroup(UserProfile profile) {
    if (_creating || _creatingForProfileId == profile.id) return;
    _creatingForProfileId = profile.id;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      setState(() {
        _creating = true;
        _creationError = null;
      });
      try {
        await ref.read(familyRepositoryProvider).ensureFamilyGroup(profile);
      } catch (error) {
        if (mounted) {
          setState(() {
            _creationError = error.toString();
            _creatingForProfileId = null;
          });
        }
      } finally {
        if (mounted) setState(() => _creating = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final group = ref.watch(familyGroupProvider);
    final profile = ref.watch(userProfileProvider);

    return profile.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, stackTrace) => _LoadError(message: error.toString()),
      data: (user) {
        if (user == null) {
          return const Center(
            child: Text('Create a profile before managing a family.'),
          );
        }
        return group.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, stackTrace) => _LoadError(message: error.toString()),
          data: (familyGroup) {
            if (familyGroup == null) {
              if (_creationError != null) {
                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('Could not create family: $_creationError'),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: () {
                          setState(() {
                            _creatingForProfileId = null;
                            _creationError = null;
                          });
                          _ensureFamilyGroup(user);
                        },
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                );
              }
              _ensureFamilyGroup(user);
              return const Center(
                child: CircularProgressIndicator(
                  semanticsLabel: 'Setting up your family',
                ),
              );
            }
            return _FamilyMembersContent(
              group: familyGroup,
              user: user,
              householdName: familyGroup.name,
            );
          },
        );
      },
    );
  }
}

class _FamilyMembersContent extends ConsumerWidget {
  const _FamilyMembersContent({
    required this.group,
    required this.user,
    required this.householdName,
  });

  final FamilyGroup group;
  final UserProfile user;
  final String householdName;

  static const _permissions = FamilyPermissionService();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final membersAsync = ref.watch(familyMembersProvider(group.id));

    return membersAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, stackTrace) => _LoadError(message: error.toString()),
      data: (members) {
        FamilyMember? actor;
        for (final member in members) {
          if (member.userId == user.id && member.status == 'active') {
            actor = member;
            break;
          }
        }
        final actorRole = actor == null
            ? null
            : FamilyRole.fromDatabase(actor.role);
        final canInvite = _permissions.canAddMembers(actorRole, actor?.status);
        final activeCount = members
            .where((member) => member.status == 'active')
            .length;

        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Card(
              color: AppColors.softGoldSurface,
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: AppColors.primaryContainer,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(
                        Icons.groups_rounded,
                        color: AppColors.darkGoldText,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            householdName,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '$activeCount active members · Invite code ${group.inviteCode}',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: AppColors.mutedText),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Family members',
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                FilledButton.icon(
                  onPressed: canInvite
                      ? () => _inviteMember(context, ref, group.id)
                      : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.onPrimary,
                  ),
                  icon: const Icon(Icons.person_add_alt_1_rounded),
                  label: const Text('+ Add Member'),
                ),
              ],
            ),
            if (!canInvite)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Only an owner or admin can invite new members.',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: AppColors.mutedText),
                ),
              ),
            const SizedBox(height: 10),
            for (final member in members)
              _MemberCard(
                member: member,
                profile: member.userId == user.id ? user : null,
                canUpdateAvatar: canInvite,
                canManage: _permissions.canManageMember(
                  actorUserId: actor?.userId,
                  actorRole: actorRole,
                  actorStatus: actor?.status,
                  targetUserId: member.userId,
                  targetRole: FamilyRole.fromDatabase(member.role),
                ),
              ),
          ],
        );
      },
    );
  }

  Future<void> _inviteMember(
    BuildContext context,
    WidgetRef ref,
    String groupId,
  ) async {
    final name = await context.push<String>('/family/add-member/$groupId');

    if (name != null && context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('$name added to $householdName')),
        );
    }
  }
}

class _MemberCard extends ConsumerWidget {
  const _MemberCard({
    required this.member,
    required this.profile,
    required this.canUpdateAvatar,
    required this.canManage,
  });

  final FamilyMember member;
  final UserProfile? profile;
  final bool canUpdateAvatar;
  final bool canManage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final role = FamilyRole.fromDatabase(member.role);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Tooltip(
              message: canUpdateAvatar
                  ? 'Change ${member.name} photo'
                  : member.name,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: canUpdateAvatar ? () => _pickAvatar(context, ref) : null,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    ProfileAvatar(
                      avatarBytes: resolveMemberAvatar(member, profile),
                      initials: initialsForName(member.name),
                      radius: 20,
                      backgroundColor: AppColors.primaryContainer,
                      textColor: AppColors.darkGoldText,
                    ),
                    if (canUpdateAvatar)
                      const Positioned(
                        right: -2,
                        bottom: -2,
                        child: CircleAvatar(
                          radius: 10,
                          backgroundColor: AppColors.primary,
                          child: Icon(
                            Icons.photo_camera_rounded,
                            size: 11,
                            color: AppColors.onPrimary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    member.name,
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    member.email,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: AppColors.mutedText),
                  ),
                  Text(
                    member.status == 'active' ? 'Active' : 'Invite pending',
                    style: Theme.of(context).textTheme.labelSmall
                        ?.copyWith(color: AppColors.mutedText),
                  ),
                ],
              ),
            ),
            if (canManage)
              DropdownButton<FamilyRole>(
                value: role == FamilyRole.owner ? null : role,
                hint: Text(role?.label ?? 'Unknown'),
                underline: const SizedBox.shrink(),
                items: const [
                  DropdownMenuItem(
                    value: FamilyRole.admin,
                    child: Text('Admin'),
                  ),
                  DropdownMenuItem(
                    value: FamilyRole.member,
                    child: Text('Member'),
                  ),
                  DropdownMenuItem(
                    value: FamilyRole.child,
                    child: Text('Child'),
                  ),
                ],
                onChanged: (newRole) {
                  if (newRole != null) {
                    _updateRole(context, ref, newRole);
                  }
                },
              )
            else
              Chip(
                label: Text(role?.label ?? member.role),
                backgroundColor: AppColors.softGoldSurface,
                side: BorderSide.none,
                visualDensity: VisualDensity.compact,
              ),
            if (canManage)
              IconButton(
                tooltip: 'Remove ${member.name}',
                onPressed: () => _confirmRemoval(context, ref),
                icon: const Icon(Icons.delete_outline_rounded),
                color: AppColors.mutedText,
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickAvatar(BuildContext context, WidgetRef ref) async {
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (file == null) return;
      final avatarBytes = await file.readAsBytes();
      await ref
          .read(familyRepositoryProvider)
          .updateMemberAvatar(member.id, avatarBytes);
      if (profile != null && member.userId == profile!.id) {
        await ref
            .read(profileRepositoryProvider)
            .saveUserProfile(
              profile!.copyWith(
                avatarBytes: Value(avatarBytes),
                updatedAt: DateTime.now(),
              ),
            );
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update member photo: $error')),
        );
      }
    }
  }

  Future<void> _updateRole(
    BuildContext context,
    WidgetRef ref,
    FamilyRole role,
  ) async {
    try {
      await ref
          .read(familyRepositoryProvider)
          .updateMemberRole(member.id, role);
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update member role: $error')),
        );
      }
    }
  }

  Future<void> _confirmRemoval(BuildContext context, WidgetRef ref) async {
    final shouldRemove = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove family member?'),
        content: Text('Remove ${member.name} from this household?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (shouldRemove != true) return;

    try {
      await ref.read(familyRepositoryProvider).removeFamilyMember(member.id);
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not remove family member: $error')),
        );
      }
    }
  }
}

class AddFamilyMemberPage extends ConsumerStatefulWidget {
  const AddFamilyMemberPage({required this.groupId, super.key});

  final String groupId;

  @override
  ConsumerState<AddFamilyMemberPage> createState() =>
      _AddFamilyMemberPageState();
}

class _AddFamilyMemberPageState extends ConsumerState<AddFamilyMemberPage> {
  final _formKey = GlobalKey<FormState>();
  final _picker = ImagePicker();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  FamilyRole _role = FamilyRole.member;
  Uint8List? _avatarBytes;
  bool _saving = false;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _pickAvatar() async {
    try {
      final file = await _picker.pickImage(source: ImageSource.gallery);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (mounted) setState(() => _avatarBytes = bytes);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not select member photo: $error')),
        );
      }
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final name = _nameController.text.trim();
    try {
      await ref
          .read(familyRepositoryProvider)
          .addFamilyMember(
            FamilyMember(
              id: const Uuid().v4(),
              familyGroupId: widget.groupId,
              userId: 'invited-${const Uuid().v4()}',
              name: name,
              email: _emailController.text.trim(),
              role: _role.name,
              status: 'active',
              avatarBytes: _avatarBytes,
              joinedDate: DateTime.now(),
            ),
          );
      if (mounted) context.pop(name);
    } catch (error) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not invite member: $error')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border.all(color: AppColors.border),
      ),
      child: Form(
        key: _formKey,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Add Family Member',
                      style: Theme.of(context).textTheme.titleLarge
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => context.pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                children: [
                  Center(
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: _pickAvatar,
                      child: Stack(
                        alignment: Alignment.bottomRight,
                        children: [
                          ProfileAvatar(
                            avatarBytes: _avatarBytes,
                            initials: initialsForName(
                              _nameController.text.isEmpty
                                  ? 'New Member'
                                  : _nameController.text,
                            ),
                            radius: 42,
                            backgroundColor: AppColors.primaryContainer,
                            textColor: AppColors.darkGoldText,
                          ),
                          const CircleAvatar(
                            radius: 15,
                            backgroundColor: AppColors.primary,
                            child: Icon(
                              Icons.photo_camera_rounded,
                              size: 16,
                              color: AppColors.onPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  _FamilyFormSectionTitle('MEMBER DETAILS'),
                  TextFormField(
                    controller: _nameController,
                    textCapitalization: TextCapitalization.words,
                    decoration: _familyInputDecoration('Member Name'),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Member name is required'
                        : null,
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _emailController,
                    keyboardType: TextInputType.emailAddress,
                    decoration: _familyInputDecoration('Email Address'),
                    validator: (value) {
                      final email = value?.trim() ?? '';
                      if (email.isEmpty) return 'Email is required';
                      if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                          .hasMatch(email)) {
                        return 'Enter a valid email address';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 20),
                  _FamilyFormSectionTitle('MEMBER ROLE'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final role in [
                        FamilyRole.admin,
                        FamilyRole.member,
                        FamilyRole.child,
                      ])
                        FilterChip(
                          label: Text(role.label),
                          selected: _role == role,
                          onSelected: (_) => setState(() => _role = role),
                          showCheckmark: false,
                          selectedColor: AppColors.primary,
                          backgroundColor: AppColors.card,
                          side: BorderSide(
                            color: _role == role
                                ? AppColors.primary
                                : AppColors.border,
                          ),
                          labelStyle: TextStyle(
                            color: AppColors.onPrimary,
                            fontWeight: _role == role
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            SafeArea(
              top: false,
              minimum: const EdgeInsets.fromLTRB(20, 10, 20, 14),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _saving ? null : () => context.pop(),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      onPressed: _saving ? null : _submit,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: AppColors.onPrimary,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: _saving
                          ? const SizedBox.square(
                              dimension: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Add Member'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  InputDecoration _familyInputDecoration(String label) => InputDecoration(
    labelText: label,
    filled: true,
    fillColor: AppColors.appSurface,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: AppColors.border),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: AppColors.border),
    ),
  );
}

class _FamilyFormSectionTitle extends StatelessWidget {
  const _FamilyFormSectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(
      title,
      style: Theme.of(context).textTheme.labelLarge?.copyWith(
        color: AppColors.mutedText,
        letterSpacing: 0.8,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text('Could not load family data: $message'),
    ),
  );
}

import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:receipt_vault_v2/app/profile_avatar.dart';
import 'package:receipt_vault_v2/app/theme.dart';
import 'package:receipt_vault_v2/data/database/app_database.dart';
import 'package:receipt_vault_v2/data/providers.dart';
import 'package:receipt_vault_v2/features/settings/presentation/settings_drawer.dart';
import 'package:receipt_vault_v2/shared/widgets/full_picture_viewer.dart';
import 'package:receipt_vault_v2/shared/widgets/image_framer_dialog.dart';
import 'package:uuid/uuid.dart';

class CreateProfilePage extends ConsumerWidget {
  const CreateProfilePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      backgroundColor: AppColors.appSurface,
      body: SafeArea(
        child: _CreateProfileForm(
          onSaved: () async {
            await ref
                .read(receiptRepositoryProvider)
                .updateHasCompletedProfileSetup(true);
            if (context.mounted) {
              context.go('/dashboard');
            }
          },
        ),
      ),
    );
  }
}

class _CreateProfileForm extends ConsumerStatefulWidget {
  const _CreateProfileForm({required this.onSaved});

  final VoidCallback onSaved;

  @override
  ConsumerState<_CreateProfileForm> createState() => _CreateProfileFormState();
}

class _CreateProfileFormState extends ConsumerState<_CreateProfileForm> {
  final _formKey = GlobalKey<FormState>();
  final _picker = ImagePicker();
  late final TextEditingController _nameController;
  late final TextEditingController _emailController;
  Uint8List? _avatarBytes;
  bool _isBusiness = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController();
    _emailController = TextEditingController();
    _nameController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _pickAvatar() async {
    final hasAvatar = _avatarBytes != null && _avatarBytes!.isNotEmpty;

    final choice = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Set Profile Photo',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 16),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.primaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.photo_camera_front_rounded,
                    color: AppColors.darkGoldText,
                  ),
                ),
                title: const Text('Take a Selfie'),
                subtitle: const Text('Use front camera for a new photo'),
                onTap: () => Navigator.pop(context, ImageSource.camera),
              ),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF3F4F6),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.photo_library_rounded,
                    color: AppColors.onPrimary,
                  ),
                ),
                title: const Text('Choose Image'),
                subtitle: const Text('Select from gallery or files'),
                onTap: () => Navigator.pop(context, ImageSource.gallery),
              ),
              if (hasAvatar)
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEE2E2),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.delete_outline_rounded,
                      color: Color(0xFFDC2626),
                    ),
                  ),
                  title: const Text(
                    'Remove Photo',
                    style: TextStyle(color: Color(0xFFDC2626)),
                  ),
                  onTap: () {
                    Navigator.pop(context);
                    setState(() => _avatarBytes = Uint8List(0));
                  },
                ),
            ],
          ),
        ),
      ),
    );

    if (choice == null) return;

    try {
      final image = await _picker.pickImage(
        source: choice,
        preferredCameraDevice: choice == ImageSource.camera
            ? CameraDevice.front
            : CameraDevice.rear,
      );
      if (image == null) return;
      final rawBytes = await image.readAsBytes();
      if (rawBytes.isEmpty) return;

      if (!mounted) return;
      final framedBytes = await ImageFramerDialog.show(
        context,
        imageBytes: rawBytes,
        isCircular: true,
        title: 'Frame Profile Photo',
      );

      if (framedBytes != null && mounted) {
        setState(() => _avatarBytes = framedBytes);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text('Could not set profile photo: $error')),
          );
      }
    }
  }

  void _viewFullAvatar() {
    if (_avatarBytes != null && _avatarBytes!.isNotEmpty) {
      FullPictureViewer.show(
        context,
        imageBytes: _avatarBytes!,
        title: 'Profile Photo',
        onFrameAdjust: () async {
          final framed = await ImageFramerDialog.show(
            context,
            imageBytes: _avatarBytes!,
            isCircular: true,
            title: 'Frame Profile Photo',
          );
          if (framed != null && mounted) {
            setState(() => _avatarBytes = framed);
          }
        },
        onChangePhoto: _pickAvatar,
      );
    } else {
      _pickAvatar();
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);

    final profile = UserProfile(
      id: const Uuid().v4(),
      fullName: _nameController.text.trim(),
      email: _emailController.text.trim(),
      businessName: '',
      province: 'Ontario',
      currency: 'CAD',
      monthlyBudget: 0,
      avatarBytes: _avatarBytes,
      updatedAt: DateTime.now(),
    );

    try {
      await ref.read(profileRepositoryProvider).saveUserProfile(profile);
      ref.read(settingsPreferencesProvider).setBusinessExpense(_isBusiness);

      if (!mounted) return;
      widget.onSaved();
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(
        SnackBar(content: Text('Could not save profile: $error')),
      );
    }
  }

  String? _emailValidator(String? value) {
    final email = value?.trim() ?? '';
    if (email.isEmpty) return null; // Optional during onboarding
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      return 'Enter a valid email address';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final hasName = _nameController.text.trim().isNotEmpty;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500),
        child: Form(
          key: _formKey,
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
                  children: [
                    Text(
                      'Welcome to ReceiptVault',
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: AppColors.onPrimary,
                          ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Set up your profile to get started',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: AppColors.mutedText,
                          ),
                    ),
                    const SizedBox(height: 32),
                    Center(
                      child: Column(
                        children: [
                          Stack(
                            alignment: Alignment.bottomRight,
                            children: [
                              InkWell(
                                onTap: _viewFullAvatar,
                                borderRadius: BorderRadius.circular(999),
                                child: ProfileAvatar(
                                  avatarBytes: _avatarBytes,
                                  initials: initialsForName(
                                    _nameController.text.isEmpty
                                        ? 'AJ'
                                        : _nameController.text,
                                  ),
                                  radius: 54,
                                ),
                              ),
                              IconButton.filled(
                                tooltip: 'Choose profile photo',
                                onPressed: _pickAvatar,
                                style: IconButton.styleFrom(
                                  backgroundColor: AppColors.primary,
                                  foregroundColor: AppColors.onPrimary,
                                ),
                                icon: const Icon(Icons.photo_camera_rounded),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'Profile photo (optional)',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.mutedText,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 32),
                    TextFormField(
                      controller: _nameController,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Display Name',
                        border: OutlineInputBorder(),
                      ),
                      validator: (value) =>
                          value == null || value.trim().isEmpty
                              ? 'Display name is required'
                              : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _emailController,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      decoration: const InputDecoration(
                        labelText: 'Email Address (optional)',
                        border: OutlineInputBorder(),
                      ),
                      validator: _emailValidator,
                    ),
                    const SizedBox(height: 24),
                    const Text(
                      'Default Expense Mode',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.onPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SegmentedButton<bool>(
                      showSelectedIcon: false,
                      style: ButtonStyle(
                        padding: const WidgetStatePropertyAll(
                          EdgeInsets.symmetric(vertical: 12),
                        ),
                        backgroundColor: WidgetStateProperty.resolveWith(
                          (states) => states.contains(WidgetState.selected)
                              ? AppColors.primaryContainer
                              : AppColors.appSurface,
                        ),
                        foregroundColor:
                            const WidgetStatePropertyAll(AppColors.onPrimary),
                        side: const WidgetStatePropertyAll(
                          BorderSide(color: AppColors.border),
                        ),
                      ),
                      segments: const [
                        ButtonSegment(
                          value: false,
                          label: Text('Personal'),
                          icon: Icon(Icons.person_outline_rounded),
                        ),
                        ButtonSegment(
                          value: true,
                          label: Text('Business'),
                          icon: Icon(Icons.work_outline_rounded),
                        ),
                      ],
                      selected: {_isBusiness},
                      onSelectionChanged: (selection) =>
                          setState(() => _isBusiness = selection.first),
                    ),
                  ],
                ),
              ),
              Container(
                decoration: const BoxDecoration(
                  color: AppColors.card,
                  border: Border(top: BorderSide(color: AppColors.border)),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 24, vertical: 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FilledButton(
                          onPressed: (!hasName || _saving) ? null : _save,
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: AppColors.onPrimary,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: _saving
                              ? const SizedBox.square(
                                  dimension: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: AppColors.onPrimary,
                                  ),
                                )
                              : const Text(
                                  'Create Profile',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 14,
                                  ),
                                ),
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: _saving ? null : widget.onSaved,
                          child: const Text('Skip for now'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

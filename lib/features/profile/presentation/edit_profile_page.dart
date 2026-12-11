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
import 'package:receipt_vault_v2/shared/widgets/full_picture_viewer.dart';
import 'package:receipt_vault_v2/shared/widgets/image_framer_dialog.dart';
import 'package:uuid/uuid.dart';

class EditProfilePage extends ConsumerWidget {
  const EditProfilePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(userProfileProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Edit Profile'),
        leading: IconButton(
          tooltip: 'Back',
          onPressed: () => context.go('/dashboard'),
          icon: const Icon(Icons.arrow_back_rounded),
        ),
      ),
      body: profile.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stackTrace) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('Could not load profile: $error'),
          ),
        ),
        data: (user) => _ProfileForm(
          profile:
              user ??
              UserProfile(
                id: const Uuid().v4(),
                fullName: '',
                email: '',
                businessName: '',
                province: 'Ontario',
                currency: 'CAD',
                monthlyBudget: 0,
                updatedAt: DateTime.now(),
              ),
          onSaved: () => context.go('/dashboard'),
        ),
      ),
    );
  }
}

class _ProfileForm extends ConsumerStatefulWidget {
  const _ProfileForm({required this.profile, required this.onSaved});

  final UserProfile profile;
  final VoidCallback onSaved;

  @override
  ConsumerState<_ProfileForm> createState() => _ProfileFormState();
}

class _ProfileFormState extends ConsumerState<_ProfileForm> {
  static const _provinces = [
    'Ontario',
    'Alberta',
    'British Columbia',
    'Quebec',
    'Nova Scotia',
  ];

  final _formKey = GlobalKey<FormState>();
  final _picker = ImagePicker();
  late final TextEditingController _nameController;
  late final TextEditingController _emailController;
  late final TextEditingController _businessController;
  late final TextEditingController _budgetController;
  late String _province;
  late String _currency;
  Uint8List? _avatarBytes;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.profile.fullName);
    _emailController = TextEditingController(text: widget.profile.email);
    _businessController = TextEditingController(
      text: widget.profile.businessName,
    );
    _budgetController = TextEditingController(
      text: widget.profile.monthlyBudget == 0
          ? ''
          : widget.profile.monthlyBudget.toStringAsFixed(2),
    );
    _province = _provinces.contains(widget.profile.province)
        ? widget.profile.province
        : _provinces.first;
    _currency = widget.profile.currency == 'USD' ? 'USD' : 'CAD';
    _avatarBytes = widget.profile.avatarBytes;

    _nameController.addListener(_onFieldChanged);
    _emailController.addListener(_onFieldChanged);
    _businessController.addListener(_onFieldChanged);
    _budgetController.addListener(_onFieldChanged);
  }

  void _onFieldChanged() {
    if (mounted) setState(() {});
  }

  bool get _isDirty {
    final initialBudget = widget.profile.monthlyBudget == 0
        ? ''
        : widget.profile.monthlyBudget.toStringAsFixed(2);
    final nameChanged = _nameController.text.trim() != widget.profile.fullName;
    final emailChanged = _emailController.text.trim() != widget.profile.email;
    final businessChanged =
        _businessController.text.trim() != widget.profile.businessName;
    final budgetChanged = _budgetController.text.trim() != initialBudget;
    final provinceChanged = _province != widget.profile.province;
    final currencyChanged = _currency != widget.profile.currency;
    final avatarChanged = _avatarBytes != null &&
        !_listEquals(_avatarBytes, widget.profile.avatarBytes);

    return nameChanged ||
        emailChanged ||
        businessChanged ||
        budgetChanged ||
        provinceChanged ||
        currencyChanged ||
        avatarChanged;
  }

  bool _listEquals(Uint8List? a, Uint8List? b) {
    if (a == null && b == null) return true;
    if (a == null || b == null) return false;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  void dispose() {
    _nameController.removeListener(_onFieldChanged);
    _emailController.removeListener(_onFieldChanged);
    _businessController.removeListener(_onFieldChanged);
    _budgetController.removeListener(_onFieldChanged);
    _nameController.dispose();
    _emailController.dispose();
    _businessController.dispose();
    _budgetController.dispose();
    super.dispose();
  }

  Future<void> _pickAvatar() async {
    final currentAvatar = _avatarBytes ?? widget.profile.avatarBytes;
    final hasAvatar = currentAvatar != null && currentAvatar.isNotEmpty;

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
                'Change Profile Photo',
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
            SnackBar(
              content: Text('Could not set profile photo: $error'),
            ),
          );
      }
    }
  }

  void _viewFullAvatar() {
    final avatar = _avatarBytes ?? widget.profile.avatarBytes;
    if (avatar != null && avatar.isNotEmpty) {
      FullPictureViewer.show(
        context,
        imageBytes: avatar,
        title: 'Profile Photo',
        onFrameAdjust: () async {
          final framed = await ImageFramerDialog.show(
            context,
            imageBytes: avatar,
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
    final budget = double.tryParse(_budgetController.text.trim()) ?? 0;
    final profile = widget.profile.copyWith(
      fullName: _nameController.text.trim(),
      email: _emailController.text.trim(),
      businessName: _businessController.text.trim(),
      province: _province,
      currency: _currency,
      monthlyBudget: budget,
      avatarBytes: Value(_avatarBytes ?? widget.profile.avatarBytes),
      updatedAt: DateTime.now(),
    );

    try {
      await ref.read(profileRepositoryProvider).saveUserProfile(profile);
      if (!mounted) return;
      widget.onSaved();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Profile saved to local vault')),
        );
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
    if (email.isEmpty) return 'Email is required';
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      return 'Enter a valid email address';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: Form(
          key: _formKey,
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                  children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          children: [
                            Stack(
                              alignment: Alignment.bottomRight,
                              children: [
                                InkWell(
                                  onTap: _viewFullAvatar,
                                  borderRadius: BorderRadius.circular(999),
                                  child: ProfileAvatar(
                                    avatarBytes:
                                        _avatarBytes ?? widget.profile.avatarBytes,
                                    initials: initialsForName(
                                      _nameController.text.isEmpty
                                          ? widget.profile.fullName
                                          : _nameController.text,
                                    ),
                                    radius: 46,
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
                            const SizedBox(height: 8),
                            Text(
                              'Profile photo (tap to view full picture)',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: AppColors.mutedText,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Personal details',
                              style: theme.textTheme.titleMedium,
                            ),
                            const SizedBox(height: 18),
                            TextFormField(
                              controller: _nameController,
                              textCapitalization: TextCapitalization.words,
                              decoration: const InputDecoration(
                                labelText: 'Full Name',
                                border: OutlineInputBorder(),
                              ),
                              validator: (value) =>
                                  value == null || value.trim().isEmpty
                                  ? 'Full name is required'
                                  : null,
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _emailController,
                              keyboardType: TextInputType.emailAddress,
                              autofillHints: const [AutofillHints.email],
                              decoration: const InputDecoration(
                                labelText: 'Email',
                                border: OutlineInputBorder(),
                              ),
                              validator: _emailValidator,
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _businessController,
                              textCapitalization: TextCapitalization.words,
                              decoration: const InputDecoration(
                                labelText:
                                    'Business / Household Name (optional)',
                                border: OutlineInputBorder(),
                              ),
                            ),
                            const SizedBox(height: 14),
                            DropdownButtonFormField<String>(
                              initialValue: _province,
                              decoration: const InputDecoration(
                                labelText: 'Province / Tax Rate',
                                border: OutlineInputBorder(),
                              ),
                              items: const [
                                DropdownMenuItem(
                                  value: 'Ontario',
                                  child: Text('Ontario — 13%'),
                                ),
                                DropdownMenuItem(
                                  value: 'Alberta',
                                  child: Text('Alberta — 5%'),
                                ),
                                DropdownMenuItem(
                                  value: 'British Columbia',
                                  child: Text('BC — 12%'),
                                ),
                                DropdownMenuItem(
                                  value: 'Quebec',
                                  child: Text('Quebec — 14.975%'),
                                ),
                                DropdownMenuItem(
                                  value: 'Nova Scotia',
                                  child: Text('Nova Scotia — 15%'),
                                ),
                              ],
                              onChanged: (value) {
                                if (value != null) {
                                  setState(() => _province = value);
                                }
                              },
                            ),
                            const SizedBox(height: 14),
                            DropdownButtonFormField<String>(
                              initialValue: _currency,
                              decoration: const InputDecoration(
                                labelText: 'Currency',
                                border: OutlineInputBorder(),
                              ),
                              items: const [
                                DropdownMenuItem(
                                    value: 'CAD', child: Text('CAD')),
                                DropdownMenuItem(
                                    value: 'USD', child: Text('USD')),
                              ],
                              onChanged: (value) {
                                if (value != null) {
                                  setState(() => _currency = value);
                                }
                              },
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _budgetController,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              decoration: InputDecoration(
                                labelText: 'Monthly Budget Target',
                                prefixText:
                                    _currency == 'CAD' ? 'CA\$ ' : 'US\$ ',
                                border: const OutlineInputBorder(),
                              ),
                              validator: (value) {
                                final text = value?.trim() ?? '';
                                if (text.isEmpty) return null;
                                final amount = double.tryParse(text);
                                if (amount == null || amount < 0) {
                                  return 'Enter a valid non-negative amount';
                                }
                                return null;
                              },
                            ),
                          ],
                        ),
                      ),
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
                    padding: const EdgeInsets.all(16),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: (!_isDirty || _saving) ? null : _save,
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
                                'Save Profile Changes',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14,
                                ),
                              ),
                      ),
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

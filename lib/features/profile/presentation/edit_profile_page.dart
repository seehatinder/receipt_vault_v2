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
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _businessController.dispose();
    _budgetController.dispose();
    super.dispose();
  }

  Future<void> _pickAvatar() async {
    try {
      final image = await _picker.pickImage(source: ImageSource.gallery);
      if (image == null) return;
      final bytes = await image.readAsBytes();
      if (mounted) setState(() => _avatarBytes = bytes);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not select profile photo: $error')),
        );
      }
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
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      Stack(
                        alignment: Alignment.bottomRight,
                        children: [
                          ProfileAvatar(
                            avatarBytes:
                                _avatarBytes ?? widget.profile.avatarBytes,
                            initials: initialsForName(
                              _nameController.text.isEmpty
                                  ? widget.profile.fullName
                                  : _nameController.text,
                            ),
                            radius: 46,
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
                        'Profile photo',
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
                          labelText: 'Business / Household Name (optional)',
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
                          if (value != null) setState(() => _province = value);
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
                          DropdownMenuItem(value: 'CAD', child: Text('CAD')),
                          DropdownMenuItem(value: 'USD', child: Text('USD')),
                        ],
                        onChanged: (value) {
                          if (value != null) setState(() => _currency = value);
                        },
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _budgetController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Monthly Budget Target',
                          prefixText: _currency == 'CAD' ? 'CA\$ ' : 'US\$ ',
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
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _saving ? null : _save,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: AppColors.onPrimary,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
                child: _saving
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Save Profile Changes'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

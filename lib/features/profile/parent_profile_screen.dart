import 'package:flutter/material.dart';

import '../../core/constants/relationships.dart';
import '../../core/localization/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_shell.dart';
import '../../core/widgets/child_avatar.dart';
import '../../providers/app_state_provider.dart';
import '../settings/change_avatar_screen.dart';

/// Settings profile for the signed-in parent.
class ParentProfileScreen extends StatefulWidget {
  const ParentProfileScreen({super.key, this.state});

  final AppStateProvider? state;

  @override
  State<ParentProfileScreen> createState() => _ParentProfileScreenState();
}

class _ParentProfileScreenState extends State<ParentProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _relationshipOtherController = TextEditingController();

  String? _relationship;
  bool _saving = false;
  bool _initialized = false;
  String? _error;

  AppStateProvider get _provider => widget.state ?? AppStateProvider.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _provider.refreshParentProfile();
      if (!mounted) return;
      _applyProfile();
    });
  }

  void _applyProfile() {
    final profile = _provider.parentProfile;
    if (profile == null) return;
    _nameController.text = profile.fullName;
    _relationship = CaregiverRelationships.isValid(profile.relationship)
        ? profile.relationship
        : null;
    _relationshipOtherController.text = profile.relationshipOther;
    setState(() => _initialized = true);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _relationshipOtherController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) return;
    if (_relationship == CaregiverRelationships.otherCaregiverValue &&
        _relationshipOtherController.text.trim().isEmpty) {
      setState(
        () => _error = NurtureLanguage.t(
          'Please specify your relationship.',
          'براہ کرم اپنا رشتہ بیان کریں۔',
        ),
      );
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      await _provider.updateParentProfile(
        fullName: _nameController.text,
        relationship: _relationship ?? CaregiverRelationships.unspecifiedValue,
        relationshipOther:
            _relationship == CaregiverRelationships.otherCaregiverValue
            ? _relationshipOtherController.text
            : '',
      );

      if (!mounted) return;
      setState(() {
        _saving = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            NurtureLanguage.t('Profile saved.', 'پروفائل محفوظ ہو گیا۔'),
          ),
        ),
      );
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = err.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = _provider;
    return AnimatedBuilder(
      animation: Listenable.merge([provider, NurtureLanguage.localeNotifier]),
      builder: (context, _) {
        final profile = provider.parentProfile;
        if (!provider.isLoaded) {
          return const AppShellScaffold(
            title: 'Profile',
            body: Center(child: CircularProgressIndicator()),
          );
        }

        if (!_initialized && profile != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && !_initialized) _applyProfile();
          });
        }

        return AppShellScaffold(
          title: NurtureLanguage.t('My Profile', 'میرا پروفائل'),
          body: Form(
            key: _formKey,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        children: [
                          ChildAvatar(
                            avatarId: profile?.avatarId ?? 'bear',
                            radius: 44,
                            defaultIcon: Icons.person_rounded,
                          ),
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: _saving || profile == null
                                ? null
                                : () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          ChangeAvatarScreen(state: provider),
                                    ),
                                  ),
                            icon: const Icon(Icons.face_rounded, size: 18),
                            label: Text(
                              NurtureLanguage.t(
                                'Change Avatar',
                                'اوتار تبدیل کریں',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextFormField(
                            key: const Key('profile-full-name'),
                            controller: _nameController,
                            maxLength: 100,
                            textCapitalization: TextCapitalization.words,
                            validator: (value) {
                              final name = (value ?? '').trim();
                              if (name.isEmpty) {
                                return NurtureLanguage.t(
                                  'Please enter your full name.',
                                  'براہ کرم اپنا پورا نام درج کریں۔',
                                );
                              }
                              return null;
                            },
                            decoration: InputDecoration(
                              labelText: NurtureLanguage.t(
                                'Full name',
                                'پورا نام',
                              ),
                              prefixIcon: const Icon(Icons.person_outline),
                            ),
                          ),
                          const SizedBox(height: 6),
                          TextFormField(
                            initialValue:
                                profile?.email ??
                                provider.parentProfile?.email ??
                                '',
                            readOnly: true,
                            decoration: InputDecoration(
                              labelText: NurtureLanguage.t(
                                'Email address',
                                'ای میل پتہ',
                              ),
                              prefixIcon: const Icon(Icons.email_outlined),
                              helperText: NurtureLanguage.t(
                                'Email cannot be changed here.',
                                'ای میل یہاں تبدیل نہیں ہو سکتا۔',
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          DropdownButtonFormField<String>(
                            key: const Key('profile-relationship'),
                            initialValue: _relationship,
                            decoration: InputDecoration(
                              labelText: NurtureLanguage.t(
                                'Relationship with child',
                                'بچے کے ساتھ رشتہ',
                              ),
                              prefixIcon: const Icon(
                                Icons.family_restroom_rounded,
                              ),
                            ),
                            items: [
                              for (final option
                                  in CaregiverRelationships.options)
                                DropdownMenuItem(
                                  value: option.value,
                                  child: Text(option.label()),
                                ),
                            ],
                            onChanged: (value) {
                              if (value != null) {
                                setState(() => _relationship = value);
                              }
                            },
                          ),
                          if (_relationship ==
                              CaregiverRelationships.otherCaregiverValue) ...[
                            const SizedBox(height: 14),
                            TextFormField(
                              key: const Key('profile-relationship-other'),
                              controller: _relationshipOtherController,
                              maxLength: 60,
                              decoration: InputDecoration(
                                labelText: NurtureLanguage.t(
                                  'Please specify the relationship',
                                  'براہ کرم رشتہ بیان کریں',
                                ),
                                prefixIcon: const Icon(Icons.edit_outlined),
                              ),
                            ),
                          ],
                          if (provider.profileError != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              provider.profileError!,
                              style: const TextStyle(
                                color: AppTheme.moderateColor,
                                fontSize: 12,
                              ),
                            ),
                          ],
                          if (_error != null) ...[
                            const SizedBox(height: 10),
                            Text(
                              _error!,
                              style: const TextStyle(color: AppTheme.highColor),
                            ),
                          ],
                          const SizedBox(height: 18),
                          FilledButton(
                            key: const Key('profile-save'),
                            onPressed: _saving || !_initialized ? null : _save,
                            child: _saving
                                ? const SizedBox(
                                    height: 20,
                                    width: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : Text(
                                    NurtureLanguage.t(
                                      'Save Profile',
                                      'پروفائل محفوظ کریں',
                                    ),
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

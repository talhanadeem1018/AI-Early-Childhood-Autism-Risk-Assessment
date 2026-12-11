import 'package:flutter/material.dart';

import '../../core/constants/relationships.dart';
import '../../core/localization/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/age_utils.dart';
import '../../core/utils/validators.dart';
import '../../core/widgets/app_shell.dart';
import '../../core/widgets/child_avatar.dart';
import '../../providers/app_state_provider.dart';

class AddChildProfileScreen extends StatefulWidget {
  const AddChildProfileScreen({super.key, this.state});

  final AppStateProvider? state;

  @override
  State<AddChildProfileScreen> createState() => _AddChildProfileScreenState();
}

class _AddChildProfileScreenState extends State<AddChildProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _relationshipOtherController = TextEditingController();

  DateTime? _dob;
  String _gender = 'prefer_not_to_say';
  String? _relationship;
  String? _avatarId;
  bool _saving = false;
  String? _error;
  Map<String, dynamic>? _serverAge;
  bool _ageLoading = false;
  String? _ageError;

  @override
  void dispose() {
    _nameController.dispose();
    _relationshipOtherController.dispose();
    super.dispose();
  }

  Widget _avatarPicker() {
    return Column(
      children: [
        if (_avatarId != null)
          ChildAvatar(radius: 46, avatarId: _avatarId)
        else
          const CircleAvatar(radius: 46, child: Icon(Icons.shuffle, size: 36)),
        const SizedBox(height: 8),
        Text(
          NurtureLanguage.t(
            'Choose an avatar (optional)',
            'اوتار منتخب کریں (اختیاری)',
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          alignment: WrapAlignment.center,
          children: [
            for (final id in ChildAvatar.validAvatars)
              Semantics(
                button: true,
                selected: _avatarId == id,
                label: id,
                child: InkWell(
                  borderRadius: BorderRadius.circular(40),
                  onTap: _saving ? null : () => setState(() => _avatarId = id),
                  child: Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: _avatarId == id
                            ? AppTheme.primaryTeal
                            : Colors.transparent,
                        width: 3,
                      ),
                    ),
                    child: ChildAvatar(
                      avatarId: id,
                      radius: 27,
                      showBorder: false,
                    ),
                  ),
                ),
              ),
          ],
        ),
        TextButton.icon(
          onPressed: _saving || _avatarId == null
              ? null
              : () => setState(() => _avatarId = null),
          icon: const Icon(Icons.shuffle),
          label: Text(
            NurtureLanguage.t('Assign automatically', 'خودکار انتخاب'),
          ),
        ),
        if (_avatarId == null)
          Text(
            NurtureLanguage.t(
              'A random avatar will be assigned when saved.',
              'محفوظ کرنے پر ایک اوتار خودکار طور پر منتخب ہوگا۔',
            ),
            textAlign: TextAlign.center,
          ),
      ],
    );
  }

  Future<void> _pickDob() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final first = AgeUtils.subtractMonths(today, 60);
    final picked = await showDatePicker(
      context: context,
      initialDate: _dob ?? AgeUtils.subtractMonths(today, 24),
      firstDate: first,
      lastDate: today,
      helpText: NurtureLanguage.t(
        'Select Child Date of Birth (0–60 months)',
        'بچے کی تاریخِ پیدائش منتخب کریں (0–60 ماہ)',
      ),
    );
    if (picked != null) {
      setState(() => _dob = DateUtils.dateOnly(picked));
      await _refreshServerAge();
    }
  }

  /// Confirms the stored age group with the backend age calculator, which is
  /// the same source the assessment questionnaire uses for eligibility.
  Future<void> _refreshServerAge() async {
    final dob = _dob;
    if (dob == null) {
      setState(() {
        _serverAge = null;
        _ageError = null;
      });
      return;
    }
    setState(() {
      _ageLoading = true;
      _ageError = null;
    });
    try {
      final data = await (widget.state ?? AppStateProvider.instance)
          .calculateChildAgeOnServer(dob);
      if (!mounted) return;
      setState(() {
        _serverAge = data;
        _ageLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _serverAge = null;
        _ageError = NurtureLanguage.t(
          'Server age check unavailable. Your date of birth is still validated on the device.',
          'سرور سے عمر کی تصدیق دستیاب نہیں۔ آپ کی تاریخِ پیدائش ڈیوائس پر تصدیق کی جاتی ہے۔',
        );
        _ageLoading = false;
      });
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final dobErr = Validators.childDob(_dob);
    if (_relationship == null) {
      setState(
        () => _error = NurtureLanguage.t(
          'Please select your relationship with the child.',
          'براہ کرم بچے کے ساتھ اپنا رشتہ منتخب کریں۔',
        ),
      );
      return;
    }
    if (_relationship == CaregiverRelationships.otherCaregiverValue &&
        _relationshipOtherController.text.trim().isEmpty) {
      setState(
        () => _error = NurtureLanguage.t(
          'Please specify your relationship with the child.',
          'براہ کرم بچے کے ساتھ اپنا رشتہ بیان کریں۔',
        ),
      );
      return;
    }
    if (!_formKey.currentState!.validate() || dobErr != null) {
      setState(() => _error = dobErr);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await (widget.state ?? AppStateProvider.instance).addChildProfile(
        childName: _nameController.text.trim(),
        dateOfBirth: _dob!,
        gender: _gender,
        relationship: _relationship ?? CaregiverRelationships.unspecifiedValue,
        relationshipOther: _relationshipOtherController.text.trim(),
        avatarId: _avatarId,
      );
      if (!mounted) return;
      Navigator.pop(context);
    } catch (err) {
      if (!mounted) return;
      setState(() => _error = err.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    Directionality.of(context);
    return AppShellScaffold(
      title: NurtureLanguage.t('Add Child Profile', 'بچے کا پروفائل شامل کریں'),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _avatarPicker(),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextFormField(
                          key: const Key('child-name-field'),
                          controller: _nameController,
                          validator: Validators.childName,
                          decoration: InputDecoration(
                            labelText: NurtureLanguage.t(
                              'Child Full Name *',
                              'بچے کا پورا نام *',
                            ),
                            prefixIcon: const Icon(Icons.badge_outlined),
                          ),
                        ),
                        const SizedBox(height: 14),
                        InkWell(
                          key: const Key('child-dob-picker'),
                          onTap: _pickDob,
                          borderRadius: BorderRadius.circular(14),
                          child: InputDecorator(
                            decoration: InputDecoration(
                              labelText: NurtureLanguage.t(
                                'Date of Birth (0–60 months) *',
                                'تاریخِ پیدائش (0–60 ماہ) *',
                              ),
                              prefixIcon: const Icon(Icons.cake_outlined),
                            ),
                            child: Text(
                              _dob == null
                                  ? NurtureLanguage.t(
                                      'Tap to select date',
                                      'تاریخ منتخب کرنے کے لیے ٹیپ کریں',
                                    )
                                  : '${_dob!.year}-${_dob!.month.toString().padLeft(2, '0')}-${_dob!.day.toString().padLeft(2, '0')} (${AgeUtils.localizedAgeLabel(_dob!, isUrdu: NurtureLanguage.isUrdu)})',
                            ),
                          ),
                        ),
                        if (_ageLoading)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(
                              top: 6,
                              start: 4,
                            ),
                            child: Text(
                              NurtureLanguage.t(
                                'Checking age with the server…',
                                'سرور سے عمر کی تصدیق ہو رہی ہے…',
                              ),
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppTheme.textMuted,
                              ),
                            ),
                          )
                        else if (_serverAge != null)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(
                              top: 6,
                              start: 4,
                            ),
                            child: Text(
                              NurtureLanguage.t(
                                'Server age: ${_serverAge!['total_months'] ?? 0} completed months • ${_serverAge!['age_group'] ?? ''}',
                                'سرور کے مطابق عمر: ${_serverAge!['total_months'] ?? 0} مکمل ماہ • ${AgeUtils.normalizeAgeGroup(_serverAge!['age_group']?.toString()).replaceAll('months', 'ماہ')}',
                              ),
                              key: const Key('server-age-label'),
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.primaryTeal,
                              ),
                            ),
                          )
                        else if (_ageError != null)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(
                              top: 6,
                              start: 4,
                            ),
                            child: Text(
                              _ageError!,
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppTheme.textMuted,
                              ),
                            ),
                          ),
                        const SizedBox(height: 14),
                        DropdownButtonFormField<String>(
                          initialValue: _gender,
                          decoration: InputDecoration(
                            labelText: NurtureLanguage.t('Gender', 'جنس'),
                            prefixIcon: const Icon(Icons.wc_rounded),
                          ),
                          items: [
                            DropdownMenuItem(
                              value: 'male',
                              child: Text(NurtureLanguage.t('Male', 'لڑکا')),
                            ),
                            DropdownMenuItem(
                              value: 'female',
                              child: Text(NurtureLanguage.t('Female', 'لڑکی')),
                            ),
                            DropdownMenuItem(
                              value: 'prefer_not_to_say',
                              child: Text(
                                NurtureLanguage.t(
                                  'Prefer not to say',
                                  'بتانا نہیں چاہتے',
                                ),
                              ),
                            ),
                          ],
                          onChanged: (v) {
                            if (v != null) setState(() => _gender = v);
                          },
                        ),
                        const SizedBox(height: 14),
                        DropdownButtonFormField<String>(
                          key: const Key('child-relationship-dropdown'),
                          initialValue: _relationship,
                          decoration: InputDecoration(
                            labelText: NurtureLanguage.t(
                              'Your Relationship',
                              'آپ کا رشتہ',
                            ),
                            prefixIcon: const Icon(
                              Icons.family_restroom_rounded,
                            ),
                          ),
                          items: [
                            for (final option in CaregiverRelationships.options)
                              DropdownMenuItem(
                                value: option.value,
                                child: Text(option.label()),
                              ),
                          ],
                          onChanged: (v) {
                            if (v != null) setState(() => _relationship = v);
                          },
                        ),
                        if (_relationship ==
                            CaregiverRelationships.otherCaregiverValue) ...[
                          const SizedBox(height: 14),
                          TextFormField(
                            key: const Key('child-relationship-other'),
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
                        if (_error != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            _error!,
                            style: const TextStyle(color: AppTheme.highColor),
                          ),
                        ],
                        const SizedBox(height: 18),
                        FilledButton(
                          key: const Key('save-child-btn'),
                          onPressed: _saving ? null : _save,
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
                                    'Save Child Profile',
                                    'بچے کا پروفائل محفوظ کریں',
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
      ),
    );
  }
}

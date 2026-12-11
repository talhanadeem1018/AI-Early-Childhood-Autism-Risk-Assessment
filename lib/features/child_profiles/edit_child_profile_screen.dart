import 'package:flutter/material.dart';

import '../../core/constants/relationships.dart';
import '../../core/localization/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/age_utils.dart';
import '../../core/utils/validators.dart';
import '../../core/widgets/app_shell.dart';
import '../../core/widgets/child_avatar.dart';
import '../../models/child_profile.dart';
import '../../providers/app_state_provider.dart';

class EditChildProfileScreen extends StatefulWidget {
  const EditChildProfileScreen({super.key, required this.child, this.state});

  final ChildProfile child;
  final AppStateProvider? state;

  @override
  State<EditChildProfileScreen> createState() => _EditChildProfileScreenState();
}

class _EditChildProfileScreenState extends State<EditChildProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _relationshipOtherController;

  late DateTime _dob;
  late String _gender;
  late String _relationship;
  late String _avatarId;
  bool _saving = false;
  String? _error;
  Map<String, dynamic>? _serverAge;
  bool _ageLoading = false;
  String? _ageError;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.child.childName);
    _relationshipOtherController = TextEditingController(
      text: widget.child.relationshipOther,
    );
    _avatarId = widget.child.avatarId;
    _dob = widget.child.dateOfBirth;
    _gender = widget.child.gender;
    _relationship = CaregiverRelationships.isValid(widget.child.relationship)
        ? widget.child.relationship
        : CaregiverRelationships.unspecifiedValue;
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshServerAge());
  }

  /// Confirms the stored age group with the backend age calculator, which is
  /// the same source the assessment questionnaire uses for eligibility.
  Future<void> _refreshServerAge() async {
    if (!mounted) return;
    setState(() {
      _ageLoading = true;
      _ageError = null;
    });
    try {
      final data = await (widget.state ?? AppStateProvider.instance)
          .calculateChildAgeOnServer(_dob);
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
          'Server age check unavailable. The date of birth is still validated on the device.',
          'سرور سے عمر کی تصدیق دستیاب نہیں۔ تاریخِ پیدائش ڈیوائس پر تصدیق کی جاتی ہے۔',
        );
        _ageLoading = false;
      });
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _relationshipOtherController.dispose();
    super.dispose();
  }

  Widget _avatarPicker() {
    return Column(
      children: [
        ChildAvatar(radius: 46, avatarId: _avatarId),
        const SizedBox(height: 8),
        Text(NurtureLanguage.t('Choose an avatar', 'اوتار منتخب کریں')),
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
      ],
    );
  }

  Future<void> _pickDob() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: _dob,
      firstDate: AgeUtils.subtractMonths(today, 60),
      lastDate: today,
    );
    if (mounted && picked != null) {
      setState(() => _dob = DateUtils.dateOnly(picked));
      await _refreshServerAge();
    }
  }

  Future<void> _save() async {
    if (_saving) return;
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
    final dobErr = Validators.childDob(_dob);
    if (!_formKey.currentState!.validate() || dobErr != null) {
      setState(() => _error = dobErr);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await (widget.state ?? AppStateProvider.instance).updateChildProfile(
        widget.child.copyWith(
          childName: _nameController.text.trim(),
          dateOfBirth: _dob,
          gender: _gender,
          relationship: _relationship,
          relationshipOther: _relationshipOtherController.text.trim(),
        ),
        avatarId: _avatarId == widget.child.avatarId ? null : _avatarId,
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

  Future<void> _confirmDelete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          NurtureLanguage.t(
            'Delete Child Profile?',
            'بچے کا پروفائل حذف کریں؟',
          ),
        ),
        content: Text(
          NurtureLanguage.t(
            'Deleting ${widget.child.childName} will permanently remove all assessments, observations, screen-time logs, activities, and reports linked to this profile.',
            '${widget.child.childName} کو حذف کرنے سے اس پروفائل سے منسلک تمام اسیسمنٹس، مشاہدات، اسکرین ٹائم، سرگرمیاں اور رپورٹس مستقل طور پر حذف ہو جائیں گی۔',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(NurtureLanguage.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: AppTheme.highColor),
            child: Text(
              NurtureLanguage.t('Delete Permanently', 'مستقل طور پر حذف کریں'),
            ),
          ),
        ],
      ),
    );
    if (ok == true) {
      await (widget.state ?? AppStateProvider.instance).deleteChildProfile(
        widget.child.id,
      );
      if (mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    Directionality.of(context);
    return AppShellScaffold(
      title: NurtureLanguage.t(
        'Edit Child Profile',
        'بچے کا پروفائل تبدیل کریں',
      ),
      actions: [
        IconButton(
          tooltip: NurtureLanguage.t(
            'Delete child profile',
            'بچے کا پروفائل حذف کریں',
          ),
          onPressed: _saving ? null : _confirmDelete,
          icon: const Icon(Icons.delete_outline, color: AppTheme.highColor),
        ),
      ],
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
                          controller: _nameController,
                          validator: Validators.childName,
                          decoration: InputDecoration(
                            labelText: NurtureLanguage.t(
                              'Child Full Name *',
                              'بچے کا پورا نام *',
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        InkWell(
                          onTap: _pickDob,
                          child: InputDecorator(
                            decoration: InputDecoration(
                              labelText: NurtureLanguage.t(
                                'Date of Birth (0–60 months)',
                                'تاریخِ پیدائش (0–60 ماہ)',
                              ),
                            ),
                            child: Text(
                              '${_dob.year}-${_dob.month.toString().padLeft(2, '0')}-${_dob.day.toString().padLeft(2, '0')} (${AgeUtils.localizedAgeLabel(_dob, isUrdu: NurtureLanguage.isUrdu)})',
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
                                'Server age: ${_serverAge!['total_months'] ?? 0} completed months • ${NurtureLanguage.isUrdu ? AgeUtils.normalizeAgeGroup(_serverAge!['age_group']?.toString()).replaceAll('months', '\u0645\u0627\u06BE') : (_serverAge!['age_group'] ?? '')}',
                                'سرور کے مطابق عمر: ${_serverAge!['total_months'] ?? 0} مکمل ماہ • ${NurtureLanguage.isUrdu ? AgeUtils.normalizeAgeGroup(_serverAge!['age_group']?.toString()).replaceAll('months', '\u0645\u0627\u06BE') : (_serverAge!['age_group'] ?? '')}',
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
                                    'Save Changes',
                                    'تبدیلیاں محفوظ کریں',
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

import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../providers/app_state_provider.dart';

/// Selects a bundled avatar and persists its ID through the backend.
class ChangeAvatarScreen extends StatefulWidget {
  const ChangeAvatarScreen({super.key, this.state});

  final AppStateProvider? state;

  AppStateProvider get _provider => state ?? AppStateProvider.instance;

  @override
  State<ChangeAvatarScreen> createState() => _ChangeAvatarScreenState();
}

class _ChangeAvatarScreenState extends State<ChangeAvatarScreen> {
  /// The animal avatar PNG files available in ``assets/avatars/``.
  /// ``rabbit`` is requested by the design but no ``rabbit.png`` was present
  /// in the extracted ``animal_avatars`` folder, so it is intentionally
  /// omitted until the file is added.
  static const List<String> _animals = <String>[
    'bear',
    'deer',
    'elephant',
    'fox',
    'giraffe',
    'koala',
    'lion',
    'monkey',
    'owl',
    'panda',
    'penguin',
  ];

  String? _selected;
  String? _initialSelected;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final current = widget._provider.parentProfile?.avatarId;
    _initialSelected = _animals.contains(current) ? current : 'bear';
    _selected = _initialSelected;
  }

  bool get _canConfirm => _selected != null && _selected != _initialSelected;

  Future<void> _confirm() async {
    if (_saving || !_canConfirm) return;
    setState(() => _saving = true);
    try {
      await widget._provider.updateParentProfile(avatarId: _selected!);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            NurtureLanguage.t('Avatar updated.', 'اواتار تبدیل ہو گیا۔'),
          ),
        ),
      );
      Navigator.of(context).pop();
    } catch (err) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            NurtureLanguage.t(
              'Could not save avatar: $err',
              'اواتار محفوظ نہیں ہو سکا۔',
            ),
          ),
          backgroundColor: AppTheme.highColor,
        ),
      );
    }
  }

  Widget _avatarItem(String animal) {
    final isSelected = _selected == animal;
    return Semantics(
      button: true,
      label: '${animal[0].toUpperCase()}${animal.substring(1)} avatar',
      selected: isSelected,
      child: GestureDetector(
        onTap: _saving ? null : () => setState(() => _selected = animal),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: isSelected
                    ? Border.all(color: AppTheme.primaryTeal, width: 3)
                    : Border.all(color: AppTheme.borderLight, width: 1.5),
                boxShadow: isSelected
                    ? [
                        BoxShadow(
                          color: AppTheme.primaryTeal.withValues(alpha: 0.18),
                          blurRadius: 12,
                        ),
                      ]
                    : null,
              ),
              child: ClipOval(
                child: Image.asset(
                  'assets/avatars/$animal.png',
                  fit: BoxFit.cover,
                  width: 88,
                  height: 88,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '${animal[0].toUpperCase()}${animal.substring(1)}',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
            ),
          ],
        ),
      ),
    );
  }

  int _crossAxisCount(double width) {
    if (width < 310) return 2;
    if (width < 520) return 3;
    if (width < 800) return 4;
    return 5;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(),
        title: Text(NurtureLanguage.t('Change Avatar', 'افاتر تبدیل کریں')),
        centerTitle: true,
        backgroundColor: Theme.of(context).brightness == Brightness.light
            ? Colors.white
            : null,
        foregroundColor: Theme.of(context).brightness == Brightness.light
            ? Colors.black
            : null,
      ),
      backgroundColor: Theme.of(context).brightness == Brightness.light
          ? Colors.white
          : null,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 16,
                          ),
                          decoration: BoxDecoration(
                            color:
                                Theme.of(context).brightness == Brightness.light
                                ? const Color(0xFFF8F8F8)
                                : AppTheme.darkCard,
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.person_rounded),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Text(
                                  NurtureLanguage.t(
                                    'Select new avatar',
                                    'نئی افاتر منتخب کریں',
                                  ),
                                  style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 24),
                        Padding(
                          padding: const EdgeInsetsDirectional.only(start: 4),
                          child: Text(
                            NurtureLanguage.t(
                              'Choose your new look',
                              'اپنا نیا لُک منتخب کریں',
                            ),
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final count = _crossAxisCount(constraints.maxWidth);
                            return GridView.count(
                              crossAxisCount: count,
                              childAspectRatio: 0.72,
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              mainAxisSpacing: 14,
                              crossAxisSpacing: 14,
                              children: _animals.map(_avatarItem).toList(),
                            );
                          },
                        ),
                        const SizedBox(height: 20),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 10, 24, 16),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: SizedBox(
                  width: double.infinity,
                  height: 56,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [AppTheme.primaryTeal, AppTheme.deepTeal],
                      ),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: FilledButton(
                      onPressed: _saving || !_canConfirm ? null : _confirm,
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        shadowColor: Colors.transparent,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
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
                              NurtureLanguage.t('Confirm', 'تصدیق کریں'),
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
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
    );
  }
}

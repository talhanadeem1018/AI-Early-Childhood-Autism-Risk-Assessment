import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/services/pin_lock_service.dart';
import '../../core/services/session_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_shell.dart';
import '../../core/widgets/child_avatar.dart';
import '../../providers/app_state_provider.dart';
import '../profile/parent_profile_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, this.state, this.session});

  final AppStateProvider? state;
  final SessionService? session;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _pinEnabled = false;

  @override
  void initState() {
    super.initState();
    _loadPin();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      (widget.state ?? AppStateProvider.instance).refreshParentProfile();
    });
  }

  Future<void> _loadPin() async {
    final enabled = await PinLockService.instance.isPinEnabled();
    if (mounted) setState(() => _pinEnabled = enabled);
  }

  bool _isSixDigits(String pin) =>
      pin.length == 6 && int.tryParse(pin) != null;

  /// Asks for a new PIN twice so a typo cannot lock the parent out.
  Future<String?> _askNewPin({required bool changing}) {
    final pinController = TextEditingController();
    final confirmController = TextEditingController();
    String? error;
    return showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(
            changing
                ? NurtureLanguage.t('Change App PIN', 'ایپ پن تبدیل کریں')
                : NurtureLanguage.t('Enable App Lock', 'ایپ لاک فعال کریں'),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: pinController,
                keyboardType: TextInputType.number,
                obscureText: true,
                maxLength: 6,
                decoration: InputDecoration(
                  labelText: NurtureLanguage.t(
                    'New 6-digit PIN',
                    'نیا ۶ ہندسوں کا پن',
                  ),
                  counterText: '',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: confirmController,
                keyboardType: TextInputType.number,
                obscureText: true,
                maxLength: 6,
                decoration: InputDecoration(
                  labelText: NurtureLanguage.t(
                    'Confirm PIN',
                    'پن کی تصدیق کریں',
                  ),
                  counterText: '',
                ),
              ),
              if (error != null) ...[
                const SizedBox(height: 8),
                Text(
                  error!,
                  style: const TextStyle(
                    color: AppTheme.highColor,
                    fontSize: 12,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(NurtureLanguage.cancel),
            ),
            FilledButton(
              onPressed: () {
                final pin = pinController.text.trim();
                if (!_isSixDigits(pin)) {
                  setDialogState(() => error = NurtureLanguage.t(
                        'PIN must be exactly 6 digits.',
                        'پن ۶ ہندسوں پر مشتمل ہونا چاہیے۔',
                      ));
                  return;
                }
                if (pin != confirmController.text.trim()) {
                  setDialogState(() => error = NurtureLanguage.t(
                        'PIN confirmation does not match.',
                        'تصدیقی پن میل نہیں کھاتا۔',
                      ));
                  return;
                }
                Navigator.pop(ctx, pin);
              },
              child: Text(NurtureLanguage.t('Save PIN', 'پن محفوظ کریں')),
            ),
          ],
        ),
      ),
    );
  }

  /// A change or disable request must prove the parent knows the current PIN.
  Future<bool> _confirmCurrentPin(String title) async {
    final controller = TextEditingController();
    String? error;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: controller,
                keyboardType: TextInputType.number,
                obscureText: true,
                maxLength: 6,
                decoration: InputDecoration(
                  labelText: NurtureLanguage.t(
                    'Current 6-digit PIN',
                    'موجودہ ۶ ہندسوں کا پن',
                  ),
                  counterText: '',
                ),
              ),
              if (error != null) ...[
                const SizedBox(height: 8),
                Text(
                  error!,
                  style: const TextStyle(
                    color: AppTheme.highColor,
                    fontSize: 12,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(NurtureLanguage.cancel),
            ),
            FilledButton(
              onPressed: () async {
                final result = await PinLockService.instance
                    .verifyPin(controller.text.trim());
                if (!ctx.mounted) return;
                if (result.success) {
                  Navigator.pop(ctx, true);
                } else {
                  setDialogState(() => error = result.errorMessage ??
                      NurtureLanguage.t(
                        'Incorrect PIN.',
                        'غلط پن۔',
                      ));
                }
              },
              child: Text(NurtureLanguage.t('Verify', 'تصدیق کریں')),
            ),
          ],
        ),
      ),
    );
    return ok == true;
  }

  Future<void> _enablePin() async {
    final pin = await _askNewPin(changing: false);
    if (pin == null) return;
    await PinLockService.instance.setPin(pin);
    await _loadPin();
  }

  Future<void> _changePin() async {
    final verified = await _confirmCurrentPin(
      NurtureLanguage.t('Enter Current PIN', 'موجودہ پن درج کریں'),
    );
    if (!verified) return;
    final pin = await _askNewPin(changing: true);
    if (pin == null) return;
    await PinLockService.instance.setPin(pin);
    await _loadPin();
  }

  Future<void> _disablePin() async {
    final verified = await _confirmCurrentPin(
      NurtureLanguage.t('Confirm Disable App Lock', 'ایپ لاک بند کرنے کی تصدیق'),
    );
    if (!verified) return;
    await PinLockService.instance.removePin();
    await _loadPin();
  }

  @override
  Widget build(BuildContext context) {
    final provider = widget.state ?? AppStateProvider.instance;
    final session = widget.session ?? SessionService.instance;

    return AnimatedBuilder(
      animation: Listenable.merge([provider, NurtureLanguage.localeNotifier]),
      builder: (context, _) {
        return AppShellScaffold(
          title: NurtureLanguage.settings,
          pendingSyncCount: provider.pendingSyncCount,
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: ListTile(
                  key: const Key('settings-open-profile'),
                  leading: ChildAvatar(
                    radius: 22,
                    photoUrlOrPath: provider.parentProfile?.localPhotoPath,
                    defaultIcon: Icons.account_circle_outlined,
                    showBorder: false,
                  ),
                  title: Text(
                    (provider.parentProfile?.fullName ?? '').trim().isNotEmpty
                        ? provider.parentProfile!.fullName
                        : (session.user?.email ?? 'Parent Account'),
                  ),
                  subtitle: Text(
                    '${session.user?.email ?? ''}\n'
                    '${NurtureLanguage.t('Consent v', 'رضامندی ورژن ')}${provider.consentVersion}'
                    '${provider.consentAcceptedAt != null ? ' • ${NurtureLanguage.t('Accepted', 'قبول شدہ')} ${provider.consentAcceptedAt!.toLocal().toString().substring(0, 10)}' : ''}',
                  ),
                  isThreeLine: true,
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => ParentProfileScreen(state: provider),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
              Card(
                key: const Key('settings-security-card'),
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(
                        Icons.security_rounded,
                        color: AppTheme.primaryTeal,
                      ),
                      title: Text(
                        NurtureLanguage.t('Security', 'سیکیورٹی'),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      subtitle: Text(
                        NurtureLanguage.t(
                          'App Lock / PIN is optional and off by default.',
                          'ایپ لاک / پن اختیاری ہے اور بطور ڈیفالٹ بند ہے۔',
                        ),
                      ),
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      key: const Key('settings-app-lock-switch'),
                      secondary: const Icon(Icons.pin_outlined),
                      title: Text(
                        NurtureLanguage.t('App Lock / PIN', 'ایپ لاک / پن'),
                      ),
                      subtitle: Text(
                        NurtureLanguage.t(
                          _pinEnabled
                              ? 'PIN is on. The app asks for it when reopened.'
                              : 'Turn on to require a 6-digit PIN when the app reopens.',
                          _pinEnabled
                              ? 'پن فعال ہے۔ ایپ دوبارہ کھلنے پر پن مانگے گی۔'
                              : 'ایپ دوبارہ کھلنے پر ۶ ہندسوں کا پن مانگنے کے لیے فعال کریں۔',
                        ),
                      ),
                      value: _pinEnabled,
                      onChanged: (enable) async {
                        if (enable) {
                          await _enablePin();
                        } else {
                          await _disablePin();
                        }
                      },
                    ),
                    if (_pinEnabled) ...[
                      const Divider(height: 1),
                      ListTile(
                        key: const Key('settings-change-pin'),
                        leading: const Icon(Icons.password_rounded),
                        title: Text(
                          NurtureLanguage.t('Change App PIN', 'ایپ پن تبدیل کریں'),
                        ),
                        subtitle: Text(
                          NurtureLanguage.t(
                            'Forgot your PIN? Sign out and sign in again with your password to reset it.',
                            'پن بھول گئے؟ دوبارہ پاس ورڈ سے سائن ان کر کے اسے ری سیٹ کریں۔',
                          ),
                        ),
                        onTap: _changePin,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.sync_rounded,
                          color: AppTheme.primaryTeal),
                      title: const Text('Cloud Synchronization'),
                      subtitle: Text(
                        provider.pendingSyncCount == 0
                            ? 'All records synchronized'
                            : '${provider.pendingSyncCount} record(s) queued offline',
                      ),
                      trailing: FilledButton(
                        onPressed: provider.isSyncing ? null : provider.syncNow,
                        child: Text(provider.isSyncing ? 'Syncing...' : 'Sync Now'),
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.language_rounded,
                          color: AppTheme.primaryTeal),
                      title: Text(NurtureLanguage.t('Language', 'زبان')),
                      subtitle: Text(
                        NurtureLanguage.isUrdu ? 'اردو (Urdu)' : 'English',
                      ),
                      trailing: SegmentedButton<String>(
                        key: const Key('language-toggle'),
                        segments: const [
                          ButtonSegment(value: 'en', label: Text('EN')),
                          ButtonSegment(value: 'ur', label: Text('اردو')),
                        ],
                        selected: {NurtureLanguage.current},
                        onSelectionChanged: (selection) async {
                          final nextLang = selection.first;
                          await NurtureLanguage.setLanguage(nextLang);
                          final active = provider.activeChild;
                          if (active != null) {
                            await provider.refreshAssessmentHistory(
                              active.id,
                              language: nextLang,
                            );
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.policy_outlined,
                          color: AppTheme.moderateColor),
                      title: const Text('Withdraw Parental Consent'),
                      subtitle: const Text(
                        'Revokes monitoring consent and signs out',
                      ),
                      onTap: () async {
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: const Text('Withdraw Consent?'),
                            content: const Text(
                              'Withdrawing parental consent pauses monitoring and signs you out. You can review consent again on next login.',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: const Text('Cancel'),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppTheme.highColor,
                                ),
                                child: const Text('Withdraw'),
                              ),
                            ],
                          ),
                        );
                        if (ok == true) {
                          await provider.withdrawConsent();
                          await session.logout();
                          if (context.mounted) {
                            Navigator.of(context)
                                .popUntil((route) => route.isFirst);
                          }
                        }
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.logout_rounded,
                          color: AppTheme.highColor),
                      title: const Text(
                        'Sign Out',
                        style: TextStyle(
                          color: AppTheme.highColor,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onTap: () async {
                        await session.logout();
                        if (context.mounted) {
                          Navigator.of(context)
                              .popUntil((route) => route.isFirst);
                        }
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

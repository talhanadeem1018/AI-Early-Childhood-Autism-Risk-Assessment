import 'package:flutter/material.dart';

import '../../core/constants/app_config.dart';
import '../../core/localization/app_strings.dart';
import '../../core/services/api_client.dart';
import '../../core/services/pin_lock_service.dart';
import '../../core/services/session_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/display_name_formatter.dart';
import '../../core/widgets/child_avatar.dart';
import '../../core/widgets/child_switch_popup.dart';
import '../../models/child_profile.dart';
import '../../providers/app_state_provider.dart';
import '../authentication/forgot_password_screen.dart';
import '../child_profiles/add_child_profile_screen.dart';
import '../profile/parent_profile_screen.dart';
import 'change_avatar_screen.dart';
import 'info_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, this.state, this.session, this.onBack});

  final AppStateProvider? state;
  final SessionService? session;
  final VoidCallback? onBack;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

/// Result of the Switch Child dialog: a selected child or the action that
/// opens the registration screen for a new child.
class _ChildSwitchSelection {
  const _ChildSwitchSelection(this.child) : isAddAnother = false;
  const _ChildSwitchSelection.addAnother() : child = null, isAddAnother = true;

  final ChildProfile? child;
  final bool isAddAnother;
}

/// The three sections inside the General card; only one may be open at a time.
enum SettingsSectionKey { profile, language, theme }

class _SettingsScreenState extends State<SettingsScreen> {
  bool _pinEnabled = false;
  final ValueNotifier<SettingsSectionKey?> _generalOpen = ValueNotifier(null);
  bool _restoreBusy = false;
  String? _restoreError;

  AppStateProvider get _provider => widget.state ?? AppStateProvider.instance;
  SessionService get _session => widget.session ?? SessionService.instance;

  /// The signed-in parent's email. The server profile is authoritative when
  /// it returns one; the session email is the fallback.
  String get _email =>
      _provider.parentProfile?.email ?? _session.user?.email ?? '';

  @override
  void initState() {
    super.initState();
    _loadPin();
  }

  Future<void> _loadPin() async {
    final enabled = await PinLockService.instance.isPinEnabled();
    if (mounted) setState(() => _pinEnabled = enabled);
  }

  bool _isSixDigits(String pin) => pin.length == 6 && int.tryParse(pin) != null;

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
                  setDialogState(
                    () => error = NurtureLanguage.t(
                      'PIN must be exactly 6 digits.',
                      'پن ۶ ہندسوں پر مشتمل ہونا چاہیے۔',
                    ),
                  );
                  return;
                }
                if (pin != confirmController.text.trim()) {
                  setDialogState(
                    () => error = NurtureLanguage.t(
                      'PIN confirmation does not match.',
                      'تصدیقی پن میل نہیں کھاتا۔',
                    ),
                  );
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
                final result = await PinLockService.instance.verifyPin(
                  controller.text.trim(),
                );
                if (!ctx.mounted) return;
                if (result.success) {
                  Navigator.pop(ctx, true);
                } else {
                  setDialogState(
                    () => error =
                        result.errorMessage ??
                        NurtureLanguage.t('Incorrect PIN.', 'غلط پن۔'),
                  );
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
      NurtureLanguage.t(
        'Confirm Disable App Lock',
        'ایپ لاک بند کرنے کی تصدیق',
      ),
    );
    if (!verified) return;
    await PinLockService.instance.removePin();
    await _loadPin();
  }

  // ==================== CHANGE PASSWORD ====================

  /// Lets the signed-in parent change their password directly (after verifying
  /// their current password) or send an email recovery link.
  Future<void> _changePassword() async {
    final currentController = TextEditingController();
    final newController = TextEditingController();
    final confirmController = TextEditingController();
    String? error;
    bool submitting = false;
    bool _obscureCurrent = true;
    bool _obscureNew = true;
    bool _obscureConfirm = true;

    void Function()? _dialogSetState;
    currentController.addListener(() => _dialogSetState?.call());
    newController.addListener(() => _dialogSetState?.call());
    confirmController.addListener(() => _dialogSetState?.call());

    final changed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          _dialogSetState = () => setDialogState(() {});
          return AlertDialog(
            title: Text(
              NurtureLanguage.t('Change Password', 'پاس ورڈ تبدیل کریں'),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: currentController,
                    obscureText: _obscureCurrent,
                    decoration: InputDecoration(
                      labelText: NurtureLanguage.t(
                        'Current Password',
                        'موجودہ پاس ورڈ',
                      ),
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscureCurrent
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                        onPressed: () => setDialogState(
                          () => _obscureCurrent = !_obscureCurrent,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: newController,
                    obscureText: _obscureNew,
                    decoration: InputDecoration(
                      labelText: NurtureLanguage.t(
                        'New Password (min 8 chars)',
                        'نیا پاس ورڈ (کم از کم 8 حروف)',
                      ),
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscureNew
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                        onPressed: () =>
                            setDialogState(() => _obscureNew = !_obscureNew),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: confirmController,
                    obscureText: _obscureConfirm,
                    decoration: InputDecoration(
                      labelText: NurtureLanguage.t(
                        'Confirm New Password',
                        'نئے پاس ورڈ کی تصدیق کریں',
                      ),
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscureConfirm
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                        onPressed: () => setDialogState(
                          () => _obscureConfirm = !_obscureConfirm,
                        ),
                      ),
                    ),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      error!,
                      style: const TextStyle(
                        color: AppTheme.highColor,
                        fontSize: 12,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      onPressed: submitting
                          ? null
                          : () {
                              Navigator.pop(ctx, false);
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) =>
                                      ForgotPasswordScreen(session: _session),
                                ),
                              );
                            },
                      child: Text(
                        NurtureLanguage.t(
                          'Reset via email link instead',
                          'ای میل لنک کے ذریعے ری سیٹ کریں',
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: submitting ? null : () => Navigator.pop(ctx, false),
                child: Text(NurtureLanguage.cancel),
              ),
              FilledButton(
                onPressed:
                    submitting ||
                        currentController.text.isEmpty ||
                        newController.text.length < 8 ||
                        newController.text != confirmController.text ||
                        newController.text == currentController.text
                    ? null
                    : () async {
                        final currentPw = currentController.text;
                        final newPw = newController.text;
                        final confirmPw = confirmController.text;
                        if (currentPw.isEmpty) {
                          setDialogState(
                            () => error = NurtureLanguage.t(
                              'Please enter your current password.',
                              'براہ کرم اپنا موجودہ پاس ورڈ درج کریں۔',
                            ),
                          );
                          return;
                        }
                        if (newPw.length < 8) {
                          setDialogState(
                            () => error = NurtureLanguage.t(
                              'New password must be at least 8 characters.',
                              'نیا پاس ورڈ کم از کم 8 حروف کا ہونا چاہیے۔',
                            ),
                          );
                          return;
                        }
                        if (newPw != confirmPw) {
                          setDialogState(
                            () => error = NurtureLanguage.t(
                              'New passwords do not match.',
                              'نئے پاس ورڈ میل نہیں کھاتے۔',
                            ),
                          );
                          return;
                        }
                        if (newPw == currentPw) {
                          setDialogState(
                            () => error = NurtureLanguage.t(
                              'New password must differ from current password.',
                              'نیا پاس ورڈ موجودہ پاس ورڈ سے مختلف ہونا چاہیے۔',
                            ),
                          );
                          return;
                        }
                        setDialogState(() {
                          submitting = true;
                          error = null;
                        });
                        try {
                          await _session.changePassword(
                            currentPassword: currentPw,
                            newPassword: newPw,
                          );
                          if (!ctx.mounted) return;
                          Navigator.pop(ctx, true);
                        } catch (err) {
                          if (!ctx.mounted) return;
                          setDialogState(() {
                            submitting = false;
                            error = SessionService.mapAuthException(
                              err,
                            ).message;
                          });
                        }
                      },
                child: submitting
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(NurtureLanguage.save),
              ),
            ],
          );
        },
      ),
    );

    if (changed == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            NurtureLanguage.t(
              'Password updated successfully.',
              'پاس ورڈ کامیابی سے تبدیل ہو گیا۔',
            ),
          ),
        ),
      );
    }
  }

  // ==================== DELETE ACCOUNT ====================

  Future<void> _deleteAccount() async {
    final user = _session.user;
    if (user == null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          NurtureLanguage.t('Delete Account', 'اکاؤنٹ حذف کریں'),
          style: const TextStyle(color: AppTheme.highColor),
        ),
        content: const Text(
          'Deleting your account is permanent and cannot be undone. '
          'All local data will be removed from this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(NurtureLanguage.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: AppTheme.highColor),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final passwordController = TextEditingController();
    String? error;
    bool submitting = false;

    final authed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(
            NurtureLanguage.t(
              'Confirm your password',
              'اپنا پاس ورڈ تصدیق کریں',
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: passwordController,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Password'),
              ),
              if (error != null) ...[
                const SizedBox(height: 10),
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
              onPressed: submitting ? null : () => Navigator.pop(ctx, false),
              child: Text(NurtureLanguage.cancel),
            ),
            FilledButton(
              onPressed: submitting
                  ? null
                  : () async {
                      final password = passwordController.text;
                      if (password.isEmpty) {
                        setDialogState(
                          () => error = NurtureLanguage.t(
                            'Please enter your password.',
                            'براہ کرم اپنا پاس ورڈ درج کریں۔',
                          ),
                        );
                        return;
                      }
                      setDialogState(() {
                        submitting = true;
                        error = null;
                      });
                      try {
                        await _session.login(
                          email: user.email,
                          password: password,
                        );
                        if (!ctx.mounted) return;
                        await _session.api.delete(
                          '${AppConfig.apiPrefix}/auth/account',
                        );
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx, true);
                      } on ApiException catch (err) {
                        if (!ctx.mounted) return;
                        setDialogState(() {
                          submitting = false;
                          error =
                              (err.statusCode == 404 ||
                                  err.statusCode == 405 ||
                                  err.statusCode == 501)
                              ? NurtureLanguage.t(
                                  'Account deletion is not supported by the backend server yet. Your account has not been deleted.',
                                  'بیک اینڈ سرور پر اکاؤنٹ حذف کرنے کی سہولت ابھی دستیاب نہیں ہے۔ آپ کا اکاؤنٹ حذف نہیں کیا گیا۔',
                                )
                              : err.message;
                        });
                      } on Exception catch (err) {
                        if (!ctx.mounted) return;
                        setDialogState(() {
                          submitting = false;
                          error = err.toString().replaceFirst(
                            'Exception: ',
                            '',
                          );
                        });
                      }
                    },
              child: submitting
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Continue'),
            ),
          ],
        ),
      ),
    );

    if (authed == true && context.mounted) {
      await _session.logout();
      if (mounted) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    }
  }

  // ==================== BUILD ====================

  Widget _profileHeader() {
    final profile = _provider.parentProfile;
    final activeChild = _provider.activeChild;
    final name = DisplayNameFormatter.parentHeading(
      savedFullName: profile?.fullName ?? '',
      email: _email,
    );
    final email = _email;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 68,
          height: 68,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: AppTheme.primaryTeal.withValues(alpha: 0.45),
              width: 2,
            ),
          ),
          child: ClipOval(
            child: ChildAvatar(
              photoUrlOrPath: profile?.localPhotoPath,
              radius: 32,
              defaultIcon: Icons.person_rounded,
              showBorder: false,
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const Icon(
                    Icons.check,
                    color: AppTheme.primaryTeal,
                    size: 22,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                email,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, color: AppTheme.textMuted),
              ),
              const SizedBox(height: 4),
              Text(
                activeChild != null
                    ? activeChild.childName
                    : NurtureLanguage.t(
                        'No child selected',
                        'کوئی بچہ منتخب نہیں',
                      ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, color: AppTheme.textMuted),
              ),
              ListTile(
                key: const Key('settings-switch-child'),
                contentPadding: const EdgeInsetsDirectional.only(
                  start: 0,
                  end: 0,
                ),
                title: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    NurtureLanguage.t('Switch Child', 'بچہ تبدیل کریں'),
                    style: const TextStyle(
                      color: AppTheme.primaryTeal,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                trailing: Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: AppTheme.primaryTeal,
                  size: 20,
                ),
                onTap: (_restoreBusy || _provider.isRestoringAccount)
                    ? null
                    : () => _showChildSwitch(),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _showChildSwitch() async {
    final provider = _provider;
    final activeChildId = provider.activeChild?.id ?? '';

    if (provider.children.isEmpty &&
        (provider.restoreError != null || _restoreError != null)) {
      await _retryRestore();
      return;
    }

    if (provider.children.isEmpty) {
      final addChild = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            NurtureLanguage.t('No Children Yet', 'ابھی کوئی بچہ نہیں'),
          ),
          content: Text(
            NurtureLanguage.t(
              'Add your first child profile to start monitoring.',
              'نگرانی شروع کرنے کے لیے پہلے بچے کا پروفائل شامل کریں۔',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(NurtureLanguage.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(
                NurtureLanguage.t('Add Another Child', 'ایک اور بچہ شامل کریں'),
              ),
            ),
          ],
        ),
      );
      if (addChild == true && mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => AddChildProfileScreen(state: provider),
          ),
        );
        if (mounted) {
          await provider.refreshChildrenFromServer();
        }
      }
      return;
    }

    final result = await showDialog<_ChildSwitchSelection>(
      context: context,
      builder: (dialogContext) => Dialog(
        insetPadding: const EdgeInsets.all(20),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        NurtureLanguage.t('Switch Child', 'بچہ تبدیل کریں'),
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
                  child: ChildSwitchPopup(
                    children: provider.children,
                    activeChildId: activeChildId,
                    onSelect: (child) => Navigator.pop(
                      dialogContext,
                      _ChildSwitchSelection(child),
                    ),
                    onAddAnother: () => Navigator.pop(
                      dialogContext,
                      const _ChildSwitchSelection.addAnother(),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (!mounted || result == null) return;

    if (result.isAddAnother) {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => AddChildProfileScreen(state: provider),
        ),
      );
      // Refresh after registration so the new child appears in this list too.
      await provider.refreshChildrenFromServer();
      return;
    }

    final selected = result.child;
    if (selected == null) return;
    if (selected.id == activeChildId) return;

    // Selecting a child only changes the active child for this parent. The
    // provider reloads that child's assessments, drafts and module data.
    final error = await _selectChild(selected.id);
    if (error != null && mounted) {
      _showRestoreError(error);
    }
  }

  /// Switches the active child for this parent. On any backend error the
  /// selection is not left silently empty; the parent sees a retryable state.
  Future<String?> _selectChild(String childId) async {
    final provider = _provider;
    setState(() {
      _restoreBusy = true;
      _restoreError = null;
    });
    try {
      return await provider.selectChild(childId);
    } finally {
      if (mounted) {
        setState(() => _restoreBusy = false);
      }
    }
  }

  void _showRestoreError(String message) {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Could not load that child'),
        content: Text(message, style: const TextStyle(fontSize: 13)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  /// Re-reads every record of the signed-in account and shows a retryable
  /// banner (plus dialog) when the backend refuses to provide the data, so a
  /// failed restore is never mistaken for an empty account.
  Future<void> _retryRestore() async {
    setState(() {
      _restoreBusy = true;
      _restoreError = null;
    });
    final error = await _provider.restoreAccountAfterLogin();
    if (!mounted) return;
    setState(() {
      _restoreBusy = false;
      _restoreError = error;
    });
    if (error == null) return;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Could not load your data'),
        content: Text(error, style: const TextStyle(fontSize: 13)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('OK'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              _signOut();
            },
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
  }

  void _signOut() async {
    await _session.logout();
    if (mounted) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  Widget _errorBanner() {
    final activeError = _restoreError ?? _provider.restoreError;
    if (activeError == null) return const SizedBox.shrink();
    final busy = _restoreBusy || _provider.isRestoringAccount;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.highColor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: AppTheme.highColor, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              NurtureLanguage.t(
                'Some of your data could not be loaded. Tap retry to fetch it again.',
                'کچھ ڈیٹا لوڈ نہیں ہو سکا۔ دوبارہ کوشش کے لیے رٹرائی ٹیپ کریں۔',
              ),
              style: const TextStyle(fontSize: 12, color: AppTheme.highColor),
            ),
          ),
          TextButton(
            onPressed: busy
                ? null
                : () async {
                    await _retryRestore();
                  },
            child: busy
                ? const SizedBox(
                    height: 16,
                    width: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(NurtureLanguage.retry),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 26, 0, 10),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text(
          NurtureLanguage.t(title, _sectionTitleUrdu(title)),
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.1,
            color: AppTheme.textPrimary,
          ),
        ),
      ),
    );
  }

  String _sectionTitleUrdu(String title) {
    switch (title) {
      case 'General':
        return 'عام';
      case 'Support & Information':
        return 'مدد اور معلومات';
      case 'Account & Security':
        return 'اکاؤنٹ اور سیکیورٹی';
      default:
        return title;
    }
  }

  Widget _generalCard() {
    return Card(
      child: ExpansionPanelList(
        expansionCallback: (int index, bool isOpen) {
          _generalOpen.value = isOpen ? _sectionForKey(index) : null;
        },
        dividerColor: Colors.transparent,
        elevation: 0,
        children: [
          ExpansionPanel(
            canTapOnHeader: true,
            headerBuilder: (context, isOpen) => ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
              leading: const Icon(Icons.account_circle_outlined),
              title: Text(
                NurtureLanguage.t('Profile Settings', 'پروفائل کی ترتیبات'),
              ),
            ),
            body: Column(
              children: [
                _generalListTile(
                  title: NurtureLanguage.t(
                    'Change Username',
                    'صارف کا نام تبدیل کریں',
                  ),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => ParentProfileScreen(state: _provider),
                      ),
                    );
                  },
                ),
                _generalListTile(
                  title: NurtureLanguage.t(
                    'Change Password',
                    'پاس ورڈ تبدیل کریں',
                  ),
                  onTap: _changePassword,
                ),
                _generalListTile(
                  title: NurtureLanguage.t('Change Avatar', 'افاتر تبدیل کریں'),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => ChangeAvatarScreen(state: _provider),
                      ),
                    );
                  },
                ),
              ],
            ),
            isExpanded: _generalOpen.value == SettingsSectionKey.profile,
          ),
          ExpansionPanel(
            canTapOnHeader: true,
            headerBuilder: (context, isOpen) => ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
              leading: const Icon(Icons.language_rounded),
              title: Text(NurtureLanguage.t('Language', 'زبان')),
            ),
            body: Column(
              children: [
                _languageTile('English', 'en'),
                _languageTile('اردو', 'ur'),
              ],
            ),
            isExpanded: _generalOpen.value == SettingsSectionKey.language,
          ),
          ExpansionPanel(
            canTapOnHeader: true,
            headerBuilder: (context, isOpen) => ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
              leading: const Icon(Icons.palette_outlined),
              title: Text(NurtureLanguage.t('Theme', 'تھیم')),
            ),
            body: Column(
              children: [
                _themeTile(
                  ThemeMode.light,
                  Icons.sunny,
                  NurtureLanguage.t('Light', 'روشن'),
                ),
                _themeTile(
                  ThemeMode.dark,
                  Icons.dark_mode,
                  NurtureLanguage.t('Dark', 'سیاہ'),
                ),
              ],
            ),
            isExpanded: _generalOpen.value == SettingsSectionKey.theme,
          ),
        ],
      ),
    );
  }

  SettingsSectionKey _sectionForKey(int index) => switch (index) {
    0 => SettingsSectionKey.profile,
    1 => SettingsSectionKey.language,
    _ => SettingsSectionKey.theme,
  };

  Widget _generalListTile({
    required String title,
    required VoidCallback onTap,
  }) {
    return ListTile(
      contentPadding: const EdgeInsetsDirectional.only(start: 70, end: 20),
      title: Text(title),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: onTap,
    );
  }

  Widget _languageTile(String title, String code) {
    final isSelected = NurtureLanguage.current == code;
    return ListTile(
      contentPadding: const EdgeInsetsDirectional.only(start: 70, end: 22),
      title: Text(
        title,
        style: TextStyle(
          fontWeight: isSelected ? FontWeight.w800 : FontWeight.normal,
        ),
      ),
      trailing: isSelected
          ? const Icon(Icons.check, color: AppTheme.primaryTeal, size: 22)
          : null,
      onTap: () async {
        await NurtureLanguage.setLanguage(code);
        final active = _provider.activeChild;
        if (active != null) {
          await _provider.refreshAssessmentHistory(active.id, language: code);
        }
      },
    );
  }

  Widget _themeTile(ThemeMode mode, IconData icon, String label) {
    final isSelected = _provider.themeMode == mode;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(68, 4, 20, 8),
      child: Material(
        color: isSelected
            ? AppTheme.primaryTeal.withValues(alpha: 0.08)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _provider.setThemeMode(mode),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isSelected
                    ? AppTheme.primaryTeal
                    : Theme.of(context).dividerColor,
                width: isSelected ? 1.5 : 1,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  icon,
                  color: isSelected ? AppTheme.primaryTeal : AppTheme.textMuted,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontWeight: isSelected
                          ? FontWeight.w800
                          : FontWeight.normal,
                      color: isSelected ? AppTheme.primaryTeal : null,
                    ),
                  ),
                ),
                if (isSelected)
                  const Icon(Icons.check_circle, color: AppTheme.primaryTeal),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _supportCard() {
    return Card(
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.shield_outlined),
            title: Text(
              NurtureLanguage.t('Privacy Policy', 'رازداری کی پالیسی'),
            ),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => InfoScreen.privacyPolicy(state: _provider),
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.description_outlined),
            title: Text(
              NurtureLanguage.t('Terms & Conditions', 'شرائط و ضوابط'),
            ),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => InfoScreen.termsAndConditions(),
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.support_agent),
            title: Text(NurtureLanguage.t('Support Resources', 'مدد کے وسائل')),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => InfoScreen.supportResources()),
            ),
          ),
        ],
      ),
    );
  }

  Widget _accountCard() {
    return Card(
      child: Column(
        children: [
          SwitchListTile(
            key: const Key('settings-app-lock-switch'),
            secondary: const Icon(Icons.pin_outlined),
            title: Text(
              NurtureLanguage.t('App PIN Protection', 'ایپ پن تحفظ'),
              style: const TextStyle(fontWeight: FontWeight.w800),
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
              contentPadding: const EdgeInsetsDirectional.only(
                start: 72,
                end: 16,
              ),
              title: Text(
                NurtureLanguage.t('Change App PIN', 'ایپ پن تبدیل کریں'),
              ),
              onTap: _changePin,
            ),
          ],
          const Divider(height: 1),
          ListTile(
            leading: const Icon(
              Icons.delete_outline,
              color: AppTheme.highColor,
            ),
            title: Text(
              NurtureLanguage.t('Delete Account', 'اکاؤنٹ حذف کریں'),
              style: TextStyle(
                color: AppTheme.highColor,
                fontWeight: FontWeight.w700,
              ),
            ),
            onTap: _deleteAccount,
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.logout_rounded),
            title: Text(
              NurtureLanguage.t('Sign Out', 'سائن آؤٹ'),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            onTap: _signOut,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(
          onPressed: widget.onBack ?? () => Navigator.of(context).maybePop(),
        ),
        title: Text(NurtureLanguage.settings),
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
        child: AnimatedBuilder(
          animation: Listenable.merge([
            _provider,
            NurtureLanguage.localeNotifier,
            _generalOpen,
          ]),
          builder: (context, _) {
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _profileHeader(),
                      _errorBanner(),
                      _sectionTitle('General'),
                      _generalCard(),
                      _sectionTitle('Support & Information'),
                      _supportCard(),
                      _sectionTitle('Account & Security'),
                      _accountCard(),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  void dispose() {
    _generalOpen.dispose();
    super.dispose();
  }
}

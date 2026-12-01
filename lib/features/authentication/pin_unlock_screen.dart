import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/services/pin_lock_service.dart';
import '../../core/services/session_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/animated_medical_logo.dart';

class PinUnlockScreen extends StatefulWidget {
  const PinUnlockScreen({super.key, this.session});

  final SessionService? session;

  @override
  State<PinUnlockScreen> createState() => _PinUnlockScreenState();
}

class _PinUnlockScreenState extends State<PinUnlockScreen> {
  final _pinController = TextEditingController();
  String? _error;
  bool _checking = false;
  bool _locked = false;

  @override
  void dispose() {
    _pinController.dispose();
    super.dispose();
  }

  /// Clears the forgotten PIN only after the account password is verified.
  Future<void> _recoverWithPassword() async {
    final session = widget.session ?? SessionService.instance;
    final email = session.user?.email ?? '';
    final passwordController = TextEditingController();
    String? dialogError;

    final submitted = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(
            NurtureLanguage.t('Reset PIN with password', 'پاس ورڈ سے پن ری سیٹ کریں'),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                NurtureLanguage.t(
                  'Signing in again with your account password removes the old PIN. Your records are not deleted.',
                  'اپنے اکاؤنٹ پاس ورڈ سے دوبارہ سائن ان کرنے پر پرانا پن ہٹ جاتا ہے۔ آپ کے ریکارڈ حذف نہیں ہوتے۔',
                ),
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: passwordController,
                obscureText: true,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: NurtureLanguage.t('Account password', 'اکاؤنٹ پاس ورڈ'),
                ),
              ),
              if (dialogError != null) ...[
                const SizedBox(height: 8),
                Text(
                  dialogError!,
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
              onPressed: () {
                if (passwordController.text.isEmpty) {
                  setDialogState(() => dialogError = NurtureLanguage.t(
                        'Please enter your account password.',
                        'براہ کرم اپنا اکاؤنٹ پاس ورڈ درج کریں۔',
                      ));
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: Text(NurtureLanguage.t('Verify & Reset', 'تصدیق کریں اور ری سیٹ کریں')),
            ),
          ],
        ),
      ),
    );

    if (submitted != true) return;
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      await session.resetPinWithPassword(
        email: email,
        password: passwordController.text,
      );
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _checking = false;
        _error = SessionService.mapAuthException(err).message;
      });
    }
  }

  Future<void> _unlock() async {
    if (_checking || _locked) return;
    final pin = _pinController.text.trim();
    if (pin.length != 6) {
      setState(() {
        _error = NurtureLanguage.t(
          'Please enter your 6-digit PIN.',
          'براہ کرم اپنا ۶ ہندسوں کا پن درج کریں۔',
        );
      });
      return;
    }

    setState(() {
      _checking = true;
      _error = null;
    });

    final result = await PinLockService.instance.verifyPin(pin);
    if (!mounted) return;

    if (result.success) {
      await (widget.session ?? SessionService.instance).unlockWithPin();
    } else {
      setState(() {
        _checking = false;
        _locked = result.locked;
        _error = result.errorMessage ??
            NurtureLanguage.t('Incorrect PIN. Please try again.', 'غلط پن۔ دوبارہ کوشش کریں۔');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const AnimatedMedicalLogo(size: 72),
                      const SizedBox(height: 14),
                      Text(
                        NurtureLanguage.t('Enter Security PIN', 'سیکیورٹی پن درج کریں'),
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        NurtureLanguage.t(
                          'You turned on App Lock, so your child monitoring records are protected by your 6-digit PIN.',
                          'آپ نے ایپ لاک فعال کیا ہے، اس لیے آپ کے بچے کے ریکارڈ آپ کے ۶ ہندسوں کے پن سے محفوظ ہیں۔',
                        ),
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: _pinController,
                        keyboardType: TextInputType.number,
                        obscureText: true,
                        maxLength: 6,
                        textAlign: TextAlign.center,
                        enabled: !_locked,
                        onSubmitted: (_) => _unlock(),
                        decoration: InputDecoration(
                          labelText: NurtureLanguage.t('6-Digit PIN', '۶ ہندسوں کا پن'),
                          counterText: '',
                          prefixIcon: const Icon(Icons.lock_clock_outlined),
                        ),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: AppTheme.highColor, fontSize: 13),
                        ),
                      ],
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: (_checking || _locked) ? null : _unlock,
                          child: _checking
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                )
                              : Text(NurtureLanguage.t('Verify & Enter', 'تصدیق کریں اور داخل ہوں')),
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextButton(
                        key: const Key('pin-forgot'),
                        onPressed: _checking ? null : _recoverWithPassword,
                        child: Text(
                          NurtureLanguage.t(
                            'Forgot PIN? Verify with account password',
                            'پن بھول گئے؟ اکاؤنٹ پاس ورڈ سے تصدیق کریں',
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () =>
                            (widget.session ?? SessionService.instance).logout(),
                        child: Text(
                          NurtureLanguage.t('Sign out', 'سائن آؤٹ'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

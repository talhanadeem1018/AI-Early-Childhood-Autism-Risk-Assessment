import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/services/session_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/validators.dart';
import '../../core/widgets/animated_medical_logo.dart';
import 'forgot_password_screen.dart';
import 'register_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.session});
  final SessionService? session;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  late final SessionService _session;
  bool _submitting = false;
  bool _obscure = true;
  String? _error;

  String? _validatePassword(String? value) {
    if (value == null || value.isEmpty) {
      return NurtureLanguage.t(
        'Please enter your password.',
        'براہ کرم اپنا پاس ورڈ درج کریں۔',
      );
    }
    return null;
  }

  bool get _canLogin =>
      Validators.email(_emailController.text) == null &&
      _validatePassword(_passwordController.text) == null;

  void _onFieldChanged(String _) {
    setState(() => _error = null);
  }

  @override
  void initState() {
    super.initState();
    _session = widget.session ?? SessionService.instance;
    if (_session.sessionMessage != null &&
        _session.sessionMessage!.isNotEmpty) {
      _error = _session.sessionMessage;
      _session.clearSessionMessage();
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting || !_formKey.currentState!.validate() || !_canLogin) {
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await _session.login(
        email: _emailController.text.trim(),
        password: _passwordController.text,
      );
      await _session.clearDataCache();
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _error = SessionService.mapAuthException(err).message;
      });
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Center(child: AnimatedMedicalLogo(size: 86)),
                    const SizedBox(height: 16),
                    Text(
                      NurtureLanguage.t(
                        'Welcome to NurtureSteps',
                        'نرچر اسٹیپس میں خوش آمدید',
                      ),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      NurtureLanguage.t(
                        'Sign in to monitor your child’s developmental milestones, screen habits, and home activities.',
                        'اپنے بچے کی نشوونما، اسکرین ٹائم اور گھریلو سرگرمیوں کی نگرانی کے لیے لاگ ان کریں۔',
                      ),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 24),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextFormField(
                              key: const Key('login-email'),
                              controller: _emailController,
                              autovalidateMode:
                                  AutovalidateMode.onUserInteraction,
                              onChanged: _onFieldChanged,
                              enabled: !_submitting,
                              keyboardType: TextInputType.emailAddress,
                              textInputAction: TextInputAction.next,
                              validator: Validators.email,
                              decoration: const InputDecoration(
                                labelText: 'Email address',
                                prefixIcon: Icon(Icons.email_outlined),
                              ),
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              key: const Key('login-password'),
                              controller: _passwordController,
                              autovalidateMode:
                                  AutovalidateMode.onUserInteraction,
                              onChanged: _onFieldChanged,
                              enabled: !_submitting,
                              obscureText: _obscure,
                              textInputAction: TextInputAction.done,
                              onFieldSubmitted: (_) => _submit(),
                              validator: _validatePassword,
                              decoration: InputDecoration(
                                labelText: 'Password',
                                prefixIcon: const Icon(
                                  Icons.lock_outline_rounded,
                                ),
                                suffixIcon: IconButton(
                                  icon: Icon(
                                    _obscure
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined,
                                  ),
                                  onPressed: () =>
                                      setState(() => _obscure = !_obscure),
                                ),
                              ),
                            ),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                key: const Key('forgot-password-link'),
                                onPressed: _submitting
                                    ? null
                                    : () => Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => ForgotPasswordScreen(
                                            session: _session,
                                          ),
                                        ),
                                      ),
                                child: const Text('Forgot Password?'),
                              ),
                            ),
                            if (_error != null) ...[
                              Semantics(
                                liveRegion: true,
                                child: Container(
                                  padding: const EdgeInsets.all(11),
                                  decoration: BoxDecoration(
                                    color: AppTheme.highColor.withValues(
                                      alpha: 0.08,
                                    ),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(
                                        Icons.error_outline,
                                        color: AppTheme.highColor,
                                        size: 20,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          _error!,
                                          style: const TextStyle(
                                            color: AppTheme.highColor,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                            ],
                            FilledButton(
                              key: const Key('login-submit'),
                              onPressed: _submitting || !_canLogin
                                  ? null
                                  : _submit,
                              child: _submitting
                                  ? const SizedBox(
                                      height: 20,
                                      width: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Text('Sign In'),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Text('New parent? '),
                        TextButton(
                          key: const Key('register-link'),
                          onPressed: _submitting
                              ? null
                              : () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        RegisterScreen(session: _session),
                                  ),
                                ),
                          child: const Text('Create an Account'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

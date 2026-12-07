import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/services/session_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/validators.dart';
import '../../core/widgets/animated_medical_logo.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key, this.session});

  final SessionService? session;

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();

  late final SessionService _session;
  bool _submitting = false;
  bool _obscure = true;
  String? _error;
  String? _infoMessage;

  bool get _canRegister =>
      Validators.parentName(_nameController.text) == null &&
      Validators.email(_emailController.text) == null &&
      Validators.registrationPassword(_passwordController.text) == null &&
      _confirmController.text == _passwordController.text;

  void _onFieldChanged(String _) {
    setState(() => _error = null);
  }

  Widget _passwordRule(String label, bool met) {
    final color = met
        ? Colors.green
        : Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Icon(
            met ? Icons.check_circle : Icons.radio_button_unchecked,
            size: 18,
            color: color,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(label, style: TextStyle(color: color, fontSize: 13)),
          ),
        ],
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _session = widget.session ?? SessionService.instance;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting || !_canRegister || !_formKey.currentState!.validate()) {
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
      _infoMessage = null;
    });

    try {
      final verificationNeeded = await _session.register(
        email: _emailController.text.trim(),
        password: _passwordController.text,
        fullName: _nameController.text.trim(),
      );
      if (!mounted) return;
      if (verificationNeeded) {
        setState(() {
          _infoMessage =
              'Account created! Please check your email to confirm your address, then sign in.';
        });
      } else {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } catch (err) {
      if (!mounted) return;
      final raw = SessionService.mapAuthException(err).message;
      final lower = raw.toLowerCase();
      setState(() {
        if (lower.contains('already registered') ||
            lower.contains('already exists') ||
            lower.contains('user_already_exists') ||
            lower.contains('email_exists')) {
          _error =
              'This email is already registered. Please choose another one.';
        } else {
          _error = raw;
        }
      });
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Create Parent Account')),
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
                    const Center(child: AnimatedMedicalLogo(size: 68)),
                    const SizedBox(height: 16),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextFormField(
                              controller: _nameController,
                              autovalidateMode:
                                  AutovalidateMode.onUserInteraction,
                              onChanged: _onFieldChanged,
                              enabled: !_submitting,
                              textInputAction: TextInputAction.next,
                              validator: Validators.parentName,
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                  RegExp(r'[\p{L}\p{M} ]', unicode: true),
                                ),
                              ],
                              decoration: const InputDecoration(
                                labelText: 'Parent / Caregiver Name',
                                prefixIcon: Icon(Icons.person_outline_rounded),
                              ),
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _emailController,
                              autovalidateMode:
                                  AutovalidateMode.onUserInteraction,
                              onChanged: _onFieldChanged,
                              enabled: !_submitting,
                              keyboardType: TextInputType.emailAddress,
                              textInputAction: TextInputAction.next,
                              validator: Validators.email,
                              decoration: const InputDecoration(
                                labelText: 'Email Address',
                                prefixIcon: Icon(Icons.email_outlined),
                              ),
                            ),

                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _passwordController,
                              autovalidateMode:
                                  AutovalidateMode.onUserInteraction,
                              onChanged: _onFieldChanged,
                              enabled: !_submitting,
                              obscureText: _obscure,
                              textInputAction: TextInputAction.next,
                              validator: Validators.registrationPassword,
                              decoration: InputDecoration(
                                labelText: 'Password (min 8 characters)',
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
                            if (_passwordController.text.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              const Text('Password requirements'),
                              _passwordRule(
                                'At least 8 characters',
                                Validators.hasMinLength(
                                  _passwordController.text,
                                ),
                              ),
                              _passwordRule(
                                'One uppercase letter',
                                Validators.hasUppercase(
                                  _passwordController.text,
                                ),
                              ),
                              _passwordRule(
                                'One lowercase letter',
                                Validators.hasLowercase(
                                  _passwordController.text,
                                ),
                              ),
                              _passwordRule(
                                'One number',
                                Validators.hasNumber(_passwordController.text),
                              ),
                              _passwordRule(
                                'One special character',
                                Validators.hasSpecialCharacter(
                                  _passwordController.text,
                                ),
                              ),
                            ],
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _confirmController,
                              autovalidateMode:
                                  AutovalidateMode.onUserInteraction,
                              onChanged: _onFieldChanged,
                              enabled: !_submitting,
                              obscureText: _obscure,
                              validator: (v) {
                                if (v == null || v.isEmpty) {
                                  return 'Please confirm your password.';
                                }
                                if (v != _passwordController.text) {
                                  return 'Passwords do not match.';
                                }
                                return null;
                              },
                              decoration: const InputDecoration(
                                labelText: 'Confirm Password',
                                prefixIcon: Icon(Icons.lock_reset_rounded),
                              ),
                            ),
                            if (_error != null) ...[
                              const SizedBox(height: 12),
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: AppTheme.highColor.withValues(
                                    alpha: 0.08,
                                  ),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  _error!,
                                  style: const TextStyle(
                                    color: AppTheme.highColor,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ],
                            if (_infoMessage != null) ...[
                              const SizedBox(height: 12),
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: AppTheme.mintSurface,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  _infoMessage!,
                                  style: const TextStyle(
                                    color: AppTheme.deepTeal,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(height: 18),
                            AnimatedBuilder(
                              animation: _session,
                              builder: (context, _) {
                                final cooldown = _session.emailCooldownSeconds;
                                return FilledButton(
                                  onPressed:
                                      (_submitting ||
                                          cooldown > 0 ||
                                          !_canRegister)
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
                                      : Text(
                                          cooldown > 0
                                              ? 'Wait ${cooldown}s'
                                              : 'Register',
                                        ),
                                );
                              },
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
        ),
      ),
    );
  }
}

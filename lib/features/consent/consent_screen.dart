import 'package:flutter/material.dart';

import '../../core/constants/app_config.dart';
import '../../core/constants/disclaimers.dart';
import '../../core/services/api_client.dart';
import '../../core/services/session_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_shell.dart';
import '../../providers/app_state_provider.dart';

class ConsentScreen extends StatefulWidget {
  const ConsentScreen({super.key, this.state, this.session});

  final AppStateProvider? state;
  final SessionService? session;

  @override
  State<ConsentScreen> createState() => _ConsentScreenState();
}

class _ConsentScreenState extends State<ConsentScreen> {
  bool _general = false;
  bool _privacy = false;
  bool _screening = false;
  bool _camera = false;
  bool _submitting = false;

  bool get _canAccept => _general && _privacy && _screening && _camera;

  Future<void> _accept() async {
    if (!_canAccept || _submitting) return;
    setState(() => _submitting = true);
    try {
      await (widget.state ?? AppStateProvider.instance).acceptConsent();
    } on ApiException catch (err) {
      // A server that does not implement the consent endpoint must not be
      // treated as if consent was recorded. Keep the parent on this screen.
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Consent could not be saved on the server. ${err.message}',
          ),
        ),
      );
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Consent could not be saved: $err'),
        ),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _decline() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Parental consent required'),
        content: const Text(
          'NurtureSteps cannot collect or monitor child information without parental consent. Declining will sign you out.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Review Consent'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: AppTheme.highColor),
            child: const Text('Decline & Sign Out'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await (widget.session ?? SessionService.instance).logout();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppShellScaffold(
      title: 'Parental Consent',
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(18),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const DisclaimerBanner(text: Disclaimers.medical),
                    const SizedBox(height: 14),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Privacy & Data Use (Version ${AppConfig.consentVersion})',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 10),
                            const Text(
                              '1. Child Profile & Monitoring Records: Your child’s name, date of birth, questionnaire responses, screen-time logs, and activity progress are stored securely for your account only via Row Level Security.\n\n'
                              '2. On-Device Camera Privacy: Guided camera observations run strictly in device memory using Google ML Kit. Raw videos and camera frames are never uploaded or saved.\n\n'
                              '3. Non-Diagnostic Monitoring: Scores and observations support early awareness and pediatrician discussions—they are not a medical diagnosis.\n\n'
                              '4. Control & Withdrawal: You may withdraw consent or delete child profiles at any time from Settings.',
                              style: TextStyle(fontSize: 13.5, height: 1.5),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    _checkTile(
                      value: _general,
                      onChanged: (v) => setState(() => _general = v),
                      title:
                          'I am the parent or legal guardian and authorize developmental monitoring for my child.',
                    ),
                    _checkTile(
                      value: _privacy,
                      onChanged: (v) => setState(() => _privacy = v),
                      title:
                          'I understand how encrypted local caching and private Supabase parent isolation protect my child’s data.',
                    ),
                    _checkTile(
                      value: _camera,
                      onChanged: (v) => setState(() => _camera = v),
                      title:
                          'I understand camera activities process frames on-device only and never upload raw video.',
                    ),
                    _checkTile(
                      value: _screening,
                      onChanged: (v) => setState(() => _screening = v),
                      title:
                          'I understand NurtureSteps does not diagnose autism or replace professional medical advice.',
                    ),
                  ],
                ),
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: AppTheme.borderLight)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton(
                  key: const Key('consent-accept'),
                  onPressed: _canAccept && !_submitting ? _accept : null,
                  child: _submitting
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('Accept & Continue'),
                ),
                TextButton(
                  key: const Key('consent-decline'),
                  onPressed: _submitting ? null : _decline,
                  child: const Text(
                    'Decline Consent',
                    style: TextStyle(color: AppTheme.highColor),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _checkTile({
    required bool value,
    required ValueChanged<bool> onChanged,
    required String title,
  }) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      color: value ? AppTheme.mintSurface : Colors.white,
      child: CheckboxListTile(
        value: value,
        onChanged: (v) => onChanged(v ?? false),
        controlAffinity: ListTileControlAffinity.leading,
        activeColor: AppTheme.primaryTeal,
        title: Text(title, style: const TextStyle(fontSize: 13)),
      ),
    );
  }
}

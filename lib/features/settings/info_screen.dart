import 'package:flutter/material.dart';

import '../../core/constants/app_config.dart';
import '../../core/constants/disclaimers.dart';
import '../../core/theme/app_theme.dart';
import '../../providers/app_state_provider.dart';

class InfoScreen extends StatelessWidget {
  const InfoScreen({
    super.key,
    required this.title,
    required this.body,
    this.state,
  });

  final String title;
  final String body;
  final AppStateProvider? state;

  static const String _privacyTitle = 'Privacy Policy';
  static const String _termsTitle = 'Terms & Conditions';
  static const String _supportTitle = 'Support Resources';

  static final String _privacyBody = '''
NurtureSteps is designed for early childhood developmental monitoring. Child observations, assessments, and screen-time records are stored locally on this device and are only sent to the server when you explicitly use sync-enabled features. Profile pictures are stored on-device only and are never shared with other parents.

We do not sell personal data. Camera frames are processed on-device and are not saved or uploaded. Review the full medical disclaimer for the scope and limits of this system.
''';

  static final String _termsBody =
      '''
By using NurtureSteps you agree that this system is a developmental screening and monitoring tool, not a medical diagnosis, and does not replace a qualified pediatrician or developmental specialist.

Assessments and observations are indicative references only. Parental consent is required before monitoring a child, and consent may be withdrawn at any time from the consent screen.

Some features require a connection to the NurtureSteps backend (API base: ${AppConfig.apiBaseUrl}). Offline records are queued for later synchronization.
''';

  static const String _supportBody = '''
Support Resources

Help center: help@nurturesteps.example
Technical issues: support@nurturesteps.example

For clinical concerns about your child’s development, consult a pediatrician or child-development specialist.

App version: 1.0.0+1
''';

  factory InfoScreen.privacyPolicy({AppStateProvider? state}) {
    return InfoScreen(title: _privacyTitle, body: _privacyBody, state: state);
  }

  factory InfoScreen.termsAndConditions() {
    return InfoScreen(title: _termsTitle, body: _termsBody);
  }

  factory InfoScreen.supportResources() {
    return InfoScreen(title: _supportTitle, body: _supportBody);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(),
        title: Text(title),
        centerTitle: true,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Text(
                    body,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.6,
                      color: Theme.of(context).brightness == Brightness.dark
                          ? AppTheme.darkTextPrimary
                          : AppTheme.textPrimary,
                    ),
                  ),
                ),
              ),
              if (title == _privacyTitle && state?.hasConsent == true) ...[
                const SizedBox(height: 12),
                Card(
                  child: ListTile(
                    leading: const Icon(
                      Icons.remove_moderator_outlined,
                      color: AppTheme.highColor,
                    ),
                    title: const Text(
                      'Withdraw Parental Consent',
                      style: TextStyle(
                        color: AppTheme.highColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    onTap: () => _withdrawConsent(context),
                  ),
                ),
              ],
              const SizedBox(height: 18),
              Text(
                Disclaimers.medical,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppTheme.textMuted,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _withdrawConsent(BuildContext context) async {
    final provider = state;
    if (provider == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Withdraw Parental Consent'),
        content: const Text(
          'Child monitoring will stop until consent is granted again. Continue?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: AppTheme.highColor),
            child: const Text('Withdraw'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await provider.withdrawConsent();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Parental consent was withdrawn.')),
      );
      Navigator.of(context).pop();
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Consent withdrawal could not be synced: $error'),
          backgroundColor: AppTheme.highColor,
        ),
      );
    }
  }
}

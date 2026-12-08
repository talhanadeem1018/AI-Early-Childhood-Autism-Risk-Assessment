import 'package:flutter/material.dart';

import '../../core/constants/app_config.dart';
import '../../core/localization/app_strings.dart';
import '../../core/services/api_client.dart';

class GeminiConsentDialog extends StatefulWidget {
  const GeminiConsentDialog({super.key, required this.api});

  final ApiClient api;

  @override
  State<GeminiConsentDialog> createState() => _GeminiConsentDialogState();
}

class _GeminiConsentDialogState extends State<GeminiConsentDialog> {
  static const _path = '${AppConfig.apiPrefix}/consent/chatbot-gemini';

  Map<String, dynamic>? _terms;
  bool _busy = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool? enabled}) async {
    try {
      final response = enabled == null
          ? await widget.api.get(_path)
          : await widget.api.post(
              _path,
              body: {
                'enabled': enabled,
                'consent_version': _terms?['consent_version'],
              },
            );
      final data = response['data'];
      if (data is! Map<String, dynamic> ||
          data['enabled'] is! bool ||
          data['consent_version'] is! String ||
          data['notice'] is! String) {
        throw const FormatException('Invalid consent response');
      }
      if (!mounted) return;
      setState(() {
        _terms = data;
        _busy = false;
        _failed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _terms = null;
        _busy = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final terms = _terms;
    final enabled = terms?['enabled'] == true;
    final noticeKey = NurtureLanguage.isUrdu ? 'notice_ur' : 'notice';
    final notice = terms?[noticeKey] ?? terms?['notice'];
    return AlertDialog(
      title: Text(NurtureLanguage.t('Gemini consent', 'Gemini کی اجازت')),
      content: SingleChildScrollView(
        child: _failed
            ? Text(
                NurtureLanguage.t(
                  'Consent status could not be confirmed. Please try again.',
                  'اجازت کی حالت معلوم نہیں ہو سکی۔ دوبارہ کوشش کریں۔',
                ),
              )
            : notice == null
            ? const Center(child: CircularProgressIndicator())
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(notice.toString()),
                  const SizedBox(height: 12),
                  Text(
                    enabled
                        ? NurtureLanguage.t(
                            'Permission granted',
                            'اجازت دی گئی ہے',
                          )
                        : NurtureLanguage.t('Permission off', 'اجازت بند ہے'),
                  ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(NurtureLanguage.t('Close', 'بند کریں')),
        ),
        if (terms != null)
          FilledButton(
            onPressed: _busy
                ? null
                : () {
                    setState(() => _busy = true);
                    _load(enabled: !enabled);
                  },
            child: Text(
              enabled
                  ? NurtureLanguage.t('Revoke', 'اجازت واپس لیں')
                  : NurtureLanguage.t('Allow Gemini', 'Gemini کی اجازت دیں'),
            ),
          ),
      ],
    );
  }
}

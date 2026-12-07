import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../core/localization/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/animated_medical_logo.dart';

class LanguageSelectionScreen extends StatefulWidget {
  const LanguageSelectionScreen({super.key, required this.onCompleted});

  final VoidCallback onCompleted;

  static const String firstLaunchKey = 'nurturesteps_first_launch_done_v1';

  @override
  State<LanguageSelectionScreen> createState() => _LanguageSelectionScreenState();
}

class _LanguageSelectionScreenState extends State<LanguageSelectionScreen> {
  String _selectedLanguage = NurtureLanguage.current;

  Future<void> _submit() async {
    await NurtureLanguage.setLanguage(_selectedLanguage);
    const storage = FlutterSecureStorage();
    try {
      await storage.write(key: LanguageSelectionScreen.firstLaunchKey, value: 'true');
    } catch (_) {}
    widget.onCompleted();
  }

  @override
  Widget build(BuildContext context) {
    final isUrdu = _selectedLanguage == 'ur';

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Card(
                elevation: 3,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const AnimatedMedicalLogo(size: 84),
                      const SizedBox(height: 20),
                      Text(
                        'NurtureSteps',
                        style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: AppTheme.primaryTeal,
                            ),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Which language would you like to use?\nآپ کون سی زبان استعمال کرنا چاہتے ہیں؟',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, height: 1.4),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'You can always change your language later in Settings.\nآپ بعد میں سیٹنگز سے بھی زبان تبدیل کر سکتے ہیں۔',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: Colors.grey, height: 1.3),
                      ),
                      const SizedBox(height: 28),
                      _buildLanguageTile(
                        title: 'English',
                        subtitle: 'Default international format',
                        code: 'en',
                        icon: Icons.language,
                      ),
                      const SizedBox(height: 12),
                      _buildLanguageTile(
                        title: 'اردو',
                        subtitle: 'دائیں سے بائیں (RTL) مکمل سپورٹ',
                        code: 'ur',
                        icon: Icons.translate,
                      ),
                      const SizedBox(height: 28),
                      SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: FilledButton(
                          onPressed: _submit,
                          style: FilledButton.styleFrom(
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          child: Text(
                            isUrdu ? 'جاری رکھیں' : 'Continue',
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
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
      ),
    );
  }

  Widget _buildLanguageTile({
    required String title,
    required String subtitle,
    required String code,
    required IconData icon,
  }) {
    final isSelected = _selectedLanguage == code;
    return InkWell(
      onTap: () {
        setState(() {
          _selectedLanguage = code;
        });
      },
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isSelected ? AppTheme.primaryTeal : Colors.grey.shade300,
            width: isSelected ? 2.5 : 1,
          ),
          color: isSelected
              ? AppTheme.primaryTeal.withValues(alpha: 0.08)
              : Colors.transparent,
        ),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: isSelected ? AppTheme.primaryTeal : Colors.grey.shade200,
              foregroundColor: isSelected ? Colors.white : Colors.black87,
              child: Icon(icon, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: isSelected ? AppTheme.primaryTeal : Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                  ),
                ],
              ),
            ),
            if (isSelected)
              const Icon(Icons.check_circle, color: AppTheme.primaryTeal, size: 24)
            else
              Icon(Icons.radio_button_unchecked, color: Colors.grey.shade400, size: 24),
          ],
        ),
      ),
    );
  }
}

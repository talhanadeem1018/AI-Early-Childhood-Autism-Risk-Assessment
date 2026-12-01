import 'package:flutter/foundation.dart';

import '../services/local_cache_service.dart';

class NurtureLanguage {
  NurtureLanguage._();

  static const String _langKey = 'app_language_v1';
  static final ValueNotifier<String> localeNotifier = ValueNotifier<String>('en');

  static String get current => localeNotifier.value;
  static bool get isUrdu => localeNotifier.value == 'ur';

  static Future<void> initialize() async {
    try {
      await LocalCacheService.instance.initialize();
      final saved = await LocalCacheService.instance.read<String>(_langKey);
      if (saved == 'ur' || saved == 'en') {
        localeNotifier.value = saved!;
      }
    } catch (_) {
      localeNotifier.value = 'en';
    }
  }

  static Future<void> setLanguage(String code) async {
    final normalized = code == 'ur' ? 'ur' : 'en';
    if (localeNotifier.value != normalized) {
      localeNotifier.value = normalized;
    }
    try {
      await LocalCacheService.instance.write(_langKey, normalized);
    } catch (_) {}
  }

  static set current(String code) {
    final normalized = code == 'ur' ? 'ur' : 'en';
    if (localeNotifier.value != normalized) {
      localeNotifier.value = normalized;
    }
  }

  static String t(String english, [String? urdu]) =>
      isUrdu && urdu != null && urdu.isNotEmpty ? urdu : english;

  // Common UI labels
  static String get appName => 'NurtureSteps';
  static String get home => t('Home', 'ہوم');
  static String get children => t('Children', 'بچے');
  static String get activities => t('Activities', 'سرگرمیاں');
  static String get progress => t('Progress', 'پیش رفت');
  static String get profile => t('Profile', 'پروفائل');
  static String get settings => t('Settings', 'ترتیبات');
  static String get chatbot => t('AI Assistant', 'اے آئی اسسٹنٹ');
  static String get logout => t('Log Out', 'لاگ آؤٹ');
  static String get save => t('Save', 'محفوظ کریں');
  static String get cancel => t('Cancel', 'منسوخ کریں');
  static String get back => t('Back', 'واپس');
  static String get next => t('Next', 'اگلا');
  static String get continueText => t('Continue', 'جاری رکھیں');
  static String get submit => t('Submit', 'جمع کرائیں');
  static String get loading => t('Loading...', 'لوڈ ہو رہا ہے...');
  static String get error => t('Error', 'خرابی');
  static String get success => t('Success', 'کامیابی');
  static String get retry => t('Retry', 'دوبارہ کوشش کریں');
  static String get delete => t('Delete', 'حذف کریں');
  static String get edit => t('Edit', 'ترمیم');
  static String get disclaimer => t(
        'Medical Disclaimer: NurtureSteps is a developmental screening and monitoring system, not a medical diagnosis.',
        'طبی وضاحت: نرچر اسٹیپس بچوں کی نشوونما کی اسکریننگ اور نگرانی کا نظام ہے، یہ طبی تشخیص نہیں ہے۔',
      );
}

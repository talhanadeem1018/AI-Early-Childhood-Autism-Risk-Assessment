import 'package:flutter/foundation.dart';

/// Public client configuration for NurtureSteps.
///
/// Only the Supabase project URL and publishable key are kept in the mobile
/// client; private service-role keys and database passwords are never shipped.
class AppConfig {
  AppConfig._();

  static const String appName = 'NurtureSteps';
  static const String consentVersion = '1.0';
  static const String apiPrefix = '/api/v1';

  static const String supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://fdymfqcnljkoknsryrhv.supabase.co',
  );

  static const String supabasePublishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
    defaultValue: 'sb_publishable_SwkgCkA9pezBwiEVSnPwGw_QOxX_Trl',
  );

  static String get passwordResetRedirectUrl {
    if (kIsWeb) {
      return Uri.base.origin;
    }
    return 'nurturesteps://reset-password';
  }

  static const String _configuredBaseUrl = String.fromEnvironment('API_BASE_URL');

  static String get apiBaseUrl {
    if (_configuredBaseUrl.isNotEmpty) {
      return _configuredBaseUrl;
    }
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8000';
    }
    return 'http://127.0.0.1:8000';
  }
}

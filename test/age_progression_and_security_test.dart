import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nurture_steps/core/services/api_client.dart';
import 'package:nurture_steps/core/services/local_cache_service.dart';
import 'package:nurture_steps/core/services/pin_lock_service.dart';
import 'package:nurture_steps/core/services/session_service.dart';
import 'package:nurture_steps/core/utils/age_utils.dart';
import 'package:nurture_steps/models/assessment_model.dart';
import 'package:nurture_steps/providers/app_state_provider.dart';

class _InMemorySecureStorage extends FlutterSecureStorage {
  final Map<String, String> data = {};

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      data[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      data.remove(key);
    } else {
      data[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    data.remove(key);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Calendar-correct age from date of birth', () {
    test('35 completed months are in the 24-35 month group', () {
      final dob = DateTime(2023, 1, 1);
      final now = DateTime(2025, 12, 1); // 35 months
      final age = AgeUtils.breakdown(dob, now: now);

      expect(age.totalMonths, 35);
      expect(age.years, 2);
      expect(age.months, 11);
      expect(age.days, 0);
      expect(AgeUtils.ageBandForMonths(age.totalMonths), '24-35 months');
    });

    test('36 completed months move to the 36-60 month group', () {
      final dob = DateTime(2023, 1, 1);
      final now = DateTime(2026, 1, 1);
      final age = AgeUtils.breakdown(dob, now: now);

      expect(age.totalMonths, 36);
      expect(AgeUtils.ageBandForMonths(age.totalMonths), '36-60 months');
    });

    test('month boundaries use real month lengths', () {
      // Born on a 31st, checked in a 28-day February.
      final age = AgeUtils.breakdown(
        DateTime(2024, 1, 31),
        now: DateTime(2024, 2, 29),
      );
      expect(age.totalMonths, 0);
      expect(age.months, 0);
      expect(age.days, 29);

      final monthEnd = AgeUtils.breakdown(
        DateTime(2024, 1, 31),
        now: DateTime(2024, 3, 1),
      );
      expect(monthEnd.months, 1);
      expect(monthEnd.days, 1);
    });

    test('leap-day birthdays advance by calendar month', () {
      final dob = DateTime(2024, 2, 29);
      expect(AgeUtils.breakdown(dob, now: DateTime(2024, 3, 1)).totalMonths, 0);
      expect(AgeUtils.breakdown(dob, now: DateTime(2025, 3, 1)).totalMonths, 12);
    });

    test('a future birth date never yields a negative age', () {
      final age = AgeUtils.breakdown(
        DateTime(2030, 1, 1),
        now: DateTime(2026, 1, 1),
      );
      expect(age.totalMonths, 0);
      expect(age.years, 0);
    });

    test('days/months/years breakdown is exact for a mid-month date', () {
      final age = AgeUtils.breakdown(
        DateTime(2021, 5, 10),
        now: DateTime(2024, 7, 25),
      );
      expect(age.years, 3);
      expect(age.months, 2);
      expect(age.days, 15);
    });
  });

  group('Automatic age-group transition', () {
    test('no new assessment while the group is unchanged', () {
      expect(
        AgeUtils.needsNewAssessment(
          dateOfBirth: DateTime(2023, 1, 1),
          lastAssessmentAgeGroup: '24-35 months',
          now: DateTime(2025, 12, 1), // 35 months
        ),
        isFalse,
      );
    });

    test('crossing 35 -> 36 months offers a new assessment', () {
      expect(
        AgeUtils.needsNewAssessment(
          dateOfBirth: DateTime(2023, 1, 1),
          lastAssessmentAgeGroup: '24-35 months',
          now: DateTime(2026, 1, 1), // 36 months
        ),
        isTrue,
      );
    });

    test('backend group naming is normalised before comparison', () {
      expect(AgeUtils.normalizeAgeGroup('36_60_months'), '36-60 months');
      expect(AgeUtils.normalizeAgeGroup('24_35_months'), '24-35 months');
      expect(AgeUtils.normalizeAgeGroup('6-11 months'), '6-11 months');

      expect(
        AgeUtils.needsNewAssessment(
          dateOfBirth: DateTime(2023, 1, 1),
          lastAssessmentAgeGroup: '24_35_months',
          now: DateTime(2026, 1, 1),
        ),
        isTrue,
      );
    });

    test('children beyond 60 months are not offered new assessments', () {
      expect(
        AgeUtils.needsNewAssessment(
          dateOfBirth: DateTime(2020, 1, 1),
          lastAssessmentAgeGroup: '36-60 months',
          now: DateTime(2026, 1, 1),
        ),
        isFalse,
      );
    });

    test('no previous assessment means no transition banner', () {
      expect(
        AgeUtils.needsNewAssessment(
          dateOfBirth: DateTime(2023, 1, 1),
          lastAssessmentAgeGroup: null,
          now: DateTime(2026, 1, 1),
        ),
        isFalse,
      );
    });

    test('historical assessment ages stay frozen while the child ages', () {
      final record = AssessmentRecord.fromJson({
        'assessment_id': 'a1',
        'child_id': 'c1',
        'age_group': '24-35 months',
        'total_months': 30,
        'concern_level': 'low',
        'created_at': '2025-06-01T10:00:00Z',
      });

      // The stored age is a snapshot and is never recomputed from today.
      expect(record.ageGroup, '24-35 months');
      expect(record.totalMonths, 30);

      final ageNow = AgeUtils.calculateAgeInMonths(
        DateTime(2023, 1, 1),
        now: DateTime(2026, 1, 1),
      );
      expect(ageNow, 36);
      expect(record.totalMonths, 30);
    });
  });

  group('Provider age refresh', () {
    Future<AppStateProvider> providerWithHistory() async {
      final session = SessionService(
        storage: _InMemorySecureStorage(),
        apiClient: ApiClient(
          baseUrl: 'http://localhost:8000',
          httpClient: MockClient((request) async => http.Response('{}', 404)),
        ),
        skipSupabaseInit: true,
      );
      final cache = LocalCacheService(inMemoryOnly: true);
      await cache.write('child_profiles_v1', [
        {
          'id': 'c1',
          'child_name': 'Ayaan',
          'date_of_birth': '2023-01-01',
          'age_group': 'stale-value-must-not-be-used',
        },
      ]);
      await cache.write('assessments_v1', {
        'c1': [
          {
            'assessment_id': 'a1',
            'child_id': 'c1',
            'age_group': '24-35 months',
            'total_months': 30,
            'concern_level': 'low',
            'created_at': '2025-06-01T10:00:00Z',
          },
        ],
      });

      final provider = AppStateProvider(session: session, cache: cache);
      await provider.initialize();
      return provider;
    }

    test('resume recalculates age from DOB, not a stored age', () async {
      final provider = await providerWithHistory();
      final child = provider.children.first;

      final now = DateTime.now();
      final expectedMonths =
          AgeUtils.calculateAgeInMonths(DateTime(2023, 1, 1), now: now);
      expect(
        AgeUtils.calculateAgeInMonths(child.dateOfBirth),
        expectedMonths,
      );

      var notifications = 0;
      provider.addListener(() => notifications++);
      await provider.handleAppResumed();
      expect(notifications, greaterThan(0));
    });

    test('age-group availability is derived from preserved history', () async {
      final provider = await providerWithHistory();
      final child = provider.children.first;
      final months = AgeUtils.calculateAgeInMonths(child.dateOfBirth);

      // Test data is fixed to a 24-35 month assessment; the indicator must
      // simply reflect whether today's group differs from that snapshot.
      final expected = AgeUtils.needsNewAssessment(
        dateOfBirth: child.dateOfBirth,
        lastAssessmentAgeGroup: '24-35 months',
      );
      expect(provider.needsNewAssessmentForChild(child), expected);
      expect(
        provider.currentAgeGroupForChild(child),
        AgeUtils.ageBandForMonths(months),
      );
    });
  });

  group('Account-specific PIN storage', () {
    test('two accounts on one device have independent PINs', () async {
      final storage = _InMemorySecureStorage();
      final pinService = PinLockService(storage: storage);

      pinService.setActiveAccount('account-a');
      await pinService.setPin('123456');
      expect(await pinService.isPinEnabled(), isTrue);
      expect((await pinService.verifyPin('123456')).success, isTrue);

      pinService.setActiveAccount('account-b');
      expect(await pinService.isPinEnabled(), isFalse);
      expect((await pinService.verifyPin('123456')).success, isFalse);

      pinService.setActiveAccount('account-a');
      expect(await pinService.isPinEnabled(), isTrue);
      expect((await pinService.verifyPin('123456')).success, isTrue);
    });

    test('removing a PIN only affects the active account', () async {
      final storage = _InMemorySecureStorage();
      final pinService = PinLockService(storage: storage);

      pinService.setActiveAccount('account-a');
      await pinService.setPin('111111');
      pinService.setActiveAccount('account-b');
      await pinService.setPin('222222');

      await pinService.removePin(); // removes account-b only
      expect(await pinService.isPinEnabled(), isFalse);

      pinService.setActiveAccount('account-a');
      expect(await pinService.isPinEnabled(), isTrue);
      expect((await pinService.verifyPin('111111')).success, isTrue);
    });

    test('storage keys are namespaced per account', () async {
      final storage = _InMemorySecureStorage();
      final pinService = PinLockService(storage: storage);

      pinService.setActiveAccount('account-a');
      await pinService.setPin('123456');

      expect(
        storage.data.keys.any((key) => key.contains('acct_account-a')),
        isTrue,
      );
      expect(
        storage.data.keys.any((key) => key.contains('acct_account-b')),
        isFalse,
      );
    });
  });

  group('Forgotten-PIN recovery requires account authentication', () {
    SessionService recoverySession(
      _InMemorySecureStorage storage,
      PinLockService pinLock,
      bool acceptPassword,
    ) {
      return SessionService(
        storage: storage,
        pinLock: pinLock,
        skipSupabaseInit: true,
        apiClient: ApiClient(
          baseUrl: 'http://localhost:8000',
          httpClient: MockClient((request) async {
            if (request.url.path == '/api/v1/auth/login') {
              if (!acceptPassword) {
                return http.Response(
                  jsonEncode({'detail': 'Invalid email or password'}),
                  401,
                );
              }
              return http.Response(
                jsonEncode({
                  'success': true,
                  'data': {
                    'user_id': 'u1',
                    'email': 'parent@example.com',
                    'access_token': 'token',
                  },
                }),
                200,
              );
            }
            return http.Response('{}', 404);
          }),
        ),
      );
    }

    test('a wrong password leaves the PIN in place', () async {
      final storage = _InMemorySecureStorage();
      final pinLock = PinLockService(storage: storage);
      pinLock.setActiveAccount('u1');
      await pinLock.setPin('123456');

      final session = recoverySession(storage, pinLock, false);
      await expectLater(
        session.resetPinWithPassword(
          email: 'parent@example.com',
          password: 'wrongpassword',
        ),
        throwsA(isA<ApiException>()),
      );

      expect(await pinLock.isPinEnabled(), isTrue);
      expect((await pinLock.verifyPin('123456')).success, isTrue);
    });

    test('a verified password clears only that account PIN and unlocks',
        () async {
      final storage = _InMemorySecureStorage();
      final pinLock = PinLockService(storage: storage);
      pinLock.setActiveAccount('u1');
      await pinLock.setPin('123456');
      pinLock.setActiveAccount('u2');
      await pinLock.setPin('654321');
      pinLock.setActiveAccount('u1');

      final session = recoverySession(storage, pinLock, true);
      await session.resetPinWithPassword(
        email: 'parent@example.com',
        password: 'correctpassword',
      );

      expect(session.status, SessionStatus.authenticated);
      expect(await pinLock.isPinEnabled(), isFalse);

      // Another account on the same device keeps its own PIN.
      pinLock.setActiveAccount('u2');
      expect(await pinLock.isPinEnabled(), isTrue);
      expect((await pinLock.verifyPin('654321')).success, isTrue);
    });
  });

  group('Assessment history language', () {
    test('history requests the selected language and parses rows', () async {
      String? requestedLanguage;
      final mockHttp = MockClient((request) async {
        if (request.url.path == '/api/v1/assessment/history/c1') {
          requestedLanguage = request.url.queryParameters['language'];
          return http.Response(
            jsonEncode({
              'success': true,
              'data': [
                {
                  'assessment_id': 'a1',
                  'child_id': 'c1',
                  'age_group': '24-35 months',
                  'total_months': 30,
                  'concern_level': 'moderate',
                  'created_at': '2025-06-01T10:00:00Z',
                },
              ],
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final session = SessionService(
        storage: _InMemorySecureStorage(),
        apiClient: ApiClient(
          baseUrl: 'http://localhost:8000',
          httpClient: mockHttp,
        ),
        skipSupabaseInit: true,
      );
      final provider = AppStateProvider(
        session: session,
        cache: LocalCacheService(inMemoryOnly: true),
      );

      await provider.refreshAssessmentHistory('c1', language: 'ur');

      expect(requestedLanguage, 'ur');
      final history = provider.assessmentsForChild('c1');
      expect(history, hasLength(1));
      expect(history.first.ageGroup, '24-35 months');
      expect(history.first.concernLevel, 'moderate');
    });
  });
}

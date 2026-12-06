import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nurture_steps/core/constants/relationships.dart';
import 'package:nurture_steps/core/localization/app_strings.dart';
import 'package:nurture_steps/core/services/api_client.dart';
import 'package:nurture_steps/core/services/local_cache_service.dart';
import 'package:nurture_steps/core/services/session_service.dart';
import 'package:nurture_steps/core/utils/validators.dart';
import 'package:nurture_steps/features/child_profiles/add_child_profile_screen.dart';
import 'package:nurture_steps/features/settings/settings_screen.dart';
import 'package:nurture_steps/models/child_profile.dart';
import 'package:nurture_steps/models/parent_profile.dart';
import 'package:nurture_steps/providers/app_state_provider.dart';

class _InMemorySecureStorage extends FlutterSecureStorage {
  final Map<String, String> _data = {};

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => _data[key];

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
      _data.remove(key);
    } else {
      _data[key] = value;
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
    _data.remove(key);
  }
}

SessionService _sessionWith(MockClient mockHttp) {
  late SessionService session;
  session = SessionService(
    storage: _InMemorySecureStorage(),
    apiClient: ApiClient(
      baseUrl: 'http://localhost:8000',
      httpClient: mockHttp,
      tokenProvider: () => session.readAccessToken(),
    ),
    skipSupabaseInit: true,
  );
  return session;
}

void main() {
  setUp(() async {
    await NurtureLanguage.setLanguage('en');
  });

  group('Optional app lock', () {
    test(
      'login without a configured PIN goes straight to the dashboard',
      () async {
        final mockHttp = MockClient((request) async {
          if (request.url.path == '/api/v1/auth/login') {
            return http.Response(
              jsonEncode({
                'success': true,
                'data': {
                  'user_id': 'parent-1',
                  'email': 'parent@example.com',
                  'access_token': 'jwt-token-123',
                },
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        });

        final session = _sessionWith(mockHttp);
        await session.login(
          email: 'parent@example.com',
          password: 'password123',
        );

        // No PIN was ever enabled, so no setup/lock screen is required.
        expect(session.status, SessionStatus.authenticated);
        expect(session.isAuthenticated, isTrue);

        // Idle locking must not sign a PIN-less parent out.
        session.lockForInactivity();
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(session.status, SessionStatus.authenticated);
      },
    );

    test('registration sends the full name and no phone number', () async {
      Map<String, dynamic>? body;
      final mockHttp = MockClient((request) async {
        if (request.url.path == '/api/v1/auth/register') {
          body = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'user_id': 'parent-1',
                'email': 'parent@example.com',
                'email_verification_required': true,
              },
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final session = _sessionWith(mockHttp);
      await session.register(
        email: 'parent@example.com',
        password: 'password123',
        fullName: 'Ayesha Khan',
      );

      expect(body?['full_name'], 'Ayesha Khan');
      expect(body?.containsKey('phone'), isFalse);
    });
  });

  group('Caregiver relationship', () {
    test('offers every supported relationship option', () {
      final values = CaregiverRelationships.options.map((o) => o.value).toSet();
      expect(
        values,
        containsAll([
          'father',
          'mother',
          'guardian',
          'grandfather',
          'grandmother',
          'other_caregiver',
        ]),
      );
      expect(CaregiverRelationships.isValid('nurse'), isFalse);
    });

    test('shows the free-text relationship for other caregivers', () {
      expect(
        CaregiverRelationships.labelFor(
          CaregiverRelationships.otherCaregiverValue,
          other: 'Nanny',
        ),
        'Nanny',
      );
      expect(CaregiverRelationships.labelFor('mother'), 'Mother');
    });

    test(
      'child profile round-trips relationship, phone and local photo path',
      () {
        final child = ChildProfile.fromJson({
          'id': 'c1',
          'child_name': 'Ayaan',
          'date_of_birth': '2024-01-01',
          'gender': 'male',
          'relationship': 'grandfather',
          'relationship_other': '',
          'phone': '+92 300 1234567',
          'local_photo_path': 'data:image/jpeg;base64,abc123',
        });

        expect(child.relationship, 'grandfather');
        expect(child.phone, '+92 300 1234567');
        expect(child.localPhotoPath, 'data:image/jpeg;base64,abc123');

        final json = child.toJson();
        expect(json['relationship'], 'grandfather');
        expect(json['relationship_other'], '');
        expect(json['local_photo_path'], 'data:image/jpeg;base64,abc123');
        expect(json.containsKey('avatar_path'), isFalse);
      },
    );

    test('parent profile tolerates a missing local photo and empty values', () {
      final profile = ParentProfile.fromJson({'id': 'p1', 'email': 'a@b.com'});
      expect(profile.localPhotoPath, isNull);
      expect(profile.fullName, '');
      expect(profile.relationship, '');
    });
  });

  group('Phone numbers', () {
    test('empty phone is valid for profile and child forms', () {
      expect(Validators.optionalInternationalPhone(''), isNull);
      expect(Validators.optionalInternationalPhone(null), isNull);
      expect(Validators.optionalInternationalPhone('   '), isNull);
    });

    test('international formats are accepted', () {
      expect(Validators.optionalInternationalPhone('+92 300 1234567'), isNull);
      expect(Validators.optionalInternationalPhone('(555) 010-9999'), isNull);
      expect(Validators.optionalInternationalPhone('+44 20 7946 0958'), isNull);
    });

    test('letters and implausible lengths are rejected', () {
      expect(Validators.optionalInternationalPhone('0300-CALL-NOW'), isNotNull);
      expect(Validators.optionalInternationalPhone('12345'), isNotNull);
    });
  });

  group('Add child profile form', () {
    testWidgets('other caregiver selection reveals the specify field', (
      tester,
    ) async {
      final session = _sessionWith(
        MockClient((request) async => http.Response('{}', 404)),
      );
      final provider = AppStateProvider(
        session: session,
        cache: LocalCacheService(inMemoryOnly: true),
      );

      await tester.pumpWidget(
        MaterialApp(home: AddChildProfileScreen(state: provider)),
      );
      await tester.pump();

      expect(find.byKey(const Key('child-relationship-other')), findsNothing);

      await tester.tap(find.byKey(const Key('child-relationship-dropdown')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Other caregiver').last);
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byKey(const Key('child-relationship-other')), findsOneWidget);
      // Phone lives once in the account profile, not on the child form.
      expect(find.textContaining('Phone number'), findsNothing);
    });
  });

  group('Parent profile integration', () {
    test(
      'profile GET loads name, optional phone and relationship without server avatar',
      () async {
        final mockHttp = MockClient((request) async {
          if (request.url.path == '/api/v1/profile' &&
              request.method == 'GET') {
            return http.Response(
              jsonEncode({
                'success': true,
                'data': {
                  'id': 'p1',
                  'email': 'parent@example.com',
                  'full_name': 'Ayesha Khan',
                  'phone': '+92 300 1234567',
                  'relationship': 'mother',
                  'relationship_other': null,
                },
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        });

        final provider = AppStateProvider(
          session: _sessionWith(mockHttp),
          cache: LocalCacheService(inMemoryOnly: true),
        );

        await provider.refreshParentProfile();
        final profile = provider.parentProfile!;
        expect(profile.fullName, 'Ayesha Khan');
        expect(profile.phone, '+92 300 1234567');
        expect(profile.relationship, 'mother');
        expect(profile.localPhotoPath, isNull);
      },
    );

    test(
      'profile PUT sends optional phone and relationship while keeping photo local-only',
      () async {
        Map<String, dynamic>? sent;
        final mockHttp = MockClient((request) async {
          if (request.url.path == '/api/v1/profile' &&
              request.method == 'PUT') {
            sent = jsonDecode(request.body) as Map<String, dynamic>;
            return http.Response(
              jsonEncode({
                'success': true,
                'data': {
                  'id': 'p1',
                  'email': 'parent@example.com',
                  'full_name': sent!['full_name'],
                  'phone': sent!['phone'],
                  'relationship': sent!['relationship'],
                  'relationship_other': sent!['relationship_other'],
                },
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        });

        final provider = AppStateProvider(
          session: _sessionWith(mockHttp),
          cache: LocalCacheService(inMemoryOnly: true),
        );

        await provider.updateParentProfile(
          fullName: 'Ayesha Khan',
          phone: '+92 300 1234567',
          relationship: 'other_caregiver',
          relationshipOther: 'Nanny',
          localPhotoPath: 'data:image/jpeg;base64,localphoto',
        );

        expect(sent?['full_name'], 'Ayesha Khan');
        expect(sent?['phone'], '+92 300 1234567');
        expect(sent?['relationship'], 'other_caregiver');
        expect(sent?['relationship_other'], 'Nanny');
        expect(sent?.containsKey('avatar_path'), isFalse);
        expect(provider.parentProfile?.relationshipOther, 'Nanny');
        expect(
          provider.parentProfile?.localPhotoPath,
          'data:image/jpeg;base64,localphoto',
        );
      },
    );

    test(
      'empty phone is sent as an empty string, not a required value',
      () async {
        Map<String, dynamic>? sent;
        final mockHttp = MockClient((request) async {
          if (request.url.path == '/api/v1/profile' &&
              request.method == 'PUT') {
            sent = jsonDecode(request.body) as Map<String, dynamic>;
            return http.Response(
              jsonEncode({
                'success': true,
                'data': {
                  'id': 'p1',
                  'email': 'parent@example.com',
                  'full_name': 'Ayesha Khan',
                  'phone': '',
                  'relationship': 'guardian',
                  'relationship_other': '',
                },
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        });

        final provider = AppStateProvider(
          session: _sessionWith(mockHttp),
          cache: LocalCacheService(inMemoryOnly: true),
        );

        await provider.updateParentProfile(
          fullName: 'Ayesha Khan',
          phone: '',
          relationship: 'guardian',
        );

        expect(sent?['phone'], '');
        expect(sent?.containsKey('avatar_path'), isFalse);
        expect(provider.parentProfile?.phone, '');
      },
    );
  });

  group('Settings security structure', () {
    testWidgets(
      'Settings exposes Account & Security with App Lock off by default',
      (tester) async {
        final session = _sessionWith(
          MockClient((request) async => http.Response('{}', 404)),
        );
        final provider = AppStateProvider(
          session: session,
          cache: LocalCacheService(inMemoryOnly: true),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: SettingsScreen(state: provider, session: session),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.text('Account & Security'), findsOneWidget);
        expect(find.text('App PIN Protection'), findsOneWidget);
        final toggle = tester.widget<SwitchListTile>(
          find.byKey(const Key('settings-app-lock-switch')),
        );
        expect(toggle.value, isFalse);
      },
    );

    testWidgets('General settings expand profile and language options', (
      tester,
    ) async {
      final session = _sessionWith(
        MockClient((request) async => http.Response('{}', 404)),
      );
      final provider = AppStateProvider(
        session: session,
        cache: LocalCacheService(inMemoryOnly: true),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: SettingsScreen(state: provider, session: session),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Switch Child'), findsOneWidget);
      expect(find.text('Cloud Synchronization'), findsNothing);
      expect(find.text('Withdraw Parental Consent'), findsNothing);

      await tester.tap(find.text('Profile Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Change Username'), findsOneWidget);

      await tester.tap(find.text('Language'));
      await tester.pumpAndSettle();
      expect(find.text('English'), findsOneWidget);
    });
  });
}

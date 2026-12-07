import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nurture_steps/core/localization/app_strings.dart';
import 'package:nurture_steps/core/services/api_client.dart';
import 'package:nurture_steps/core/services/local_cache_service.dart';
import 'package:nurture_steps/core/services/session_service.dart';
import 'package:nurture_steps/core/utils/display_name_formatter.dart';
import 'package:nurture_steps/features/settings/settings_screen.dart';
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
  }) async =>
      _data[key];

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

http.Response _json(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    NurtureLanguage.current = 'en';
  });

  group('DisplayNameFormatter', () {
    test('formats email fallback cleanly when saved name is absent', () {
      expect(
        DisplayNameFormatter.parentHeading(
          savedFullName: '',
          email: 'talhanadeem1018@gmail.com',
        ),
        'Talhanadeem',
      );
      expect(
        DisplayNameFormatter.parentHeading(
          savedFullName: '',
          email: 'ayesha_khan.99@example.com',
        ),
        'Ayesha Khan',
      );
      expect(
        DisplayNameFormatter.parentHeading(
          savedFullName: '',
          email: 'talhaNadeem@example.com',
        ),
        'Talha Nadeem',
      );
      expect(
        DisplayNameFormatter.parentHeading(
          savedFullName: 'Dr. Sara Ali',
          email: 'sara123@example.com',
        ),
        'Dr. Sara Ali',
      );
    });
  });

  group('Account restoration after login', () {
    test(
      'restores profile, children, assessments, drafts, report metadata and chat history',
      () async {
        final mockHttp = MockClient((request) async {
          switch (request.url.path) {
            case '/api/v1/auth/login':
              return _json({
                'success': true,
                'data': {
                  'user_id': 'parent-1',
                  'email': 'talhanadeem1018@gmail.com',
                  'access_token': 'tok-1',
                },
              });
            case '/api/v1/profile':
              return _json({
                'success': true,
                'data': {
                  'id': 'parent-1',
                  'email': 'talhanadeem1018@gmail.com',
                  'full_name': 'Talha Nadeem',
                },
              });
            case '/api/v1/children/':
              return _json({
                'success': true,
                'data': [
                  {
                    'id': 'child-1',
                    'child_name': 'Ayaan',
                    'date_of_birth': '2024-02-01',
                    'gender': 'male',
                  },
                  {
                    'id': 'child-2',
                    'child_name': 'Zara',
                    'date_of_birth': '2023-06-15',
                    'gender': 'female',
                  },
                ],
              });
            case '/api/v1/assessment/history/child-1':
              return _json({
                'success': true,
                'data': [
                  {
                    'assessment_id': 'assess-1',
                    'child_id': 'child-1',
                    'age_group': '24-35 months',
                    'total_months': 25,
                    'concern_level': 'low',
                    'created_at': '2026-10-01T10:00:00Z',
                  },
                ],
              });
            case '/api/v1/assessment/history/child-2':
              return _json({'success': true, 'data': []});
            case '/api/v1/assessment/drafts/child-1':
              return _json({
                'success': true,
                'data': {
                  'resume_status': 'current',
                  'draft': {
                    'id': 'draft-1',
                    'child_id': 'child-1',
                    'status': 'active',
                    'original_answers': {'q1': 'usually'},
                    'confirmed_answers': {},
                    'follow_up_responses': [],
                    'current_question_id': 'q2',
                  },
                },
              });
            case '/api/v1/assessment/reports/assess-1':
              return _json({
                'success': true,
                'data': {
                  'assessment_id': 'assess-1',
                  'status': 'ready',
                  'report': {
                    'id': 'rep-1',
                    'assessment_id': 'assess-1',
                    'child_id': 'child-1',
                    'file_name': 'GrowSteps_Assessment_Report_rep-1.pdf',
                    'status': 'ready',
                    'created_at': '2026-10-01T10:05:00Z',
                  },
                },
              });
            case '/api/v1/chatbot/history/child-1':
              return _json([
                {
                  'id': 'msg-1',
                  'role': 'user',
                  'content': 'How is Ayaan doing?',
                  'language': 'en',
                },
              ]);
            case '/api/v1/chatbot/history/child-2':
              return _json([]);
            case '/api/v1/consent':
              return _json({
                'success': true,
                'data': {
                  'parent_id': 'parent-1',
                  'consent_version': '1.0',
                  'general_consent': true,
                  'accepted_at': '2026-09-01T00:00:00Z',
                  'withdrawn_at': null,
                },
              });
            default:
              return _json({'detail': 'Not found'}, 404);
          }
        });

        final session = _sessionWith(mockHttp);
        await session.login(
          email: 'talhanadeem1018@gmail.com',
          password: 'password123',
        );
        final provider = AppStateProvider(
          session: session,
          cache: LocalCacheService(inMemoryOnly: true),
        );
        await provider.initialize();

        expect(provider.restoreError, isNull);
        expect(provider.parentProfile?.fullName, 'Talha Nadeem');
        expect(provider.children.length, 2);
        expect(provider.activeChild?.id, 'child-1');
        expect(provider.assessmentsForChild('child-1').length, 1);
        expect(provider.hasActiveDraft('child-1'), isTrue);
        expect(
          provider.reportMetadataForAssessment('assess-1')?['status'],
          'ready',
        );
        expect(provider.reportsForChild('child-1').length, 1);
        expect(provider.chatHistoryForChild('child-1').length, 1);
        expect(provider.hasConsent, isTrue);
      },
    );

    test(
      'distinguishes failed children request from genuinely empty account',
      () async {
        final mockHttp = MockClient((request) async {
          if (request.url.path == '/api/v1/auth/login') {
            return _json({
              'success': true,
              'data': {
                'user_id': 'parent-1',
                'email': 'p@example.com',
                'access_token': 'tok-1',
              },
            });
          }
          if (request.url.path == '/api/v1/profile') {
            return _json({
              'success': true,
              'data': {'id': 'parent-1', 'email': 'p@example.com'},
            });
          }
          if (request.url.path == '/api/v1/children/') {
            return _json({'detail': 'Database temporarily unavailable'}, 503);
          }
          return _json({'success': true, 'data': null});
        });

        final session = _sessionWith(mockHttp);
        await session.login(email: 'p@example.com', password: 'password123');
        final provider = AppStateProvider(
          session: session,
          cache: LocalCacheService(inMemoryOnly: true),
        );
        final error = await provider.restoreAccountAfterLogin();

        expect(error, isNotNull);
        expect(provider.restoreError, contains('Database temporarily unavailable'));
        expect(provider.children, isEmpty);
      },
    );
  });

  group('SettingsScreen Switch Child, Theme, and Delete Account', () {
    testWidgets(
      'Switch Child lists parent children, switches active child, and Theme/Delete Account behave honestly',
      (tester) async {
        final mockHttp = MockClient((request) async {
          switch (request.url.path) {
            case '/api/v1/auth/login':
              return _json({
                'success': true,
                'data': {
                  'user_id': 'parent-1',
                  'email': 'talhanadeem1018@gmail.com',
                  'access_token': 'tok-1',
                },
              });
            case '/api/v1/profile':
              return _json({
                'success': true,
                'data': {
                  'id': 'parent-1',
                  'email': 'talhanadeem1018@gmail.com',
                  'full_name': '',
                },
              });
            case '/api/v1/children/':
              return _json({
                'success': true,
                'data': [
                  {
                    'id': 'child-1',
                    'child_name': 'Ayaan',
                    'date_of_birth': '2024-02-01',
                    'gender': 'male',
                  },
                  {
                    'id': 'child-2',
                    'child_name': 'Zara',
                    'date_of_birth': '2023-06-15',
                    'gender': 'female',
                  },
                ],
              });
            case '/api/v1/assessment/history/child-1':
            case '/api/v1/assessment/history/child-2':
            case '/api/v1/chatbot/history/child-1':
            case '/api/v1/chatbot/history/child-2':
              return _json({'success': true, 'data': []});
            default:
              return _json({'detail': 'Not Found'}, 404);
          }
        });

        final session = _sessionWith(mockHttp);
        final provider = AppStateProvider(
          session: session,
          cache: LocalCacheService(inMemoryOnly: true),
        );
        addTearDown(provider.dispose);
        await tester.runAsync(() async {
          await session.login(
            email: 'talhanadeem1018@gmail.com',
            password: 'password123',
          );
          await provider.initialize();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: SettingsScreen(state: provider, session: session),
          ),
        );
        await tester.pumpAndSettle();

        // Email fallback name is displayed
        expect(find.text('Talhanadeem'), findsOneWidget);
        expect(find.text('Ayaan'), findsOneWidget);

        // Switch Child popup
        await tester.tap(find.byKey(const Key('settings-switch-child')));
        await tester.pumpAndSettle();

        expect(find.text('Add Another Child'), findsOneWidget);
        expect(find.text('Zara'), findsOneWidget);

        await tester.tap(find.text('Zara'));
        await tester.pumpAndSettle();

        expect(provider.activeChild?.id, 'child-2');

        // Theme switching
        await tester.tap(find.text('Theme'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Dark'));
        await tester.pumpAndSettle();
        expect(provider.themeMode, ThemeMode.dark);

        // Delete Account does not fake success when backend returns 404
        await tester.ensureVisible(find.text('Delete Account'));
        await tester.tap(find.text('Delete Account'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'password123');
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Account deletion is not supported'),
          findsOneWidget,
        );
        expect(session.isAuthenticated, isTrue);
      },
    );
  });
}

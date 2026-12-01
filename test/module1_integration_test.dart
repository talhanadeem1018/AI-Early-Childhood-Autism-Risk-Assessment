import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nurture_steps/core/localization/app_strings.dart';
import 'package:nurture_steps/core/services/api_client.dart';
import 'package:nurture_steps/core/widgets/main_app_shell.dart';
import 'package:nurture_steps/core/services/local_cache_service.dart';
import 'package:nurture_steps/core/services/session_service.dart';
import 'package:nurture_steps/features/assessment/assessment_result_screen.dart';
import 'package:nurture_steps/features/assessment/assessment_screen.dart';
import 'package:nurture_steps/models/assessment_model.dart';
import 'package:nurture_steps/models/child_profile.dart';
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

void main() {
  setUp(() async {
    await NurtureLanguage.setLanguage('en');
  });

  group('Module 1 FastAPI Integration', () {
    test('SessionService authenticates via FastAPI and handles 401 expiration', () async {
      final storage = _InMemorySecureStorage();
      var return401 = false;

      final mockHttp = MockClient((request) async {
        if (request.url.path == '/api/v1/auth/login') {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'user_id': 'parent-1',
                'email': 'parent@example.com',
                'access_token': 'jwt-token-123',
                'refresh_token': 'refresh-123',
              },
            }),
            200,
          );
        }
        if (request.url.path == '/api/v1/auth/me') {
          if (return401) {
            return http.Response(
              jsonEncode({'detail': 'Invalid or expired token'}),
              401,
            );
          }
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'user_id': 'parent-1',
                'email': 'parent@example.com',
              },
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      late SessionService session;
      final api = ApiClient(
        baseUrl: 'http://localhost:8000',
        httpClient: mockHttp,
        tokenProvider: () => session.readAccessToken(),
        onUnauthorized: () => session.handleUnauthorized(),
      );
      session = SessionService(
        storage: storage,
        apiClient: api,
        skipSupabaseInit: true,
      );

      await session.login(email: 'parent@example.com', password: 'password123');
      expect(session.user?.id, 'parent-1');
      expect(await session.readAccessToken(), 'jwt-token-123');

      return401 = true;
      await session.restore();
      expect(session.status, SessionStatus.unauthenticated);
      expect(session.user, isNull);
    });

    test('AppStateProvider integrates questionnaire, follow-ups, drafts, submit, details, and PDF reports', () async {
      final requests = <String>[];
      final mockHttp = MockClient((request) async {
        http.Response jsonResp(Object body, [int status = 200]) =>
            http.Response.bytes(
              utf8.encode(jsonEncode(body)),
              status,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
        requests.add('${request.method} ${request.url.path}?${request.url.query}');
        if (request.url.path == '/api/v1/children/' && request.method == 'POST') {
          return jsonResp({
            'success': true,
            'data': {
              'id': 'child-1',
              'child_name': 'Ayaan',
              'date_of_birth': '2024-01-01',
              'gender': 'male',
            },
          });
        }
        if (request.url.path == '/api/v1/assessment/questionnaire/child-1') {
          final lang = request.url.queryParameters['language'] ?? 'en';
          return jsonResp({
            'success': true,
            'data': {
              'child_id': 'child-1',
              'age': {'total_months': 24, 'age_group': '24_35_months'},
              'assessment_available': true,
              'questions': [
                {
                  'id': 'q1',
                  'question_text': lang == 'ur' ? 'سوال 1' : 'Question 1',
                  'domain': 'communication',
                  'polarity': 'skill',
                  'is_red_flag': false,
                  'clarification_tip': 'Tip 1',
                },
              ],
              'answer_options': [
                {
                  'option_value': 'usually',
                  'option_label': lang == 'ur' ? 'عام طور پر' : 'Usually',
                  'sort_order': 1,
                },
                {
                  'option_value': 'not_sure',
                  'option_label': lang == 'ur' ? 'یقین نہیں' : 'Not Sure',
                  'sort_order': 4,
                },
              ],
            },
          });
        }
        if (request.url.path == '/api/v1/assessment/drafts' && request.method == 'POST') {
          return jsonResp({
            'success': true,
            'data': {
              'id': 'draft-1',
              'child_id': 'child-1',
              'status': 'active',
              'original_answers': {'q1': 'not_sure'},
              'confirmed_answers': {},
              'follow_up_responses': [],
              'current_question_id': 'q1',
              'age_group': '24_35_months',
              'questionnaire_fingerprint': 'fp-1',
            },
          });
        }
        if (request.url.path == '/api/v1/assessment/follow-ups') {
          return jsonResp({
            'success': true,
            'data': {
              'child_id': 'child-1',
              'assessment_available': true,
              'counted_answers': 0,
              'eligible_developmental_questions': 1,
              'response_coverage_percentage': 0.0,
              'information_status': 'insufficient_information',
              'requires_more_information': true,
              'follow_ups': [
                {
                  'follow_up_id': 'fu-1',
                  'question_id': 'q1',
                  'prompt': 'Can you observe this during play?',
                  'response_options': [
                    {'value': 'still_unsure', 'label': 'Still unsure'},
                  ],
                  'allows_skip': true,
                  'requires_explicit_final_answer': false,
                  'priority': 1,
                },
              ],
            },
          });
        }
        if (request.url.path == '/api/v1/assessment/submit') {
          return jsonResp({
            'success': true,
            'data': {
              'assessment_id': 'assess-1',
              'child_id': 'child-1',
              'status': 'insufficient_information',
              'concern_level': 'insufficient_information',
              'concern_percentage': null,
              'total_score': 0,
              'maximum_score': 0,
              'eligible_developmental_questions': 1,
              'counted_answers': 0,
              'not_sure_answers': 1,
              'response_coverage_percentage': 0.0,
              'information_status': 'insufficient_information',
              'domain_coverage': {},
              'warnings': ['At least 3 scored answers required.'],
              'domains': {},
              'main_domains': {
                'communication': {
                  'concern_percentage': null,
                  'counted_questions': 0,
                  'is_flagged': false,
                },
              },
              'parent_concerns': [],
              'disclaimer': 'Screening only.',
            },
          });
        }
        if (request.url.path == '/api/v1/assessment/history/child-1') {
          return jsonResp({'success': true, 'data': []});
        }
        if (request.url.path == '/api/v1/assessment/reports/assess-1/generate') {
          return jsonResp({
            'success': true,
            'data': {
              'reused': false,
              'report': {
                'id': 'rep-1',
                'status': 'ready',
                'file_name': 'GrowSteps_Assessment_Report.pdf',
                'language': 'en',
              },
            },
          });
        }
        return jsonResp({}, 404);
      });

      final api = ApiClient(baseUrl: 'http://localhost:8000', httpClient: mockHttp);
      final session = SessionService(
        storage: _InMemorySecureStorage(),
        apiClient: api,
        skipSupabaseInit: true,
      );
      final provider = AppStateProvider(
        session: session,
        cache: LocalCacheService(inMemoryOnly: true),
      );

      await provider.addChildProfile(
        childName: 'Ayaan',
        dateOfBirth: DateTime(2024, 1, 1),
        gender: 'male',
      );
      expect(provider.children.first.id, 'child-1');

      final qUr = await provider.fetchQuestionnaire('child-1', language: 'ur');
      expect(qUr.questions.first.text, 'سوال 1');
      expect(qUr.answerOptions.first.label, 'عام طور پر');

      final draft = await provider.saveDraftToServer(
        childId: 'child-1',
        answers: {'q1': 'not_sure'},
        currentQuestionId: 'q1',
      );
      expect(draft.id, 'draft-1');

      final fu = await provider.fetchFollowUpReview(
        childId: 'child-1',
        answers: {'q1': 'not_sure'},
      );
      expect(fu.followUps.length, 1);

      final result = await provider.submitAssessment(
        child: provider.children.first,
        questions: qUr.questions,
        answers: {'q1': 'not_sure'},
        draftId: draft.id,
      );
      expect(result.concernLevel, 'insufficient_information');
      expect(result.concernPercentage, isNull);
      expect(result.warnings, isNotEmpty);

      final rep = await provider.generateAssessmentReport('assess-1');
      expect((rep['report'] as Map)['language'], 'en');
    });

    testWidgets('AssessmentScreen renders one question at a time and AssessmentResultScreen handles insufficient_information', (tester) async {
      final child = ChildProfile(
        id: 'c1',
        childName: 'Zara',
        dateOfBirth: DateTime(2024, 1, 1),
      );
      final questions = [
        const AssessmentQuestion(
          id: 'q1',
          text: 'Does your child respond to their name?',
          domain: 'communication',
          polarity: 'skill',
          isRedFlag: true,
          clarificationTip: 'Call from behind.',
          sourceReference: 'M-CHAT',
        ),
        const AssessmentQuestion(
          id: 'q2',
          text: 'Does your child smile back?',
          domain: 'social_interaction',
          polarity: 'skill',
          isRedFlag: false,
          clarificationTip: 'Smile warmly.',
          sourceReference: 'CDC',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: AssessmentScreen(
            child: child,
            overrideQuestions: questions,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Question 1 of 2'), findsOneWidget);
      expect(find.text('Does your child respond to their name?'), findsOneWidget);

      await tester.tap(find.byKey(const Key('assessment-option-usually')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('assessment-next')));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Question 2 of 2'), findsOneWidget);

      final insufficientRecord = AssessmentRecord(
        id: 'a1',
        childId: 'c1',
        ageGroup: '24_35_months',
        totalMonths: 24,
        status: 'insufficient_information',
        concernLevel: 'insufficient_information',
        concernPercentage: null,
        totalScore: 0,
        maximumScore: 0,
        countedAnswers: 1,
        notSureAnswers: 9,
        domains: const [],
        mainDomains: const [
          AssessmentDomainScore(
            domain: 'communication',
            concernPercentage: null,
            countedQuestions: 0,
          ),
        ],
        flaggedDomains: const [],
        escalationReasons: const [],
        warnings: const ['Minimum 3 scored answers required.'],
        summaryMessage: 'Please clarify Not Sure answers.',
        disclaimer: 'Medical Disclaimer: Screening only.',
        createdAt: DateTime(2026, 1, 1),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AssessmentResultScreen(
            child: child,
            result: insufficientRecord,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Insufficient Information'), findsOneWidget);
      expect(find.text('Minimum 3 scored answers required.'), findsOneWidget);
      expect(find.byKey(const Key('result-pdf-report-btn')), findsOneWidget);
    });
  });

  group('Module 1 assessment details and server age', () {
    test('AssessmentRecord parses /details shape and merges history aggregates', () {
      final details = AssessmentRecord.fromJson({
        'assessment_id': 'assess-1',
        'child_id': 'child-1',
        'assessment_date': '2026-02-01T10:00:00Z',
        'age_at_assessment': {
          'total_months': 24,
          'age_group': '24_35_months',
        },
        'concern': {
          'level': 'moderate',
          'percentage': 41.5,
          'status': 'complete',
        },
        'domain_results': {
          'communication': {
            'concern_percentage': 40.0,
            'counted_questions': 3,
          },
          'social': {'concern_percentage': 50.0, 'counted_questions': 2},
          'cognitive': {'concern_percentage': null, 'counted_questions': 0},
          'motor': {'concern_percentage': 25.0, 'counted_questions': 2},
          'behavioral': {'concern_percentage': 33.0, 'counted_questions': 2},
        },
        'guidance': {'title': 'Moderate Developmental Concern'},
        'medical_disclaimer': 'Screening only.',
      });

      expect(details.id, 'assess-1');
      expect(details.concernLevel, 'moderate');
      expect(details.concernPercentage, 41.5);
      expect(details.status, 'complete');
      expect(details.mainDomains.length, 5);
      expect(
        details.mainDomains.map((d) => d.domain),
        containsAll([
          'communication',
          'social',
          'cognitive',
          'motor',
          'behavioral',
        ]),
      );

      final historyRow = AssessmentRecord.fromJson({
        'id': 'assess-1',
        'child_id': 'child-1',
        'concern_level': 'moderate',
        'concern_percentage': 41.5,
        'total_score': 12,
        'maximum_score': 20,
        'counted_answers': 9,
        'not_sure_answers': 2,
        'created_at': '2026-02-01T10:00:00Z',
        'main_domains': {
          'communication': {
            'concern_percentage': 40.0,
            'counted_questions': 3,
          },
        },
        'domains': {
          'attention': {'concern_percentage': 40.0, 'counted_questions': 3},
        },
      });

      final merged = details.mergeFallback(historyRow);
      expect(merged.countedAnswers, 9);
      expect(merged.notSureAnswers, 2);
      expect(merged.totalScore, 12);
      expect(merged.maximumScore, 20);
      expect(merged.mainDomains.length, 5);
      expect(merged.domains.length, 1);
    });

    test('calculateChildAgeOnServer posts DOB to the public age endpoint', () async {
      final requests = <http.Request>[];
      final mockHttp = MockClient((request) async {
        requests.add(request);
        if (request.url.path == '/api/v1/assessment/calculate-age') {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'total_months': 24,
                'age_group': '24-35 months',
              },
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final api = ApiClient(
        baseUrl: 'http://localhost:8000',
        httpClient: mockHttp,
      );
      final session = SessionService(
        storage: _InMemorySecureStorage(),
        apiClient: api,
        skipSupabaseInit: true,
      );
      final provider = AppStateProvider(
        session: session,
        cache: LocalCacheService(inMemoryOnly: true),
      );

      final data = await provider.calculateChildAgeOnServer(
        DateTime(2024, 1, 5),
      );

      expect(data['total_months'], 24);
      expect(data['age_group'], '24-35 months');
      expect(requests, hasLength(1));
      expect(requests.single.method, 'POST');
      expect(requests.single.url.path, '/api/v1/assessment/calculate-age');
      expect(requests.single.url.queryParameters['date_of_birth'], '2024-01-05');
      expect(requests.single.headers.containsKey('Authorization'), isFalse);
    });
  });

  group('Module 1 live-test fixes', () {
    http.Response jsonResponse(Object body, [int status = 200]) =>
        http.Response.bytes(
          utf8.encode(jsonEncode(body)),
          status,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );

    Map<String, dynamic> draftJson(String id, [Map<String, dynamic>? body]) => {
          'id': id,
          'child_id': 'child-1',
          'status': 'active',
          'original_answers': body?['answers'] ?? <String, dynamic>{},
          'confirmed_answers': body?['confirmed_answers'] ?? <String, dynamic>{},
          'follow_up_responses': body?['clarifications'] ?? <dynamic>[],
          'current_question_id': body?['current_question_id'],
          'age_group': '24_35_months',
          'questionnaire_fingerprint': 'fp-1',
        };

    testWidgets('shell floating buttons have unique hero tags', (tester) async {
      final session = SessionService(
        skipSupabaseInit: true,
        apiClient: ApiClient(
          httpClient: MockClient(
            (_) async => jsonResponse({'success': true, 'data': []}),
          ),
        ),
      );
      final provider = AppStateProvider(
        session: session,
        cache: LocalCacheService(inMemoryOnly: true),
      );

      await tester.pumpWidget(
        MaterialApp(home: MainAppShell(session: session, state: provider)),
      );
      await tester.pump(const Duration(milliseconds: 100));

      final tags = tester
          .widgetList<FloatingActionButton>(
            find.byType(FloatingActionButton),
          )
          .map((fab) => fab.heroTag)
          .toList();
      expect(tags.length, greaterThanOrEqualTo(2));
      expect(tags.every((tag) => tag != null), isTrue);
      expect(tags.toSet().length, tags.length);
    });

    test('consent is not granted when the endpoint is missing', () async {
      final api = ApiClient(
        baseUrl: 'http://localhost:8000',
        httpClient: MockClient(
          (_) async => jsonResponse({'detail': 'Not Found'}, 404),
        ),
      );
      final session = SessionService(
        storage: _InMemorySecureStorage(),
        apiClient: api,
        skipSupabaseInit: true,
      );
      final provider = AppStateProvider(
        session: session,
        cache: LocalCacheService(inMemoryOnly: true),
      );

      await expectLater(provider.acceptConsent(), throwsA(isA<ApiException>()));
      expect(provider.hasConsent, isFalse);
      expect(provider.pendingSyncCount, 0);
    });

    test('concurrent submissions and draft fetches share one request', () async {
      var submitCount = 0;
      var draftFetchCount = 0;
      final mockHttp = MockClient((request) async {
        if (request.url.path == '/api/v1/assessment/submit') {
          submitCount++;
          await Future<void>.delayed(const Duration(milliseconds: 30));
          return jsonResponse({
            'success': true,
            'data': {
              'assessment_id': 'assess-1',
              'child_id': 'child-1',
              'status': 'typical',
              'concern_level': 'low',
              'concern_percentage': 10,
              'total_score': 1,
              'maximum_score': 10,
              'created_at': '2026-01-01T00:00:00Z',
              'domains': {},
              'main_domains': {},
              'warnings': [],
            },
          });
        }
        if (request.url.path == '/api/v1/assessment/drafts/child-1') {
          draftFetchCount++;
          await Future<void>.delayed(const Duration(milliseconds: 30));
          return jsonResponse({
            'success': true,
            'data': {
              ...draftJson('draft-1'),
              'resume_status': 'current',
            },
          });
        }
        if (request.url.path == '/api/v1/assessment/history/child-1') {
          return jsonResponse({'success': true, 'data': []});
        }
        return jsonResponse({}, 404);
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
      final child = ChildProfile(
        id: 'child-1',
        childName: 'Ayaan',
        dateOfBirth: DateTime(2024, 1, 1),
      );

      final submissions = await Future.wait([
        provider.submitAssessment(
          child: child,
          questions: const [],
          answers: const {'q1': 'usually'},
        ),
        provider.submitAssessment(
          child: child,
          questions: const [],
          answers: const {'q1': 'usually'},
        ),
      ]);
      expect(submissions.map((r) => r.id), everyElement('assess-1'));
      expect(submitCount, 1);

      final drafts = await Future.wait([
        provider.fetchActiveDraft('child-1'),
        provider.fetchActiveDraft('child-1'),
      ]);
      expect(drafts.map((d) => d?.draft.id), everyElement('draft-1'));
      expect(draftFetchCount, 1);
    });

    testWidgets('draft writes serialize and recover from 409 without duplicates',
        (tester) async {
      var creates = 0;
      var updates = 0;
      var followUpCalls = 0;
      var concurrentDraftWrites = 0;
      var maxConcurrentDraftWrites = 0;
      var draftFetchCount = 0;
      final savedAnswers = <Map<String, dynamic>>[];

      final mockHttp = MockClient((request) async {
        if (request.url.path ==
            '/api/v1/assessment/questionnaire/child-1') {
          return jsonResponse({
            'success': true,
            'data': {
              'child_id': 'child-1',
              'age': {'total_months': 24, 'age_group': '24_35_months'},
              'assessment_available': true,
              'questions': [
                {
                  'id': 'q1',
                  'question_text': 'Question 1',
                  'domain': 'communication',
                  'polarity': 'skill',
                  'is_red_flag': false,
                  'clarification_tip': 'Tip 1',
                },
                {
                  'id': 'q2',
                  'question_text': 'Question 2',
                  'domain': 'social',
                  'polarity': 'skill',
                  'is_red_flag': false,
                  'clarification_tip': 'Tip 2',
                },
              ],
              'answer_options': [
                {'option_value': 'usually', 'option_label': 'Usually', 'sort_order': 1},
                {'option_value': 'not_sure', 'option_label': 'Not Sure', 'sort_order': 4},
              ],
            },
          });
        }
        if (request.url.path == '/api/v1/assessment/drafts/child-1' &&
            request.method == 'GET') {
          draftFetchCount++;
          if (draftFetchCount == 1) return jsonResponse({}, 404);
          return jsonResponse({
            'success': true,
            'data': {
              ...draftJson('draft-9'),
              'resume_status': 'current',
            },
          });
        }
        if (request.url.path == '/api/v1/assessment/drafts' &&
            request.method == 'POST') {
          creates++;
          return jsonResponse({'detail': 'An active draft already exists.'}, 409);
        }
        if (request.url.path == '/api/v1/assessment/drafts/draft-9' &&
            request.method == 'PUT') {
          updates++;
          concurrentDraftWrites++;
          if (concurrentDraftWrites > maxConcurrentDraftWrites) {
            maxConcurrentDraftWrites = concurrentDraftWrites;
          }
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          savedAnswers.add(Map<String, dynamic>.from(body['answers'] as Map));
          await Future<void>.delayed(const Duration(milliseconds: 40));
          concurrentDraftWrites--;
          return jsonResponse({'success': true, 'data': draftJson('draft-9', body)});
        }
        if (request.url.path == '/api/v1/assessment/follow-ups') {
          followUpCalls++;
          await Future<void>.delayed(const Duration(milliseconds: 40));
          return jsonResponse({
            'success': true,
            'data': {
              'child_id': 'child-1',
              'assessment_available': true,
              'counted_answers': 1,
              'eligible_developmental_questions': 2,
              'response_coverage_percentage': 50,
              'information_status': 'more_information_needed',
              'requires_more_information': true,
              'follow_ups': [
                {
                  'follow_up_id': 'fu-1',
                  'question_id': 'q2',
                  'prompt': 'Can you observe this during play?',
                  'response_options': [
                    {'value': 'still_unsure', 'label': 'Still unsure'},
                  ],
                  'allows_skip': true,
                  'requires_explicit_final_answer': false,
                  'priority': 1,
                },
              ],
            },
          });
        }
        return jsonResponse({}, 404);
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
      final child = ChildProfile(
        id: 'child-1',
        childName: 'Ayaan',
        dateOfBirth: DateTime(2024, 1, 1),
      );

      await tester.pumpWidget(
        MaterialApp(home: AssessmentScreen(child: child, state: provider)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Question 1'), findsOneWidget);

      // Two rapid answers: the first save hits 409 and adopts the existing
      // draft; the second answer must be written by the same serialized queue.
      await tester.tap(find.byKey(const Key('assessment-option-usually')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('assessment-option-not_sure')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      expect(creates, 1);
      expect(updates, greaterThanOrEqualTo(1));
      expect(maxConcurrentDraftWrites, 1);
      expect(savedAnswers.last['q1'], 'not_sure');
      expect(draftFetchCount, 2);

      // Move to question 2, answer it, then double-tap Next: the tap guard
      // must issue only one follow-up request.
      await tester.tap(find.byKey(const Key('assessment-next')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Question 2'), findsOneWidget);
      await tester.tap(find.byKey(const Key('assessment-option-usually')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.byKey(const Key('assessment-next')));
      await tester.tap(find.byKey(const Key('assessment-next')));
      await tester.pump(const Duration(milliseconds: 300));

      expect(followUpCalls, 1);
      expect(find.text('Can you observe this during play?'), findsOneWidget);
    });
  });
}

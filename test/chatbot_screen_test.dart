import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nurture_steps/core/localization/app_strings.dart';
import 'package:nurture_steps/core/services/session_service.dart';
import 'package:nurture_steps/features/chatbot/chatbot_screen.dart';
import 'package:nurture_steps/models/child_profile.dart';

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

Future<SessionService> _session() async {
  final storage = _InMemorySecureStorage();
  await storage.write(key: 'nurturesteps_access_token', value: 'test-token');
  return SessionService(
    storage: storage,
    skipSupabaseInit: true,
    skipBootstrap: true,
  );
}

ChildProfile _child(String id, String name) => ChildProfile(
      id: id,
      childName: name,
      dateOfBirth: DateTime(2024, 1, 1),
    );

Widget _wrap(Widget child) => MaterialApp(home: child);

void main() {
  setUp(() async {
    await NurtureLanguage.setLanguage('en');
  });

  testWidgets('shows selected child name and loads saved history', (tester) async {
    final session = await _session();
    final client = MockClient((request) async {
      if (request.url.path.contains('/history/')) {
        return http.Response(
          jsonEncode([
            {
              "id": "m1",
              "conversation_id": "c1",
              "role": "assistant",
              "message_type": "text",
              "content": "Saved greeting from backend",
              "language": "en",
              "metadata": <String, dynamic>{},
              "status": "sent",
              "created_at": "2026-01-01T00:00:00Z",
            }
          ]),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('{}', 404);
    });

    await tester.pumpWidget(
      _wrap(
        ChatbotScreen(
          session: session,
          child: _child('child-1', 'Ayesha'),
          httpClient: client,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Ayesha'), findsWidgets);
    expect(find.text('Saved greeting from backend'), findsOneWidget);
  });

  testWidgets('sends child_id and renders reply with activity link', (tester) async {
    final session = await _session();
    String? sentBody;
    final client = MockClient((request) async {
      if (request.method == 'POST' && request.url.path.contains('/message')) {
        sentBody = request.body;
        return http.Response(
          jsonEncode({
            "reply": "Here is an activity.",
            "language": "en",
            "response_source": "deterministic",
            "follow_up_question": "Want more?",
            "recommended_activity_ids": ["a1"],
            "recommended_activities": [
              {
                "activity_id": "a1",
                "title": "Talk and Sing",
                "purpose": "Encourage vocal turn-taking.",
                "domain": "communication",
                "instructions": ["Face your baby.", "Repeat sounds."],
                "materials": ["None"],
                "duration_minutes": 10,
                "safety_guidance": "Support the baby safely.",
                "link": "https://www.cdc.gov/act-early/",
                "non_therapy_notice": "Not therapy.",
              }
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('[]', 200, headers: {'content-type': 'application/json'});
    });

    await tester.pumpWidget(
      _wrap(
        ChatbotScreen(
          session: session,
          child: _child('child-1', 'Ayesha'),
          httpClient: client,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'suggest activities');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();

    expect(sentBody, isNotNull);
    expect(sentBody, contains('"child_id":"child-1"'));
    expect(find.text('Here is an activity.'), findsOneWidget);
    expect(find.text('Talk and Sing'), findsOneWidget);
    expect(find.text('Approved reference'), findsOneWidget);
    expect(find.text('Want more?'), findsOneWidget);
  });

  testWidgets('shows error and retries on failure', (tester) async {
    final session = await _session();
    var attempts = 0;
    final client = MockClient((request) async {
      if (request.method == 'POST' && request.url.path.contains('/message')) {
        attempts++;
        if (attempts == 1) {
          return http.Response('{"detail":"unavailable"}', 503);
        }
        return http.Response(
          jsonEncode({"reply": "Recovered reply", "language": "en"}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('[]', 200, headers: {'content-type': 'application/json'});
    });

    await tester.pumpWidget(
      _wrap(
        ChatbotScreen(
          session: session,
          child: _child('child-1', 'Ayesha'),
          httpClient: client,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'hello');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();

    expect(find.textContaining('temporarily unavailable'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('Recovered reply'), findsOneWidget);
    expect(attempts, 2);
  });

  testWidgets('switches child and discards stale responses', (tester) async {
    final session = await _session();
    final client = MockClient((request) async {
      final path = request.url.path;
      if (path.contains('/history/child-1')) {
        return http.Response(
          jsonEncode([
            {
              "id": "a",
              "conversation_id": "c1",
              "role": "assistant",
              "message_type": "text",
              "content": "History for child one",
              "language": "en",
              "metadata": <String, dynamic>{},
              "status": "sent",
              "created_at": "2026-01-01T00:00:00Z",
            }
          ]),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (path.contains('/history/child-2')) {
        return http.Response(
          jsonEncode([
            {
              "id": "b",
              "conversation_id": "c2",
              "role": "assistant",
              "message_type": "text",
              "content": "History for child two",
              "language": "en",
              "metadata": <String, dynamic>{},
              "status": "sent",
              "created_at": "2026-01-01T00:00:00Z",
            }
          ]),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('[]', 200, headers: {'content-type': 'application/json'});
    });

    await tester.pumpWidget(
      _wrap(
        ChatbotScreen(
          session: session,
          child: _child('child-1', 'Ayesha'),
          children: [_child('child-1', 'Ayesha'), _child('child-2', 'Bilal')],
          httpClient: client,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('History for child one'), findsOneWidget);

    // Open the child dropdown and select the second child.
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bilal').last);
    await tester.pumpAndSettle();

    expect(find.text('History for child two'), findsOneWidget);
    expect(find.text('History for child one'), findsNothing);
  });

  testWidgets('copy response copies full text with link and confirms',
      (tester) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    String? copied;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));

    final session = await _session();
    var requests = 0;
    final client = MockClient((request) async {
      if (request.url.path.contains('/history/') ||
          request.url.path.contains('/message')) {
        requests++;
      }
      if (request.url.path.contains('/history/')) {
        return http.Response(
          jsonEncode([
            {
              "id": "m1",
              "conversation_id": "c1",
              "role": "assistant",
              "message_type": "text",
              "content": "Try singing together.",
              "language": "en",
              "metadata": {
                "ai_response": {
                  "reply": "Try singing together.",
                  "language": "en",
                  "follow_up_question": "Want more tips?",
                  "recommended_activities": [
                    {
                      "activity_id": "a1",
                      "title": "Sing Together",
                      "purpose": "Encourage vocal turn-taking.",
                      "link": "https://www.cdc.gov/act-early/"
                    }
                  ]
                }
              },
              "status": "sent",
              "created_at": "2026-01-01T00:00:00Z",
            }
          ]),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('[]', 200,
          headers: {'content-type': 'application/json'});
    });

    await tester.pumpWidget(
      _wrap(
        ChatbotScreen(
          session: session,
          child: _child('child-1', 'Ayesha'),
          httpClient: client,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('copy-response')), findsOneWidget);
    await tester.tap(find.byKey(const Key('copy-response')));
    await tester.pumpAndSettle();

    expect(copied, isNotNull);
    expect(copied, contains('Try singing together.'));
    expect(copied, contains('Want more tips?'));
    expect(copied, contains('https://www.cdc.gov/act-early/'));
    expect(find.text('Response copied'), findsOneWidget);
    expect(requests, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('copy confirmation is localized for Urdu', (tester) async {
    NurtureLanguage.current = 'ur';
    addTearDown(() => NurtureLanguage.current = 'en');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));

    final session = await _session();
    final client = MockClient((request) async {
      if (request.url.path.contains('/history/')) {
        return http.Response(
          jsonEncode([
            {
              "id": "m1",
              "conversation_id": "c1",
              "role": "assistant",
              "message_type": "text",
              "content": "اردو جواب",
              "language": "ur",
              "metadata": <String, dynamic>{},
              "status": "sent",
              "created_at": "2026-01-01T00:00:00Z",
            }
          ]),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('[]', 200,
          headers: {'content-type': 'application/json'});
    });

    await tester.pumpWidget(
      _wrap(
        ChatbotScreen(
          session: session,
          child: _child('child-1', 'Ayesha'),
          httpClient: client,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('copy-response')));
    await tester.pumpAndSettle();

    expect(find.text('جواب کاپی ہو گیا'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('new chat creates a conversation and routes messages to it',
      (tester) async {
    final session = await _session();
    String? createBody;
    String? createUrl;
    String? messageBody;
    final client = MockClient((request) async {
      if (request.method == 'POST' &&
          request.url.path.contains('/conversations')) {
        createBody = request.body;
        createUrl = request.url.toString();
        return http.Response(
          jsonEncode({
            "id": "conv-2",
            "parent_id": "parent-1",
            "child_id": "child-1",
            "title": "New Chat",
            "created_at": "2026-02-01T00:00:00Z",
            "updated_at": "2026-02-01T00:00:00Z",
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (request.method == 'POST' && request.url.path.contains('/message')) {
        messageBody = request.body;
        return http.Response(
          jsonEncode({
            "reply": "New conversation reply.",
            "language": "en",
            "response_source": "deterministic",
            "recommended_activities": [],
            "follow_up_question": null,
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (request.url.path.contains('/conversations/')) {
        return http.Response('[]', 200,
            headers: {'content-type': 'application/json'});
      }
      if (request.url.path.contains('/history/')) {
        return http.Response('[]', 200,
            headers: {'content-type': 'application/json'});
      }
      return http.Response('{}', 404);
    });

    await tester.pumpWidget(
      _wrap(
        ChatbotScreen(
          session: session,
          child: _child('child-1', 'Ayesha'),
          httpClient: client,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('new-chat')), findsOneWidget);
    await tester.tap(find.byKey(const Key('new-chat')));
    await tester.pumpAndSettle();

    expect(createBody, isNotNull);
    expect(createUrl, contains('child-1'));
    expect(find.textContaining('Welcome!'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'hello');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();

    expect(messageBody, isNotNull);
    expect(messageBody, contains('conv-2'));
    expect(find.text('New conversation reply.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('conversation menu lists titles and switches history',
      (tester) async {
    final session = await _session();
    String? messageBody;
    final client = MockClient((request) async {
      if (request.url.path.contains('/conversations/')) {
        return http.Response(
          jsonEncode([
            {
              "id": "conv-1",
              "parent_id": "parent-1",
              "child_id": "child-1",
              "title": "Alpha",
              "created_at": "2026-01-01T00:00:00Z",
              "updated_at": "2026-01-02T00:00:00Z",
            },
            {
              "id": "conv-2",
              "parent_id": "parent-1",
              "child_id": "child-1",
              "title": "Beta",
              "created_at": "2026-01-03T00:00:00Z",
              "updated_at": "2026-01-04T00:00:00Z",
            },
          ]),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (request.method == 'POST' && request.url.path.contains('/message')) {
        messageBody = request.body;
        return http.Response(
          jsonEncode({
            "reply": "Beta reply.",
            "language": "en",
            "response_source": "deterministic",
            "recommended_activities": [],
            "follow_up_question": null,
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (request.url.path.contains('/history/')) {
        return http.Response('[]', 200,
            headers: {'content-type': 'application/json'});
      }
      return http.Response('{}', 404);
    });

    await tester.pumpWidget(
      _wrap(
        ChatbotScreen(
          session: session,
          child: _child('child-1', 'Ayesha'),
          httpClient: client,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('conversation-history')));
    await tester.pumpAndSettle();

    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Beta'), findsOneWidget);

    await tester.tap(find.text('Beta'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'hello');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();

    expect(messageBody, isNotNull);
    expect(messageBody, contains('conv-2'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('new chat failure shows an error message', (tester) async {
    final session = await _session();
    final client = MockClient((request) async {
      if (request.method == 'POST' &&
          request.url.path.contains('/conversations')) {
        return http.Response('{"detail":"unavailable"}', 500,
            headers: {'content-type': 'application/json'});
      }
      if (request.url.path.contains('/conversations/')) {
        return http.Response('[]', 200,
            headers: {'content-type': 'application/json'});
      }
      if (request.url.path.contains('/history/')) {
        return http.Response('[]', 200,
            headers: {'content-type': 'application/json'});
      }
      return http.Response('{}', 404);
    });

    await tester.pumpWidget(
      _wrap(
        ChatbotScreen(
          session: session,
          child: _child('child-1', 'Ayesha'),
          httpClient: client,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('new-chat')));
    await tester.pumpAndSettle();

    expect(
      find.text('Could not start a new conversation. Please retry.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
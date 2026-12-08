import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nurture_steps/core/localization/app_strings.dart';
import 'package:nurture_steps/core/services/api_client.dart';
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

http.Response _reply(String text, {Map<String, dynamic> fields = const {}}) =>
    http.Response(
      jsonEncode({'reply': text, 'language': 'en', ...fields}),
      200,
      headers: {'content-type': 'application/json'},
    );

Future<void> _send(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.tap(find.byIcon(Icons.send));
  await tester.pump();
}

Future<void> _selectChild(WidgetTester tester, String name) async {
  await tester.tap(find.byType(DropdownButton<String>));
  await tester.pump(const Duration(milliseconds: 350));
  await tester.tap(find.text(name).last);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() async {
    await NurtureLanguage.setLanguage('en');
  });

  testWidgets('Gemini consent requires an explicit opt-in and supports revocation', (tester) async {
    var enabled = false;
    final changes = <bool>[];
    final httpClient = MockClient((request) async {
      expect(request.url.path, '/api/v1/consent/chatbot-gemini');
      expect(request.headers['authorization'], 'Bearer test-token');
      if (request.method == 'POST') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['consent_version'], '1.0');
        enabled = body['enabled'] as bool;
        changes.add(enabled);
      }
      return http.Response(jsonEncode({
        'success': true,
        'data': {
          'enabled': enabled,
          'consent_version': '1.0',
          'notice': 'Optional permission for reduced Gemini processing.',
        },
      }), 200);
    });
    final session = SessionService(
      apiClient: ApiClient(
        baseUrl: 'https://example.test',
        httpClient: httpClient,
        tokenProvider: () async => 'test-token',
      ),
      skipSupabaseInit: true,
      skipBootstrap: true,
    );
    await tester.pumpWidget(_wrap(ChatbotScreen(
      session: session,
      child: _child('child-1', 'Test Child'),
    )));
    await tester.tap(find.byTooltip('Gemini consent'));
    await tester.pumpAndSettle();
    expect(find.text('Permission off'), findsOneWidget);
    expect(changes, isEmpty);
    await tester.tap(find.text('Allow Gemini'));
    await tester.pumpAndSettle();
    expect(find.text('Permission granted'), findsOneWidget);
    await tester.tap(find.text('Revoke'));
    await tester.pumpAndSettle();
    expect(find.text('Permission off'), findsOneWidget);
    expect(changes, [true, false]);
  });

  testWidgets('opens on the selected child with a fresh greeting', (tester) async {
    final requests = <String>[];
    final client = MockClient((request) async {
      requests.add(request.url.path);
      return http.Response('[{"content":"Saved greeting from backend"}]', 200);
    });
    await tester.pumpWidget(_wrap(ChatbotScreen(
      session: await _session(), child: _child('child-1', 'Ayesha'), httpClient: client,
    )));
    await tester.pumpAndSettle();
    expect(find.textContaining('Ayesha'), findsWidgets);
    expect(find.text('How can I help you?'), findsOneWidget);
    expect(find.text('Saved greeting from backend'), findsNothing);
    expect(requests, isEmpty);
  });

  testWidgets('Android chat opens the IME on tap and keeps it on Send', (tester) async {
    await tester.pumpWidget(_wrap(ChatbotScreen(
      session: await _session(),
      child: _child('child-1', 'Test Child'),
      httpClient: MockClient((_) async => _reply('Try taking turns.')),
    )));
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.enterText(find.byType(TextField), 'How can we take turns?');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(find.text('Try taking turns.'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isTrue);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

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
    final requestIds = <String>[];
    final client = MockClient((request) async {
      if (request.method == 'POST' && request.url.path.contains('/message')) {
        attempts++;
        requestIds.add(jsonDecode(request.body)['request_id'] as String);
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
    expect(requestIds[1], requestIds[0]);
    expect(find.text('hello'), findsOneWidget);
  });

  testWidgets('denied messages cannot retry and reopening starts fresh', (tester) async {
    final session = await _session();
    final requests = <String>[];
    final client = MockClient((request) async {
      requests.add(request.url.path);
      return http.Response('{"detail":"internal fixture detail"}', 403);
    });
    final screen = _wrap(ChatbotScreen(
      session: session,
      child: _child('child-1', 'Ayesha'),
      httpClient: client,
    ));
    await tester.pumpWidget(screen);
    await tester.enterText(find.byType(TextField), 'private turn');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();
    expect(find.textContaining('unavailable to this account'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
    expect(find.textContaining('internal fixture detail'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(screen);
    await tester.pumpAndSettle();
    expect(find.text('private turn'), findsNothing);
    expect(requests, ['/api/v1/chatbot/message']);
  });

  testWidgets('switching children discards a late assistant reply', (tester) async {
    final pending = Completer<http.Response>();
    final childrenSent = <String>[];
    final client = MockClient((request) async {
      final child = jsonDecode(request.body)['child_id'] as String;
      childrenSent.add(child);
      return child == 'child-1' ? await pending.future : _reply('Reply for Bilal');
    });
    await tester.pumpWidget(_wrap(ChatbotScreen(
      session: await _session(), child: _child('child-1', 'Ayesha'),
      children: [_child('child-1', 'Ayesha'), _child('child-2', 'Bilal')], httpClient: client,
    )));
    await _send(tester, 'First child question');
    await _selectChild(tester, 'Bilal');
    await _send(tester, 'Second child question');
    await tester.pumpAndSettle();
    pending.complete(_reply('Private late reply for Ayesha'));
    await tester.pumpAndSettle();
    expect(childrenSent, ['child-1', 'child-2']);
    expect(find.text('First child question'), findsNothing);
    expect(find.text('Private late reply for Ayesha'), findsNothing);
    expect(find.text('Reply for Bilal'), findsOneWidget);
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
      requests++;
      expect(request.url.path, '/api/v1/chatbot/message');
      return _reply('Try singing together.', fields: {
        'follow_up_question': 'Want more tips?',
        'recommended_activities': [
          {
            'activity_id': 'a1', 'title': 'Sing Together',
            'purpose': 'Encourage vocal turn-taking.',
            'link': 'https://www.cdc.gov/act-early/',
          },
        ],
      });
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

    await _send(tester, 'Suggest an activity');
    await tester.pumpAndSettle();
    final copy = find.byKey(const Key('copy-response')).last;
    await tester.ensureVisible(copy);
    await tester.tap(copy);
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
      expect(request.url.path, '/api/v1/chatbot/message');
      return _reply('اردو جواب', fields: {'language': 'ur'});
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

    await _send(tester, 'گھریلو سرگرمیاں بتائیں');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('copy-response')));
    await tester.pumpAndSettle();

    expect(find.text('جواب کاپی ہو گیا'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('successive turns use the child message endpoint', (tester) async {
    final bodies = <Map<String, dynamic>>[];
    final client = MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.url.path, '/api/v1/chatbot/message');
      bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
      return _reply('Reply ${bodies.length}');
    });
    await tester.pumpWidget(_wrap(ChatbotScreen(
      session: await _session(), child: _child('child-1', 'Ayesha'), httpClient: client,
    )));
    expect(find.byKey(const Key('new-chat')), findsNothing);
    for (final message in ['first', 'second']) {
      await _send(tester, message);
      await tester.pumpAndSettle();
    }
    expect(bodies.map((b) => b['child_id']), ['child-1', 'child-1']);
    expect(bodies.map((b) => b['message']), ['first', 'second']);
    expect(bodies.every((b) => !b.containsKey('conversation_id')), isTrue);
    expect(bodies.every((b) => b['request_id'] is String), isTrue);
    expect(bodies.first['request_id'], isNot(bodies.last['request_id']));
    expect(find.text('Reply 2'), findsOneWidget);
  });

  testWidgets('a reopened screen can recall backend memory without loading the transcript', (tester) async {
    final turns = <String, List<String>>{};
    final client = MockClient((request) async {
      expect(request.url.path, '/api/v1/chatbot/message');
      final body = jsonDecode(request.body);
      final saved = turns.putIfAbsent(body['child_id'] as String, () => []);
      final previous = saved.isEmpty ? 'First turn saved' : saved.last;
      saved.add(body['message'] as String);
      return _reply(previous);
    });
    final screen = _wrap(ChatbotScreen(
      session: await _session(), child: _child('child-1', 'Ayesha'), httpClient: client,
    ));
    await tester.pumpWidget(screen);
    await _send(tester, 'My child likes trains.');
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(screen);
    await tester.pumpAndSettle();
    expect(find.text('My child likes trains.'), findsNothing);
    expect(find.byKey(const Key('conversation-history')), findsNothing);
    await _send(tester, 'What did I tell you?');
    await tester.pumpAndSettle();
    expect(find.text('My child likes trains.'), findsOneWidget);
    expect(turns['child-1'], ['My child likes trains.', 'What did I tell you?']);
  });

  testWidgets('switching children clears a failed turn and its retry', (tester) async {
    final sent = <Map<String, dynamic>>[];
    final client = MockClient((request) async {
      expect(request.url.path, '/api/v1/chatbot/message');
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      sent.add(body);
      return body['child_id'] == 'child-1' ? http.Response('{}', 503) : _reply('Second child reply');
    });
    await tester.pumpWidget(_wrap(ChatbotScreen(
      session: await _session(), child: _child('child-1', 'Ayesha'),
      children: [_child('child-1', 'Ayesha'), _child('child-2', 'Bilal')], httpClient: client,
    )));
    await _send(tester, 'First child message');
    await tester.pumpAndSettle();
    expect(find.text('Retry'), findsOneWidget);
    await _selectChild(tester, 'Bilal');
    expect(find.text('Retry'), findsNothing);
    expect(find.text('First child message'), findsNothing);
    await _send(tester, 'Second child message');
    await tester.pumpAndSettle();
    expect(sent.map((b) => b['child_id']), ['child-1', 'child-2']);
    expect(sent[1]['message'], 'Second child message');
    expect(sent[1]['request_id'], isNot(sent[0]['request_id']));
    expect(find.text('Second child reply'), findsOneWidget);
  });
}

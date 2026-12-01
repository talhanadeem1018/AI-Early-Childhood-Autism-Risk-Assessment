import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nurture_steps/core/services/api_client.dart';
import 'package:nurture_steps/core/services/local_cache_service.dart';
import 'package:nurture_steps/core/services/session_service.dart';
import 'package:nurture_steps/features/analytics/home_dashboard_screen.dart';
import 'package:nurture_steps/features/home_guidance/activity_details_screen.dart';
import 'package:nurture_steps/models/activity_model.dart';
import 'package:nurture_steps/models/child_profile.dart';
import 'package:nurture_steps/providers/app_state_provider.dart';

ApiClient _offlineApiClient() => ApiClient(
      httpClient: MockClient(
        (_) async => throw http.ClientException('offline'),
      ),
    );

void main() {
  testWidgets('Dashboard renders real empty counters when child has no records yet',
      (tester) async {
    final session = SessionService(
      skipSupabaseInit: true,
      apiClient: ApiClient(
        httpClient: MockClient((request) async {
          if (request.url.path == '/api/v1/children/' &&
              request.method == 'POST') {
            return http.Response(
              '{"success":true,"data":{"id":"c-1","child_name":"Zara","date_of_birth":"2025-01-15","gender":"female"}}',
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response('{"success":true,"data":[]}', 200);
        }),
      ),
    );
    final provider = AppStateProvider(
      session: session,
      cache: LocalCacheService(inMemoryOnly: true),
    );
    await provider.addChildProfile(
      childName: 'Zara',
      dateOfBirth: DateTime(2025, 1, 15),
      gender: 'female',
    );

    await tester.pumpWidget(
      MaterialApp(home: HomeDashboardScreen(state: provider)),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Zara'), findsOneWidget);
    expect(find.text('Not done'), findsOneWidget);
    expect(find.text('0m'), findsOneWidget);
    expect(find.text('None yet'), findsOneWidget);
  });

  testWidgets('ActivityDetailsScreen updates status to Completed and supports undo',
      (tester) async {
    final session = SessionService(
      skipSupabaseInit: true,
      apiClient: _offlineApiClient(),
    );
    final provider = AppStateProvider(
      session: session,
      cache: LocalCacheService(inMemoryOnly: true),
    );
    final child = ChildProfile(
      id: 'c-1',
      childName: 'Zara',
      dateOfBirth: DateTime(2025, 1, 15),
    );
    const activity = DevelopmentalActivity(
      activityId: 'comm_12_23_name_and_point',
      title: 'Name Everyday Objects',
      description: 'Point to familiar items.',
      domain: 'communication',
      minAgeMonths: 12,
      maxAgeMonths: 23,
      objective: 'Build vocabulary',
      requiredMaterials: ['Picture book'],
      steps: ['Point and name clearly'],
      estimatedDurationMinutes: 10,
      safetyGuidance: 'Use board books.',
      sourceReference: 'CDC Act Early',
      datasetVersion: '1.0.0',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ActivityDetailsScreen(
          child: child,
          activity: activity,
          state: provider,
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Track Completion (PENDING)'), findsOneWidget);
    await tester.ensureVisible(find.text('Mark Completed'));
    await tester.tap(find.text('Mark Completed'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Track Completion (COMPLETED)'), findsOneWidget);
    expect(find.text('Undo / Reset to Pending'), findsOneWidget);
  });
}

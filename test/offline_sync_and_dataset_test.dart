import 'package:flutter_test/flutter_test.dart';
import 'package:nurture_steps/core/services/api_client.dart';
import 'package:nurture_steps/core/services/dataset_loader_service.dart';
import 'package:nurture_steps/core/services/local_cache_service.dart';
import 'package:nurture_steps/core/services/sync_queue_service.dart';
import 'package:nurture_steps/models/sync_item_model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('DatasetLoaderService loads all bundled authentic JSON datasets', () async {
    final ds = DatasetLoaderService.instance;
    final milestones = await ds.loadMilestones();
    final guidelines = await ds.loadScreenTimeGuidelines();
    final activities = await ds.loadHomeActivities();
    final cameraActs = await ds.loadGuidedCameraActivities();
    final questions18m = await ds.loadOfflineQuestionsForAge(18);

    expect(milestones.length, greaterThanOrEqualTo(8));
    expect((guidelines['age_guidelines'] as List).length, 5);
    expect(activities.length, greaterThanOrEqualTo(15));
    expect(cameraActs.length, 4);
    expect(questions18m.length, 12);
  });

  test('SyncQueueService orders and deduplicates queued offline records', () async {
    final queue = SyncQueueService(
      api: ApiClient(baseUrl: 'http://127.0.0.1:9'),
      cache: LocalCacheService(inMemoryOnly: true),
    );
    await queue.initialize();

    await queue.enqueue(
      SyncQueueItem(
        id: 'item-2',
        operationType: 'screen_time_create',
        endpoint: '/api/v1/screen-time/',
        method: 'POST',
        payload: {'duration_minutes': 20},
        createdAt: DateTime(2026, 11, 27, 10, 5),
      ),
    );
    await queue.enqueue(
      SyncQueueItem(
        id: 'item-1',
        operationType: 'child_create',
        endpoint: '/api/v1/children/',
        method: 'POST',
        payload: {'child_name': 'Ayaan'},
        createdAt: DateTime(2026, 11, 27, 10, 0),
      ),
    );
    // Re-enqueuing same id replaces without duplicating
    await queue.enqueue(
      SyncQueueItem(
        id: 'item-2',
        operationType: 'screen_time_create',
        endpoint: '/api/v1/screen-time/',
        method: 'POST',
        payload: {'duration_minutes': 25},
        createdAt: DateTime(2026, 11, 27, 10, 5),
      ),
    );

    expect(queue.pendingCount, 2);
    expect(queue.items.first.id, 'item-1');
    expect(queue.items.last.payload['duration_minutes'], 25);
  });
}

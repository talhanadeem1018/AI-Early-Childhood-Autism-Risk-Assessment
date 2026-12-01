import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import '../../models/sync_item_model.dart';
import 'api_client.dart';
import 'local_cache_service.dart';

/// Ordered offline sync queue that retries when connectivity returns.
class SyncQueueService extends ChangeNotifier {
  SyncQueueService({
    required ApiClient api,
    LocalCacheService? cache,
  })  : _api = api,
        _cache = cache ?? LocalCacheService.instance;

  static const String _queueKey = 'pending_sync_queue_v1';

  final ApiClient _api;
  final LocalCacheService _cache;

  List<SyncQueueItem> _queue = [];
  bool _isSyncing = false;
  DateTime? _lastSyncedAt;
  String? _lastError;
  StreamSubscription<List<ConnectivityResult>>? _connSub;

  List<SyncQueueItem> get items => List.unmodifiable(_queue);
  int get pendingCount => _queue.length;
  bool get isSyncing => _isSyncing;
  DateTime? get lastSyncedAt => _lastSyncedAt;
  String? get lastError => _lastError;

  Future<void> initialize() async {
    final raw = await _cache.readList(_queueKey);
    _queue = raw.map(SyncQueueItem.fromJson).toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    notifyListeners();

    try {
      _connSub ??= Connectivity().onConnectivityChanged.listen((results) {
        final online = results.any((r) => r != ConnectivityResult.none);
        if (online && _queue.isNotEmpty) {
          flush();
        }
      });
    } catch (_) {
      // Headless tests may not implement connectivity platform channel.
    }
  }

  Future<void> enqueue(SyncQueueItem item) async {
    // Prevent duplicate entries with same ID
    _queue.removeWhere((existing) => existing.id == item.id);
    _queue.add(item);
    _queue.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    await _saveQueue();
    notifyListeners();
  }

  Future<void> _saveQueue() async {
    await _cache.write(_queueKey, _queue.map((e) => e.toJson()).toList());
  }

  Future<void> flush() async {
    if (_isSyncing || _queue.isEmpty) return;
    _isSyncing = true;
    _lastError = null;
    notifyListeners();

    final remaining = <SyncQueueItem>[];
    var stopProcessing = false;

    for (var i = 0; i < _queue.length; i++) {
      final item = _queue[i];
      if (stopProcessing) {
        remaining.add(item);
        continue;
      }
      try {
        switch (item.method.toUpperCase()) {
          case 'POST':
            await _api.post(item.endpoint, body: item.payload);
            break;
          case 'PUT':
            await _api.put(item.endpoint, body: item.payload);
            break;
          case 'DELETE':
            await _api.delete(item.endpoint);
            break;
        }
      } on ApiException catch (err) {
        if (err.isNetworkError || err.statusCode >= 500) {
          _lastError = err.message;
          remaining.add(
            item.copyWith(
              retryCount: item.retryCount + 1,
              lastError: err.message,
            ),
          );
          stopProcessing = true;
        } else if (err.statusCode == 401) {
          _lastError = 'Session expired; sign in to resume sync.';
          remaining.add(item);
          stopProcessing = true;
        } else {
          // Non-retryable validation conflict: retain error visibility if <= 3 retries, else drop
          if (item.retryCount < 1) {
            remaining.add(
              item.copyWith(
                retryCount: item.retryCount + 1,
                lastError: err.message,
              ),
            );
          }
        }
      } catch (err) {
        _lastError = err.toString();
        remaining.add(
          item.copyWith(retryCount: item.retryCount + 1, lastError: _lastError),
        );
        stopProcessing = true;
      }
    }

    _queue = remaining;
    if (_queue.isEmpty) {
      _lastSyncedAt = DateTime.now();
    }
    await _saveQueue();
    _isSyncing = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _connSub?.cancel();
    super.dispose();
  }
}

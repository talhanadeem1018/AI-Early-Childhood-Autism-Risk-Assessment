class SyncQueueItem {
  const SyncQueueItem({
    required this.id,
    required this.operationType,
    required this.endpoint,
    required this.method,
    required this.payload,
    required this.createdAt,
    this.retryCount = 0,
    this.lastError,
  });

  final String id;
  final String operationType;
  final String endpoint;
  final String method; // POST | PUT | DELETE
  final Map<String, dynamic> payload;
  final DateTime createdAt;
  final int retryCount;
  final String? lastError;

  SyncQueueItem copyWith({int? retryCount, String? lastError}) => SyncQueueItem(
        id: id,
        operationType: operationType,
        endpoint: endpoint,
        method: method,
        payload: payload,
        createdAt: createdAt,
        retryCount: retryCount ?? this.retryCount,
        lastError: lastError,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'operation_type': operationType,
        'endpoint': endpoint,
        'method': method,
        'payload': payload,
        'created_at': createdAt.toIso8601String(),
        'retry_count': retryCount,
        'last_error': lastError,
      };

  factory SyncQueueItem.fromJson(Map<String, dynamic> json) {
    return SyncQueueItem(
      id: (json['id'] ?? '').toString(),
      operationType: (json['operation_type'] ?? '').toString(),
      endpoint: (json['endpoint'] ?? '').toString(),
      method: (json['method'] ?? 'POST').toString(),
      payload: Map<String, dynamic>.from((json['payload'] as Map?) ?? {}),
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.now(),
      retryCount: (json['retry_count'] as num?)?.toInt() ?? 0,
      lastError: json['last_error'] as String?,
    );
  }
}

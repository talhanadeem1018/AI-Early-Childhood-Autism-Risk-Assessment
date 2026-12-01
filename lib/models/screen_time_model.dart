class ScreenTimeEntry {
  const ScreenTimeEntry({
    required this.id,
    required this.childId,
    required this.entryDate,
    required this.durationMinutes,
    required this.category,
    required this.sessionCount,
    this.device = 'tablet',
    this.supervised = true,
    this.behaviorTags = const [],
    this.notes = '',
    this.isPendingSync = false,
  });

  final String id;
  final String childId;
  final DateTime entryDate;
  final int durationMinutes;
  final String category; // educational | entertainment | gaming_video
  final int sessionCount;
  final String device;
  final bool supervised;
  final List<String> behaviorTags;
  final String notes;
  final bool isPendingSync;

  String get formattedDate =>
      '${entryDate.year.toString().padLeft(4, '0')}-${entryDate.month.toString().padLeft(2, '0')}-${entryDate.day.toString().padLeft(2, '0')}';

  Map<String, dynamic> toApiPayload() => {
        'child_id': childId,
        'entry_date': formattedDate,
        'duration_minutes': durationMinutes,
        'category': category,
        'session_count': sessionCount,
        'device': device,
        'supervised': supervised,
        'behavior_tags': behaviorTags,
        'notes': notes,
      };

  Map<String, dynamic> toJson() => {
        'id': id,
        ...toApiPayload(),
        'is_pending_sync': isPendingSync,
      };

  factory ScreenTimeEntry.fromJson(Map<String, dynamic> json) {
    final d = DateTime.tryParse((json['entry_date'] ?? '').toString()) ??
        DateTime.now();
    return ScreenTimeEntry(
      id: (json['id'] ?? '').toString(),
      childId: (json['child_id'] ?? '').toString(),
      entryDate: DateTime(d.year, d.month, d.day),
      durationMinutes: (json['duration_minutes'] as num?)?.toInt() ?? 0,
      category: (json['category'] ?? 'educational').toString(),
      sessionCount: (json['session_count'] as num?)?.toInt() ?? 1,
      device: (json['device'] ?? 'tablet').toString(),
      supervised: json['supervised'] != false,
      behaviorTags: (json['behavior_tags'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      notes: (json['notes'] ?? '').toString(),
      isPendingSync: json['is_pending_sync'] == true,
    );
  }
}

class GuidedCameraActivity {
  const GuidedCameraActivity({
    required this.activityCode,
    required this.title,
    required this.domain,
    required this.recommendedDurationSeconds,
    required this.maxDurationSeconds,
    required this.minAgeMonths,
    required this.maxAgeMonths,
    required this.instructions,
  });

  final String activityCode;
  final String title;
  final String domain;
  final int recommendedDurationSeconds;
  final int maxDurationSeconds;
  final int minAgeMonths;
  final int maxAgeMonths;
  final List<String> instructions;

  factory GuidedCameraActivity.fromJson(Map<String, dynamic> json) {
    final range = (json['suitable_age_range_months'] as List?) ?? const [0, 60];
    return GuidedCameraActivity(
      activityCode: (json['activity_code'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      domain: (json['developmental_domain'] ?? json['domain'] ?? '').toString(),
      recommendedDurationSeconds:
          (json['recommended_duration_seconds'] as num?)?.toInt() ?? 60,
      maxDurationSeconds:
          (json['max_duration_seconds'] as num?)?.toInt() ?? 300,
      minAgeMonths: (range.first as num).toInt(),
      maxAgeMonths: (range.last as num).toInt(),
      instructions: (json['parent_instructions'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
    );
  }
}

class ObservationMetricItem {
  const ObservationMetricItem({
    required this.metricName,
    required this.metricValue,
    required this.unit,
    this.summaryNotes = '',
  });

  final String metricName;
  final double metricValue;
  final String unit;
  final String summaryNotes;

  Map<String, dynamic> toJson() => {
        'metric_name': metricName,
        'metric_value': metricValue,
        'unit': unit,
        'summary_notes': summaryNotes,
      };

  factory ObservationMetricItem.fromJson(Map<String, dynamic> json) {
    return ObservationMetricItem(
      metricName: (json['metric_name'] ?? '').toString(),
      metricValue: (json['metric_value'] as num?)?.toDouble() ?? 0.0,
      unit: (json['unit'] ?? '').toString(),
      summaryNotes: (json['summary_notes'] ?? '').toString(),
    );
  }
}

class ObservationSessionRecord {
  const ObservationSessionRecord({
    required this.id,
    required this.childId,
    required this.activityCode,
    required this.activityTitle,
    required this.durationSeconds,
    required this.framesProcessed,
    required this.faceDetectedFrames,
    required this.faceVisibilityRatio,
    required this.attentionProxyScore,
    required this.engagementLevel,
    required this.lightingStatus,
    required this.summaryText,
    required this.disclaimer,
    required this.recordedAt,
    required this.metrics,
    this.isPendingSync = false,
  });

  final String id;
  final String childId;
  final String activityCode;
  final String activityTitle;
  final int durationSeconds;
  final int framesProcessed;
  final int faceDetectedFrames;
  final double faceVisibilityRatio;
  final double attentionProxyScore;
  final String engagementLevel;
  final String lightingStatus;
  final String summaryText;
  final String disclaimer;
  final DateTime recordedAt;
  final List<ObservationMetricItem> metrics;
  final bool isPendingSync;

  Map<String, dynamic> toApiPayload() => {
        'child_id': childId,
        'activity_code': activityCode,
        'activity_title': activityTitle,
        'duration_seconds': durationSeconds.clamp(1, 300),
        'frames_processed': framesProcessed,
        'face_detected_frames': faceDetectedFrames,
        'face_visibility_ratio': faceVisibilityRatio,
        'attention_proxy_score': attentionProxyScore,
        'engagement_level': engagementLevel,
        'lighting_status': lightingStatus,
        'summary_text': summaryText,
        'recorded_at': recordedAt.toUtc().toIso8601String(),
        'metrics': metrics.map((m) => m.toJson()).toList(),
      };

  Map<String, dynamic> toJson() => {
        'id': id,
        ...toApiPayload(),
        'disclaimer': disclaimer,
        'is_pending_sync': isPendingSync,
      };

  factory ObservationSessionRecord.fromJson(Map<String, dynamic> json) {
    return ObservationSessionRecord(
      id: (json['id'] ?? '').toString(),
      childId: (json['child_id'] ?? '').toString(),
      activityCode: (json['activity_code'] ?? '').toString(),
      activityTitle: (json['activity_title'] ?? '').toString(),
      durationSeconds: (json['duration_seconds'] as num?)?.toInt() ?? 1,
      framesProcessed: (json['frames_processed'] as num?)?.toInt() ?? 0,
      faceDetectedFrames: (json['face_detected_frames'] as num?)?.toInt() ?? 0,
      faceVisibilityRatio:
          (json['face_visibility_ratio'] as num?)?.toDouble() ?? 0.0,
      attentionProxyScore:
          (json['attention_proxy_score'] as num?)?.toDouble() ?? 0.0,
      engagementLevel: (json['engagement_level'] ?? 'inconclusive').toString(),
      lightingStatus: (json['lighting_status'] ?? 'adequate').toString(),
      summaryText: (json['summary_text'] ?? '').toString(),
      disclaimer: (json['disclaimer'] ?? '').toString(),
      recordedAt:
          DateTime.tryParse((json['recorded_at'] ?? '').toString())?.toLocal() ??
              DateTime.now(),
      metrics: (json['metrics'] as List?)
              ?.whereType<Map>()
              .map(
                (m) => ObservationMetricItem.fromJson(
                  Map<String, dynamic>.from(m),
                ),
              )
              .toList() ??
          const [],
      isPendingSync: json['is_pending_sync'] == true,
    );
  }
}

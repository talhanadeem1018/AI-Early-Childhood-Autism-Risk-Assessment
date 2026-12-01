class DevelopmentalActivity {
  const DevelopmentalActivity({
    required this.activityId,
    required this.title,
    required this.description,
    required this.domain,
    required this.minAgeMonths,
    required this.maxAgeMonths,
    required this.objective,
    required this.requiredMaterials,
    required this.steps,
    required this.estimatedDurationMinutes,
    required this.safetyGuidance,
    required this.sourceReference,
    required this.datasetVersion,
    this.relevanceScore = 0,
    this.recommendationReason = '',
    this.progressStatus = 'pending',
    this.parentNotes = '',
    this.completedAt,
  });

  final String activityId;
  final String title;
  final String description;
  final String domain;
  final int minAgeMonths;
  final int maxAgeMonths;
  final String objective;
  final List<String> requiredMaterials;
  final List<String> steps;
  final int estimatedDurationMinutes;
  final String safetyGuidance;
  final String sourceReference;
  final String datasetVersion;
  final double relevanceScore;
  final String recommendationReason;
  final String progressStatus; // pending | in_progress | completed
  final String parentNotes;
  final DateTime? completedAt;

  DevelopmentalActivity copyWith({
    String? progressStatus,
    String? parentNotes,
    DateTime? completedAt,
    bool clearCompletedAt = false,
    double? relevanceScore,
    String? recommendationReason,
  }) {
    return DevelopmentalActivity(
      activityId: activityId,
      title: title,
      description: description,
      domain: domain,
      minAgeMonths: minAgeMonths,
      maxAgeMonths: maxAgeMonths,
      objective: objective,
      requiredMaterials: requiredMaterials,
      steps: steps,
      estimatedDurationMinutes: estimatedDurationMinutes,
      safetyGuidance: safetyGuidance,
      sourceReference: sourceReference,
      datasetVersion: datasetVersion,
      relevanceScore: relevanceScore ?? this.relevanceScore,
      recommendationReason: recommendationReason ?? this.recommendationReason,
      progressStatus: progressStatus ?? this.progressStatus,
      parentNotes: parentNotes ?? this.parentNotes,
      completedAt:
          clearCompletedAt ? null : (completedAt ?? this.completedAt),
    );
  }

  factory DevelopmentalActivity.fromJson(Map<String, dynamic> json) {
    final range = (json['suitable_age_range_months'] as List?) ?? const [0, 60];
    return DevelopmentalActivity(
      activityId: (json['activity_id'] ?? json['activity_code'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      domain: (json['developmental_domain'] ?? json['domain'] ?? '').toString(),
      minAgeMonths: (range.first as num).toInt(),
      maxAgeMonths: (range.last as num).toInt(),
      objective: (json['objective'] ?? '').toString(),
      requiredMaterials: (json['required_materials'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      steps: (json['step_by_step_instructions'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      estimatedDurationMinutes:
          (json['estimated_duration_minutes'] as num?)?.toInt() ?? 10,
      safetyGuidance: (json['safety_guidance'] ?? '').toString(),
      sourceReference: (json['source_reference'] ?? '').toString(),
      datasetVersion: (json['dataset_version'] ?? '1.0.0').toString(),
      relevanceScore: (json['relevance_score'] as num?)?.toDouble() ?? 0.0,
      recommendationReason: (json['recommendation_reason'] ?? '').toString(),
      progressStatus: (json['progress_status'] ?? 'pending').toString(),
      parentNotes: (json['parent_notes'] ?? '').toString(),
      completedAt: json['completed_at'] != null
          ? DateTime.tryParse(json['completed_at'].toString())
          : null,
    );
  }
}

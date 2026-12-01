class AssessmentQuestion {
  const AssessmentQuestion({
    required this.id,
    required this.text,
    required this.domain,
    required this.polarity,
    required this.isRedFlag,
    required this.clarificationTip,
    required this.sourceReference,
    this.maxScore = 2,
    this.ageGroup,
    this.sortOrder = 0,
  });

  final String id;
  final String text;
  final String domain;
  final String polarity;
  final bool isRedFlag;
  final String clarificationTip;
  final String sourceReference;
  final int maxScore;
  final String? ageGroup;
  final int sortOrder;

  factory AssessmentQuestion.fromJson(Map<String, dynamic> json) {
    return AssessmentQuestion(
      id: (json['id'] ?? '').toString(),
      text: (json['question_text'] ?? json['text'] ?? '').toString(),
      domain: (json['domain'] ?? '').toString(),
      polarity: (json['polarity'] ?? 'skill').toString(),
      isRedFlag: json['is_red_flag'] == true,
      clarificationTip: (json['clarification_tip'] ?? '').toString(),
      sourceReference: (json['source_reference'] ?? '').toString(),
      maxScore: (json['max_score'] as num?)?.toInt() ?? 2,
      ageGroup: json['age_group']?.toString(),
      sortOrder: (json['sort_order'] as num?)?.toInt() ?? 0,
    );
  }
}

class AssessmentOption {
  const AssessmentOption({
    required this.value,
    required this.label,
    required this.sortOrder,
  });

  final String value;
  final String label;
  final int sortOrder;

  factory AssessmentOption.fromJson(Map<String, dynamic> json) {
    return AssessmentOption(
      value: (json['option_value'] ?? json['value'] ?? '').toString(),
      label: (json['option_label'] ?? json['label'] ?? '').toString(),
      sortOrder: (json['sort_order'] as num?)?.toInt() ?? 1,
    );
  }
}

class AssessmentQuestionnaireResponse {
  const AssessmentQuestionnaireResponse({
    required this.childId,
    required this.age,
    required this.questions,
    required this.answerOptions,
    required this.assessmentAvailable,
    this.assessmentUnavailableReason,
    this.guidance,
    this.warnings = const [],
  });

  final String childId;
  final Map<String, dynamic> age;
  final List<AssessmentQuestion> questions;
  final List<AssessmentOption> answerOptions;
  final bool assessmentAvailable;
  final String? assessmentUnavailableReason;
  final Map<String, dynamic>? guidance;
  final List<String> warnings;

  int get totalMonths => (age['total_months'] as num?)?.toInt() ?? 0;
  String get ageGroup => (age['age_group'] ?? '').toString();
  String get ageGroupLabel =>
      (age['age_group_label'] ?? age['age_group'] ?? '').toString();

  factory AssessmentQuestionnaireResponse.fromJson(Map<String, dynamic> json) {
    final questions = ((json['questions'] as List?) ?? const [])
        .whereType<Map>()
        .map((q) => AssessmentQuestion.fromJson(Map<String, dynamic>.from(q)))
        .toList();

    final options = ((json['answer_options'] as List?) ?? const [])
        .whereType<Map>()
        .map((o) => AssessmentOption.fromJson(Map<String, dynamic>.from(o)))
        .toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    return AssessmentQuestionnaireResponse(
      childId: (json['child_id'] ?? '').toString(),
      age: json['age'] is Map
          ? Map<String, dynamic>.from(json['age'] as Map)
          : const {},
      questions: questions,
      answerOptions: options,
      assessmentAvailable: json['assessment_available'] != false,
      assessmentUnavailableReason:
          json['assessment_unavailable_reason']?.toString(),
      guidance: json['guidance'] is Map
          ? Map<String, dynamic>.from(json['guidance'] as Map)
          : null,
      warnings: ((json['warnings'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList(),
    );
  }
}

class FollowUpQuestionItem {
  const FollowUpQuestionItem({
    required this.followUpId,
    required this.questionId,
    required this.prompt,
    required this.responseOptions,
    this.questionText,
    this.domain,
    this.allowsSkip = true,
    this.requiresExplicitFinalAnswer = false,
    this.priority = 1,
  });

  final String followUpId;
  final String questionId;
  final String prompt;
  final List<Map<String, dynamic>> responseOptions;
  final String? questionText;
  final String? domain;
  final bool allowsSkip;
  final bool requiresExplicitFinalAnswer;
  final int priority;

  factory FollowUpQuestionItem.fromJson(Map<String, dynamic> json) {
    return FollowUpQuestionItem(
      followUpId: (json['follow_up_id'] ?? '').toString(),
      questionId: (json['question_id'] ?? '').toString(),
      prompt: (json['prompt'] ?? '').toString(),
      responseOptions: ((json['response_options'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(),
      questionText: json['question_text']?.toString(),
      domain: json['domain']?.toString(),
      allowsSkip: json['allows_skip'] != false,
      requiresExplicitFinalAnswer:
          json['requires_explicit_final_answer'] == true,
      priority: (json['priority'] as num?)?.toInt() ?? 1,
    );
  }
}

class FollowUpReviewResponse {
  const FollowUpReviewResponse({
    required this.childId,
    required this.assessmentAvailable,
    this.assessmentUnavailableReason,
    this.countedAnswers = 0,
    this.eligibleDevelopmentalQuestions = 0,
    this.responseCoveragePercentage = 0.0,
    this.informationStatus = 'sufficient',
    this.requiresMoreInformation = false,
    this.unresolvedQuestionIds = const [],
    this.followUps = const [],
    this.proactiveClarifications = const [],
    this.warnings = const [],
  });

  final String childId;
  final bool assessmentAvailable;
  final String? assessmentUnavailableReason;
  final int countedAnswers;
  final int eligibleDevelopmentalQuestions;
  final double responseCoveragePercentage;
  final String informationStatus;
  final bool requiresMoreInformation;
  final List<String> unresolvedQuestionIds;
  final List<FollowUpQuestionItem> followUps;
  final List<Map<String, dynamic>> proactiveClarifications;
  final List<String> warnings;

  factory FollowUpReviewResponse.fromJson(Map<String, dynamic> json) {
    return FollowUpReviewResponse(
      childId: (json['child_id'] ?? '').toString(),
      assessmentAvailable: json['assessment_available'] != false,
      assessmentUnavailableReason:
          json['assessment_unavailable_reason']?.toString(),
      countedAnswers: (json['counted_answers'] as num?)?.toInt() ?? 0,
      eligibleDevelopmentalQuestions:
          (json['eligible_developmental_questions'] as num?)?.toInt() ?? 0,
      responseCoveragePercentage:
          (json['response_coverage_percentage'] as num?)?.toDouble() ?? 0.0,
      informationStatus:
          (json['information_status'] ?? 'sufficient').toString(),
      requiresMoreInformation: json['requires_more_information'] == true,
      unresolvedQuestionIds:
          ((json['unresolved_question_ids'] as List?) ?? const [])
              .map((e) => e.toString())
              .toList(),
      followUps: ((json['follow_ups'] as List?) ?? const [])
          .whereType<Map>()
          .map(
            (e) => FollowUpQuestionItem.fromJson(Map<String, dynamic>.from(e)),
          )
          .toList(),
      proactiveClarifications:
          ((json['proactive_clarifications'] as List?) ?? const [])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList(),
      warnings: ((json['warnings'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList(),
    );
  }
}

class AssessmentDraftModel {
  const AssessmentDraftModel({
    required this.id,
    required this.childId,
    required this.status,
    required this.originalAnswers,
    required this.confirmedAnswers,
    required this.followUpResponses,
    this.currentQuestionId,
    this.progress = const {},
    this.ageGroup = '',
    this.totalMonths,
    this.updatedAt,
  });

  final String id;
  final String childId;
  final String status;
  final Map<String, String> originalAnswers;
  final Map<String, String> confirmedAnswers;
  final List<Map<String, dynamic>> followUpResponses;
  final String? currentQuestionId;
  final Map<String, dynamic> progress;
  final String ageGroup;
  final int? totalMonths;
  final String? updatedAt;

  factory AssessmentDraftModel.fromJson(Map<String, dynamic> json) {
    final orig = json['original_answers'] is Map
        ? (json['original_answers'] as Map).map(
            (k, v) => MapEntry(k.toString(), v.toString()),
          )
        : <String, String>{};
    final conf = json['confirmed_answers'] is Map
        ? (json['confirmed_answers'] as Map).map(
            (k, v) => MapEntry(k.toString(), v.toString()),
          )
        : <String, String>{};
    return AssessmentDraftModel(
      id: (json['id'] ?? '').toString(),
      childId: (json['child_id'] ?? '').toString(),
      status: (json['status'] ?? 'active').toString(),
      originalAnswers: orig,
      confirmedAnswers: conf,
      followUpResponses: ((json['follow_up_responses'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(),
      currentQuestionId: json['current_question_id']?.toString(),
      progress: json['progress'] is Map
          ? Map<String, dynamic>.from(json['progress'] as Map)
          : const {},
      ageGroup: (json['age_group'] ?? '').toString(),
      totalMonths: (json['total_months'] as num?)?.toInt(),
      updatedAt: json['updated_at']?.toString(),
    );
  }
}

class DraftResumeResponse {
  const DraftResumeResponse({
    required this.draft,
    required this.resumeStatus,
    this.age = const {},
    this.ineligibleAnswers = const {},
    this.message,
    this.warnings = const [],
  });

  final AssessmentDraftModel draft;
  final String resumeStatus; // current, needs_review, restart_required
  final Map<String, dynamic> age;
  final Map<String, dynamic> ineligibleAnswers;
  final String? message;
  final List<String> warnings;

  bool get needsReview => resumeStatus == 'needs_review';
  bool get restartRequired => resumeStatus == 'restart_required';

  factory DraftResumeResponse.fromJson(Map<String, dynamic> json) {
    final draftMap = json['draft'] is Map
        ? Map<String, dynamic>.from(json['draft'] as Map)
        : json;
    final resumeMap = json['resume'] is Map
        ? Map<String, dynamic>.from(json['resume'] as Map)
        : json;
    return DraftResumeResponse(
      draft: AssessmentDraftModel.fromJson(draftMap),
      resumeStatus: (resumeMap['resume_status'] ?? 'current').toString(),
      age: json['age'] is Map
          ? Map<String, dynamic>.from(json['age'] as Map)
          : const {},
      ineligibleAnswers: resumeMap['ineligible_answers'] is Map
          ? Map<String, dynamic>.from(resumeMap['ineligible_answers'] as Map)
          : const {},
      message: resumeMap['message']?.toString() ?? json['message']?.toString(),
      warnings: ((resumeMap['warnings'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList(),
    );
  }
}

class AssessmentDomainScore {
  const AssessmentDomainScore({
    required this.domain,
    required this.concernPercentage,
    required this.countedQuestions,
    this.label,
    this.isFlagged = false,
    this.score,
    this.maxScore,
    this.status,
  });

  final String domain;
  final double? concernPercentage;
  final int countedQuestions;
  final String? label;
  final bool isFlagged;
  final double? score;
  final double? maxScore;
  final String? status;
}

class AssessmentRecord {
  const AssessmentRecord({
    required this.id,
    required this.childId,
    required this.ageGroup,
    required this.totalMonths,
    required this.status,
    required this.concernLevel,
    required this.concernPercentage,
    required this.totalScore,
    required this.maximumScore,
    required this.countedAnswers,
    required this.notSureAnswers,
    required this.domains,
    required this.flaggedDomains,
    required this.escalationReasons,
    required this.summaryMessage,
    required this.disclaimer,
    required this.createdAt,
    this.mainDomains = const [],
    this.eligibleDevelopmentalQuestions = 0,
    this.responseCoveragePercentage,
    this.informationStatus,
    this.warnings = const [],
    this.parentConcerns = const [],
    this.guidance,
    this.ageBasedActivities,
    this.originalAnswers,
    this.confirmedAnswers,
    this.notSureFollowups = const [],
    this.metadataAvailable = true,
    this.isPendingSync = false,
  });

  final String id;
  final String childId;
  final String ageGroup;
  final int totalMonths;
  final String status;
  final String concernLevel;
  final double? concernPercentage;
  final double totalScore;
  final double maximumScore;
  final int countedAnswers;
  final int notSureAnswers;
  final List<AssessmentDomainScore> domains;
  final List<AssessmentDomainScore> mainDomains;
  final int eligibleDevelopmentalQuestions;
  final double? responseCoveragePercentage;
  final String? informationStatus;
  final List<String> flaggedDomains;
  final List<String> escalationReasons;
  final List<String> warnings;
  final List<Map<String, dynamic>> parentConcerns;
  final Map<String, dynamic>? guidance;
  final Map<String, dynamic>? ageBasedActivities;
  final Map<String, String>? originalAnswers;
  final Map<String, String>? confirmedAnswers;
  final String summaryMessage;
  final String disclaimer;
  final DateTime createdAt;
  final List<Map<String, dynamic>> notSureFollowups;
  final bool metadataAvailable;
  final bool isPendingSync;

  Map<String, dynamic> toJson() => {
        'id': id,
        'child_id': childId,
        'age_group': ageGroup,
        'total_months': totalMonths,
        'status': status,
        'concern_level': concernLevel,
        'concern_percentage': concernPercentage,
        'total_score': totalScore,
        'maximum_score': maximumScore,
        'eligible_developmental_questions': eligibleDevelopmentalQuestions,
        'counted_answers': countedAnswers,
        'not_sure_answers': notSureAnswers,
        'response_coverage_percentage': responseCoveragePercentage,
        'information_status': informationStatus,
        'domains': {
          for (final d in domains)
            d.domain: {
              'concern_percentage': d.concernPercentage,
              'counted_questions': d.countedQuestions,
              'is_flagged': d.isFlagged,
              'label': d.label,
              'status': d.status,
            },
        },
        'main_domains': {
          for (final d in mainDomains)
            d.domain: {
              'concern_percentage': d.concernPercentage,
              'counted_questions': d.countedQuestions,
              'is_flagged': d.isFlagged,
              'label': d.label,
              'status': d.status,
            },
        },
        'flagged_domains': flaggedDomains,
        'escalation_reasons': escalationReasons,
        'warnings': warnings,
        'parent_concerns': parentConcerns,
        'guidance': guidance,
        'age_based_activities': ageBasedActivities,
        'summary_message': summaryMessage,
        'disclaimer': disclaimer,
        'created_at': createdAt.toIso8601String(),
        'clarifications': notSureFollowups,
        'metadata_available': metadataAvailable,
        'is_pending_sync': isPendingSync,
      };

  /// Fills fields that a leaner response (such as ``/details/{id}``) omits with
  /// the matching values from a richer cached row, without overwriting data the
  /// server did return.
  AssessmentRecord mergeFallback(AssessmentRecord fallback) {
    return AssessmentRecord(
      id: id.isEmpty ? fallback.id : id,
      childId: childId.isEmpty ? fallback.childId : childId,
      ageGroup: ageGroup.isEmpty ? fallback.ageGroup : ageGroup,
      totalMonths: totalMonths == 0 ? fallback.totalMonths : totalMonths,
      status: status,
      concernLevel: concernLevel,
      concernPercentage: concernPercentage ?? fallback.concernPercentage,
      totalScore: totalScore == 0 ? fallback.totalScore : totalScore,
      maximumScore: maximumScore == 0 ? fallback.maximumScore : maximumScore,
      eligibleDevelopmentalQuestions: eligibleDevelopmentalQuestions == 0
          ? fallback.eligibleDevelopmentalQuestions
          : eligibleDevelopmentalQuestions,
      countedAnswers:
          countedAnswers == 0 ? fallback.countedAnswers : countedAnswers,
      notSureAnswers:
          notSureAnswers == 0 ? fallback.notSureAnswers : notSureAnswers,
      responseCoveragePercentage: responseCoveragePercentage ??
          fallback.responseCoveragePercentage,
      informationStatus: informationStatus ?? fallback.informationStatus,
      domains: domains.isEmpty ? fallback.domains : domains,
      mainDomains: mainDomains.isEmpty ? fallback.mainDomains : mainDomains,
      flaggedDomains:
          flaggedDomains.isEmpty ? fallback.flaggedDomains : flaggedDomains,
      escalationReasons: escalationReasons.isEmpty
          ? fallback.escalationReasons
          : escalationReasons,
      warnings: warnings.isEmpty ? fallback.warnings : warnings,
      parentConcerns:
          parentConcerns.isEmpty ? fallback.parentConcerns : parentConcerns,
      guidance: guidance ?? fallback.guidance,
      ageBasedActivities: ageBasedActivities ?? fallback.ageBasedActivities,
      originalAnswers: originalAnswers ?? fallback.originalAnswers,
      confirmedAnswers: confirmedAnswers ?? fallback.confirmedAnswers,
      summaryMessage:
          summaryMessage.isEmpty ? fallback.summaryMessage : summaryMessage,
      disclaimer: disclaimer.isEmpty ? fallback.disclaimer : disclaimer,
      createdAt: createdAt,
      notSureFollowups: notSureFollowups.isEmpty
          ? fallback.notSureFollowups
          : notSureFollowups,
      metadataAvailable: metadataAvailable || fallback.metadataAvailable,
      isPendingSync: isPendingSync,
    );
  }

  static List<AssessmentDomainScore> _parseDomains(dynamic rawMap) {
    if (rawMap is! Map) return const [];
    return rawMap.entries.map((entry) {
      final v = entry.value is Map
          ? Map<String, dynamic>.from(entry.value as Map)
          : <String, dynamic>{};
      return AssessmentDomainScore(
        domain: entry.key.toString(),
        label: (v['label'] ?? v['domain_label'])?.toString(),
        concernPercentage: (v['concern_percentage'] as num?)?.toDouble(),
        countedQuestions:
            (v['counted_questions'] ?? v['answered_questions'] as num?)
                    ?.toInt() ??
                0,
        isFlagged: v['is_flagged'] == true || v['flagged'] == true,
        score: (v['score'] as num?)?.toDouble(),
        maxScore: (v['max_score'] as num?)?.toDouble(),
        status: v['status']?.toString(),
      );
    }).toList();
  }

  factory AssessmentRecord.fromJson(Map<String, dynamic> json) {
    // Handle both /submit, /history/{child_id}, and /details/{assessment_id}
    final concernMap = json['concern'] is Map
        ? Map<String, dynamic>.from(json['concern'] as Map)
        : const <String, dynamic>{};

    final ageMap = json['age'] is Map
        ? Map<String, dynamic>.from(json['age'] as Map)
        : (json['age_at_assessment'] is Map
            ? Map<String, dynamic>.from(json['age_at_assessment'] as Map)
            : const <String, dynamic>{});

    final metaMap = json['assessment_metadata'] is Map
        ? Map<String, dynamic>.from(json['assessment_metadata'] as Map)
        : const <String, dynamic>{};

    final domainResults = json['domain_results'] is Map
        ? Map<String, dynamic>.from(json['domain_results'] as Map)
        : const <String, dynamic>{};

    final rawDomains = json['domains'] ?? domainResults['domains'];
    var rawMainDomains = json['main_domains'] ?? domainResults['main_domains'];
    // ``/details/{id}`` returns the five main domain scores directly under
    // ``domain_results`` instead of a nested key.
    if (rawMainDomains == null &&
        domainResults.isNotEmpty &&
        !domainResults.containsKey('main_domains') &&
        !domainResults.containsKey('domains')) {
      rawMainDomains = domainResults;
    }

    final domainsList = _parseDomains(rawDomains);
    final mainDomainsList = _parseDomains(rawMainDomains);

    final concernLevel = (json['concern_level'] ??
            concernMap['concern_level'] ??
            concernMap['level'] ??
            'insufficient_information')
        .toString();

    final rawConcernPct = json['concern_percentage'] ??
        concernMap['concern_percentage'] ??
        concernMap['percentage'];
    final concernPct = rawConcernPct is num ? rawConcernPct.toDouble() : null;

    final coverage = (json['response_coverage_percentage'] ??
            metaMap['response_coverage_percentage'] as num?)
        ?.toDouble();

    final infoStatus = (json['information_status'] ??
            metaMap['information_status'])
        ?.toString();

    final rawWarnings = json['warnings'] ?? metaMap['warnings'];
    final warningsList = rawWarnings is List
        ? rawWarnings.map((e) => e.toString()).toList()
        : const <String>[];

    final rawClarifications = json['clarifications'] ??
        json['follow_up_responses'] ??
        json['not_sure_followups'] ??
        metaMap['clarifications'];
    final clarificationsList = rawClarifications is List
        ? rawClarifications
            .whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .toList()
        : const <Map<String, dynamic>>[];

    final origAnswersRaw = json['original_answers'] ?? metaMap['original_answers'];
    final confAnswersRaw = json['confirmed_answers'] ?? metaMap['confirmed_answers'];

    final createdStr = (json['created_at'] ??
            json['assessment_date'] ??
            '')
        .toString();

    return AssessmentRecord(
      id: (json['assessment_id'] ?? json['id'] ?? '').toString(),
      childId: (json['child_id'] ?? '').toString(),
      ageGroup: (json['age_group'] ?? ageMap['age_group'] ?? '').toString(),
      totalMonths:
          (json['total_months'] ?? ageMap['total_months'] as num?)?.toInt() ??
              0,
      status: (json['status'] ??
              concernMap['status'] ??
              (concernLevel == 'insufficient_information'
                  ? 'insufficient_information'
                  : 'complete'))
          .toString(),
      concernLevel: concernLevel,
      concernPercentage: concernPct,
      totalScore:
          (json['total_score'] ?? concernMap['total_score'] as num?)
                  ?.toDouble() ??
              0.0,
      maximumScore:
          (json['maximum_score'] ?? concernMap['maximum_score'] as num?)
                  ?.toDouble() ??
              0.0,
      eligibleDevelopmentalQuestions:
          (json['eligible_developmental_questions'] ??
                      metaMap['eligible_developmental_questions'] as num?)
                  ?.toInt() ??
              0,
      countedAnswers:
          (json['counted_answers'] ?? concernMap['counted_answers'] as num?)
                  ?.toInt() ??
              0,
      notSureAnswers:
          (json['not_sure_answers'] ?? concernMap['not_sure_answers'] as num?)
                  ?.toInt() ??
              0,
      responseCoveragePercentage: coverage,
      informationStatus: infoStatus,
      domains: domainsList,
      mainDomains: mainDomainsList,
      flaggedDomains: ((json['flagged_domains'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList(),
      escalationReasons: ((json['escalation_reasons'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList(),
      warnings: warningsList,
      parentConcerns: ((json['parent_concerns'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(),
      guidance: json['guidance'] is Map
          ? Map<String, dynamic>.from(json['guidance'] as Map)
          : null,
      ageBasedActivities: json['age_based_activities'] is Map
          ? Map<String, dynamic>.from(json['age_based_activities'] as Map)
          : null,
      originalAnswers: origAnswersRaw is Map
          ? origAnswersRaw.map((k, v) => MapEntry(k.toString(), v.toString()))
          : null,
      confirmedAnswers: confAnswersRaw is Map
          ? confAnswersRaw.map((k, v) => MapEntry(k.toString(), v.toString()))
          : null,
      summaryMessage:
          (json['summary_message'] ?? concernMap['summary_message'] ?? '')
              .toString(),
      disclaimer:
          (json['disclaimer'] ?? json['medical_disclaimer'] ?? '').toString(),
      createdAt: DateTime.tryParse(createdStr) ?? DateTime.now(),
      notSureFollowups: clarificationsList,
      metadataAvailable: json['metadata_available'] != false,
      isPendingSync: json['is_pending_sync'] == true,
    );
  }
}

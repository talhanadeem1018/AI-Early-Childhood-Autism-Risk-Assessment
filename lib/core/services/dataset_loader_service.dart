import 'dart:convert';
import 'package:flutter/services.dart';
import '../../models/activity_model.dart';
import '../../models/assessment_model.dart';
import '../../models/observation_model.dart';

/// Loads bundled modular datasets from `assets/datasets/` safely.
/// Supports offline use and graceful handling if any optional file is absent.
class DatasetLoaderService {
  DatasetLoaderService._();
  static final DatasetLoaderService instance = DatasetLoaderService._();

  Future<Map<String, dynamic>?> _loadJsonAsset(String path) async {
    try {
      final raw = await rootBundle.loadString(path);
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  Future<List<Map<String, dynamic>>> loadMilestones() async {
    final data = await _loadJsonAsset(
      'assets/datasets/developmental_milestones/cdc/milestones_0_5.json',
    );
    final list = data?['checklists'] as List?;
    return list?.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() ??
        [];
  }

  Future<Map<String, dynamic>> loadScreenTimeGuidelines() async {
    final data = await _loadJsonAsset(
      'assets/datasets/screen_time/who/under_5_guidelines.json',
    );
    return data ??
        {
          'age_guidelines': <dynamic>[],
          'behavior_tags': <String>[],
          'non_diagnostic_notice':
              'Screen exposure is not a diagnosis and does not cause autism.',
        };
  }

  Future<List<DevelopmentalActivity>> loadHomeActivities() async {
    const files = [
      'assets/datasets/home_activities/communication.json',
      'assets/datasets/home_activities/social_interaction.json',
      'assets/datasets/home_activities/attention.json',
      'assets/datasets/home_activities/motor_development.json',
      'assets/datasets/home_activities/general_development.json',
    ];
    final items = <DevelopmentalActivity>[];
    for (final path in files) {
      final data = await _loadJsonAsset(path);
      final rawList = data?['activities'] as List?;
      if (rawList != null) {
        for (final row in rawList.whereType<Map>()) {
          items.add(
            DevelopmentalActivity.fromJson(Map<String, dynamic>.from(row)),
          );
        }
      }
    }
    return items;
  }

  Future<List<GuidedCameraActivity>> loadGuidedCameraActivities() async {
    final data = await _loadJsonAsset(
      'assets/datasets/observation/feature_definitions.json',
    );
    final raw = data?['guided_activities'] as List?;
    return raw
            ?.whereType<Map>()
            .map(
              (m) => GuidedCameraActivity.fromJson(Map<String, dynamic>.from(m)),
            )
            .toList() ??
        [];
  }

  Future<Map<String, dynamic>?> loadApprovedQuestionnaires() =>
      _loadJsonAsset('assets/datasets/questionnaires/approved_questionnaires.json');

  Future<List<AssessmentQuestion>> loadOfflineQuestionsForAge(
    int ageMonths,
  ) async {
    final data = await loadApprovedQuestionnaires();
    if (data == null) return [];
    final bands = (data['age_bands'] as List?) ?? const [];
    for (final rawBand in bands.whereType<Map>()) {
      final minM = (rawBand['min_age_months'] as num).toInt();
      final maxM = (rawBand['max_age_months'] as num).toInt();
      if (ageMonths >= minM && ageMonths <= maxM) {
        final qs = (rawBand['questions'] as List?) ?? const [];
        return qs
            .whereType<Map>()
            .map(
              (q) => AssessmentQuestion.fromJson(Map<String, dynamic>.from(q)),
            )
            .toList();
      }
    }
    return [];
  }
}

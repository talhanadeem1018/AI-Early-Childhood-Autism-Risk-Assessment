import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_shell.dart';
import '../../models/assessment_model.dart';
import '../../models/child_profile.dart';
import '../../providers/app_state_provider.dart';
import '../chatbot/chatbot_screen.dart';
import '../home_guidance/personalized_activities_screen.dart';
import '../reports/pdf_reports_screen.dart';

class AssessmentResultScreen extends StatelessWidget {
  const AssessmentResultScreen({
    super.key,
    required this.child,
    required this.result,
    this.state,
  });

  final ChildProfile child;
  final AssessmentRecord result;
  final AppStateProvider? state;

  String _domainLabel(String domain, String? label) {
    switch (domain.toLowerCase()) {
      case 'communication':
        return NurtureLanguage.t('COMMUNICATION', 'ابلاغ');
      case 'social':
        return NurtureLanguage.t('SOCIAL', 'سماجی میل جول');
      case 'cognitive':
        return NurtureLanguage.t('COGNITIVE', 'ذہنی نشوونما');
      case 'motor':
        return NurtureLanguage.t('MOTOR', 'جسمانی حرکات');
      case 'behavioral':
        return NurtureLanguage.t('BEHAVIORAL', 'رویے');
      default:
        return (label ?? domain.replaceAll('_', ' ')).toUpperCase();
    }
  }

  Color _levelColor(String level) {
    switch (level.toLowerCase()) {
      case 'low':
        return AppTheme.lowColor;
      case 'moderate':
        return AppTheme.moderateColor;
      case 'high':
        return AppTheme.highColor;
      default:
        return AppTheme.softBlue;
    }
  }

  String _levelLabel(String level) {
    switch (level.toLowerCase()) {
      case 'low':
        return NurtureLanguage.t('Low Concern', 'کم تشویش');
      case 'moderate':
        return NurtureLanguage.t('Moderate Concern', 'معتدل تشویش');
      case 'high':
        return NurtureLanguage.t('High Concern', 'زیادہ تشویش');
      case 'insufficient_information':
      case 'insufficient_data':
        return NurtureLanguage.t('Insufficient Information', 'ناکافی معلومات');
      default:
        return level;
    }
  }

  List<String> _extractStringList(dynamic value) {
    if (value is! List) return const [];
    return value
        .map(
          (e) => e is Map
              ? (e['title'] ?? e['text'] ?? e['description'] ?? e.toString())
              : e.toString(),
        )
        .map((e) => e.toString())
        .where((e) => e.trim().isNotEmpty)
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    Directionality.of(context);
    final color = _levelColor(result.concernLevel);
    final provider = state ?? AppStateProvider.instance;
    final domainList = result.mainDomains.isNotEmpty
        ? result.mainDomains
        : result.domains;
    final guidance = result.guidance ?? const <String, dynamic>{};
    final activities = result.ageBasedActivities ?? const <String, dynamic>{};
    final disclaimerText = result.disclaimer.isNotEmpty
        ? result.disclaimer
        : NurtureLanguage.disclaimer;

    return AppShellScaffold(
      title: NurtureLanguage.t('Assessment Result', 'اسیسمنٹ کا نتیجہ'),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Overall Concern Card
              Card(
                color: color.withValues(alpha: 0.08),
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              child.childName,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 16,
                              ),
                            ),
                          ),
                          Chip(
                            backgroundColor: color,
                            label: Text(
                              _levelLabel(result.concernLevel),
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (result.concernPercentage != null)
                        Text(
                          NurtureLanguage.t(
                            'Overall Concern Index: ${result.concernPercentage!.toStringAsFixed(1)}%',
                            'مجموعی تشویش کا تناسب: ${result.concernPercentage!.toStringAsFixed(1)}%',
                          ),
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        )
                      else
                        Text(
                          NurtureLanguage.t(
                            'Overall Concern Index: Not calculated (insufficient information)',
                            'مجموعی تناسب: ناکافی معلومات کی وجہ سے حساب نہیں لگایا گیا',
                          ),
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                      const SizedBox(height: 4),
                      Text(
                        NurtureLanguage.t(
                          'Scored answers: ${result.countedAnswers} • Not Sure excluded: ${result.notSureAnswers}'
                              '${result.responseCoveragePercentage != null ? ' • Coverage: ${result.responseCoveragePercentage!.toStringAsFixed(0)}%' : ''}',
                          'اسکور کیے گئے جوابات: ${result.countedAnswers} • غیر یقینی: ${result.notSureAnswers}'
                              '${result.responseCoveragePercentage != null ? ' • کوریج: ${result.responseCoveragePercentage!.toStringAsFixed(0)}%' : ''}',
                        ),
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppTheme.textMuted,
                        ),
                      ),
                      if (result.summaryMessage.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(result.summaryMessage),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Warnings
              if (result.warnings.isNotEmpty) ...[
                Card(
                  color: AppTheme.moderateColor.withValues(alpha: 0.08),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          NurtureLanguage.t(
                            'Important Notices',
                            'اہم انتباہات',
                          ),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        for (final w in result.warnings)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(
                                  Icons.warning_amber_rounded,
                                  size: 16,
                                  color: AppTheme.moderateColor,
                                ),
                                const SizedBox(width: 6),
                                Expanded(child: Text(w)),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
              ],

              // Escalation reasons
              if (result.escalationReasons.isNotEmpty) ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          NurtureLanguage.t(
                            'Highlighted Observations',
                            'نمایاں مشاہدات',
                          ),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        for (final reason in result.escalationReasons)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(
                                  Icons.priority_high_rounded,
                                  size: 16,
                                  color: AppTheme.moderateColor,
                                ),
                                const SizedBox(width: 6),
                                Expanded(child: Text(reason)),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
              ],

              // Domain-wise Breakdown
              if (domainList.isNotEmpty) ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          NurtureLanguage.t(
                            'Developmental Domain Breakdown',
                            'نشوونما کے شعبوں کی تفصیل',
                          ),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 12),
                        for (final dom in domainList) ...[
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  _domainLabel(dom.domain, dom.label),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                              Text(
                                dom.concernPercentage != null
                                    ? '${dom.concernPercentage!.toStringAsFixed(0)}%'
                                          '${dom.isFlagged ? ' • ${NurtureLanguage.t('Focus Area', 'توجہ کا شعبہ')}' : ''}'
                                    : NurtureLanguage.t(
                                        'Insufficient data',
                                        'ناکافی ڈیٹا',
                                      ),
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12.5,
                                  color: dom.isFlagged
                                      ? AppTheme.moderateColor
                                      : AppTheme.primaryTeal,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: LinearProgressIndicator(
                              value: dom.concernPercentage != null
                                  ? (dom.concernPercentage! / 100).clamp(
                                      0.0,
                                      1.0,
                                    )
                                  : 0.0,
                              minHeight: 8,
                              color: dom.isFlagged
                                  ? AppTheme.moderateColor
                                  : AppTheme.primaryTeal,
                              backgroundColor: AppTheme.mintSurface,
                            ),
                          ),
                          const SizedBox(height: 10),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
              ],

              // Backend Personalized Guidance
              if (guidance.isNotEmpty || activities.isNotEmpty) ...[
                _GuidanceSection(
                  guidance: guidance,
                  activities: activities,
                  extractList: _extractStringList,
                ),
                const SizedBox(height: 14),
              ],

              // Clarifications / Not Sure Follow-ups
              if (result.notSureFollowups.isNotEmpty) ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          NurtureLanguage.t(
                            'Follow-Up Clarifications (${result.notSureFollowups.length})',
                            'مزید وضاحتی جوابات (${result.notSureFollowups.length})',
                          ),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        for (final tip in result.notSureFollowups)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  (tip['question_text'] ??
                                          tip['question_id'] ??
                                          '')
                                      .toString(),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  (tip['clarification_tip'] ??
                                          tip['response'] ??
                                          (tip['skipped'] == true
                                              ? NurtureLanguage.t(
                                                  'Skipped',
                                                  'چھوڑ دیا گیا',
                                                )
                                              : ''))
                                      .toString(),
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
              ],

              DisclaimerBanner(text: disclaimerText, isWarning: true),
              const SizedBox(height: 16),

              if (result.id.isNotEmpty) ...[
                FilledButton.icon(
                  key: const Key('result-pdf-report-btn'),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => PdfReportsScreen(
                        child: child,
                        state: provider,
                        initialAssessmentId: result.id,
                      ),
                    ),
                  ),
                  icon: const Icon(Icons.picture_as_pdf_rounded),
                  label: Text(
                    NurtureLanguage.t(
                      'Official PDF Report (English)',
                      'باضابطہ پی ڈی ایف رپورٹ (انگریزی)',
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],

              OutlinedButton.icon(
                onPressed: () => Navigator.pushReplacement(
                  context,
                  MaterialPageRoute(
                    builder: (_) => PersonalizedActivitiesScreen(
                      child: child,
                      state: provider,
                    ),
                  ),
                ),
                icon: const Icon(Icons.extension_rounded),
                label: Text(
                  NurtureLanguage.t(
                    'View Home Activities',
                    'گھریلو سرگرمیاں دیکھیں',
                  ),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                key: const Key('result-chatbot-btn'),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) =>
                        ChatbotScreen(child: child, state: provider),
                  ),
                ),
                icon: const Icon(Icons.smart_toy_outlined),
                label: Text(
                  NurtureLanguage.t(
                    'Ask the AI Assistant about this result',
                    'اس نتیجے کے بارے میں اے آئی اسسٹنٹ سے پوچھیں',
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(NurtureLanguage.back),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GuidanceSection extends StatelessWidget {
  const _GuidanceSection({
    required this.guidance,
    required this.activities,
    required this.extractList,
  });

  final Map<String, dynamic> guidance;
  final Map<String, dynamic> activities;
  final List<String> Function(dynamic) extractList;

  @override
  Widget build(BuildContext context) {
    Directionality.of(context);
    final summary = (guidance['summary'] ?? guidance['concern_guidance'] ?? '')
        .toString();
    final recommendations = extractList(
      guidance['recommendations'] ?? guidance['next_steps'],
    );
    final consultation =
        (guidance['professional_consultation'] ??
                guidance['consultation_recommendation'] ??
                '')
            .toString();
    final suggestedActivities = extractList(
      activities['activities'] ??
          guidance['suggested_activities'] ??
          guidance['activities'],
    );

    if (summary.isEmpty &&
        recommendations.isEmpty &&
        consultation.isEmpty &&
        suggestedActivities.isEmpty) {
      return const SizedBox.shrink();
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              NurtureLanguage.t(
                'Personalized Guidance & Activities',
                'ذاتی نوعیت کی رہنمائی اور سرگرمیاں',
              ),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (summary.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(summary),
            ],
            if (consultation.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppTheme.mintSurface,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.medical_services_outlined,
                      size: 18,
                      color: AppTheme.primaryTeal,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        consultation,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (recommendations.isNotEmpty) ...[
              const SizedBox(height: 10),
              for (final rec in recommendations)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.check_circle_outline_rounded,
                        size: 16,
                        color: AppTheme.primaryTeal,
                      ),
                      const SizedBox(width: 6),
                      Expanded(child: Text(rec)),
                    ],
                  ),
                ),
            ],
            if (suggestedActivities.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                NurtureLanguage.t(
                  'Suggested Developmental Activities',
                  'تجویز کردہ نشوونما کی سرگرمیاں',
                ),
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5,
                ),
              ),
              const SizedBox(height: 6),
              for (final act in suggestedActivities)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.play_arrow_rounded,
                        size: 16,
                        color: AppTheme.softBlue,
                      ),
                      const SizedBox(width: 6),
                      Expanded(child: Text(act)),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

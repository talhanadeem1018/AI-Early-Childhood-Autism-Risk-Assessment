import 'package:flutter/material.dart';

import '../../core/constants/disclaimers.dart';
import '../../core/localization/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/age_utils.dart';
import '../../core/widgets/animated_ui_wrappers.dart';
import '../../core/widgets/app_shell.dart';
import '../../core/widgets/child_avatar.dart';
import '../../core/widgets/interactive_medical_mascot.dart';
import '../../models/child_profile.dart';
import '../../providers/app_state_provider.dart';
import '../assessment/assessment_history_screen.dart';
import '../assessment/assessment_screen.dart';
import '../camera_observation/camera_activity_selection_screen.dart';
import '../camera_observation/observation_history_screen.dart';
import '../child_profiles/child_profile_list_screen.dart';
import '../home_guidance/personalized_activities_screen.dart';
import '../reports/pdf_reports_screen.dart';
import '../screen_time/screen_time_entry_screen.dart';
import '../screen_time/screen_time_history_screen.dart';
import '../screen_time/screen_time_trends_screen.dart';
import '../settings/settings_screen.dart';
import 'analytics_screen.dart';
import 'developmental_progress_screen.dart';

class HomeDashboardScreen extends StatelessWidget {
  const HomeDashboardScreen({super.key, this.state});

  final AppStateProvider? state;

  @override
  Widget build(BuildContext context) {
    final provider = state ?? AppStateProvider.instance;

    return AnimatedBuilder(
      animation: Listenable.merge([provider, NurtureLanguage.localeNotifier]),
      builder: (context, _) {
        final child = provider.activeChild;
        if (child == null) {
          return ChildProfileListScreen(state: provider);
        }

        final assessments = provider.assessmentsForChild(child.id);
        final latestAssessment = assessments.isNotEmpty
            ? assessments.first
            : null;
        final hasDraft = provider.hasActiveDraft(child.id);
        final observations = provider.observationsForChild(child.id);
        final latestObs = observations.isNotEmpty ? observations.first : null;
        final todayScreenMins = provider.dailyScreenTimeTotal(
          child.id,
          DateTime.now(),
        );
        final guideline = provider.whoGuidelineForChild(child, todayScreenMins);
        final activities = provider.recommendedActivitiesForChild(child);
        final completedCount = activities
            .where((a) => a.progressStatus == 'completed')
            .length;

        return AppShellScaffold(
          title: 'NurtureSteps',
          pendingSyncCount: provider.pendingSyncCount,
          onSyncTap: provider.syncNow,
          actions: [
            IconButton(
              tooltip: 'Switch child',
              icon: const Icon(Icons.switch_account_outlined),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ChildProfileListScreen(
                    state: provider,
                    openDashboardOnSelect: false,
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Settings',
              icon: const Icon(Icons.settings_outlined),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => SettingsScreen(state: provider),
                ),
              ),
            ),
          ],
          body: RefreshIndicator(
            onRefresh: () async {
              await provider.syncNow();
              await provider.refreshChildModules(child.id);
            },
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // Chatbot access lives in the single main-navigation FAB so
                // the assistant is not offered twice on the dashboard.
                _ChildHeaderCard(
                  child: child,
                  onSwitch: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ChildProfileListScreen(
                        state: provider,
                        openDashboardOnSelect: false,
                      ),
                    ),
                  ),
                ),
                if (provider.needsNewAssessmentForChild(child)) ...[
                  const SizedBox(height: 12),
                  Card(
                    key: const Key('new-assessment-available'),
                    color: AppTheme.mintSurface,
                    child: ListTile(
                      leading: const Icon(
                        Icons.auto_awesome_rounded,
                        color: AppTheme.primaryTeal,
                      ),
                      title: Text(
                        NurtureLanguage.t(
                          'New assessment available',
                          'نیا اسیسمنٹ دستیاب ہے',
                        ),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      subtitle: Text(
                        NurtureLanguage.t(
                          '${child.childName} has moved into the ${provider.currentAgeGroupForChild(child)} age group. Previous results are kept unchanged.',
                          '${child.childName} اب ${provider.currentAgeGroupForChild(child)} عمر گروپ میں آ گیا ہے۔ پچھلے نتائج تبدیل نہیں کیے جاتے۔',
                        ),
                      ),
                      trailing: FilledButton(
                        key: const Key('start-new-assessment'),
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                AssessmentScreen(child: child, state: provider),
                          ),
                        ),
                        child: Text(NurtureLanguage.t('Start', 'شروع کریں')),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                _DoctorNurtureInteractiveCard(childName: child.childName),
                const SizedBox(height: 14),

                if (hasDraft) ...[
                  Card(
                    color: AppTheme.mintSurface,
                    child: ListTile(
                      leading: const Icon(
                        Icons.pending_actions_rounded,
                        color: AppTheme.primaryTeal,
                      ),
                      title: Text(
                        NurtureLanguage.t(
                          'Incomplete Assessment Draft',
                          'نامکمل اسیسمنٹ ڈرافٹ',
                        ),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      subtitle: Text(
                        NurtureLanguage.t(
                          'Resume where you left off for ${child.childName}.',
                          '${child.childName} کے لیے جہاں چھوڑا تھا وہاں سے جاری رکھیں۔',
                        ),
                      ),
                      trailing: FilledButton(
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                AssessmentScreen(child: child, state: provider),
                          ),
                        ),
                        child: Text(NurtureLanguage.t('Resume', 'جاری رکھیں')),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],

                // Real-time Summary Metrics Grid
                Row(
                  children: [
                    Expanded(
                      child: _MetricTile(
                        title: NurtureLanguage.t(
                          'Latest Assessment',
                          'تازہ ترین اسیسمنٹ',
                        ),
                        value: latestAssessment == null
                            ? NurtureLanguage.t('Not done', 'مکمل نہیں')
                            : latestAssessment.concernLevel
                                  .replaceAll('_', ' ')
                                  .toUpperCase(),
                        subtitle: latestAssessment == null
                            ? NurtureLanguage.t('Tap to start', 'شروع کریں')
                            : (latestAssessment.concernPercentage != null
                                  ? '${latestAssessment.concernPercentage!.toStringAsFixed(0)}% score'
                                  : NurtureLanguage.t(
                                      'Insufficient info',
                                      'ناکافی معلومات',
                                    )),
                        color: AppTheme.primaryTeal,
                        icon: Icons.assignment_turned_in_outlined,
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => AssessmentHistoryScreen(
                              child: child,
                              state: provider,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _MetricTile(
                        title: 'Today Screen Time',
                        value: '${todayScreenMins}m',
                        subtitle: 'WHO limit: ${guideline['limit']}m/day',
                        color: guideline['exceeds'] == true
                            ? AppTheme.moderateColor
                            : AppTheme.softBlue,
                        icon: Icons.devices_outlined,
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => ScreenTimeTrendsScreen(
                              child: child,
                              state: provider,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _MetricTile(
                        title: 'Recent Observation',
                        value: latestObs == null
                            ? 'None yet'
                            : '${latestObs.attentionProxyScore.toStringAsFixed(0)}%',
                        subtitle: latestObs == null
                            ? 'Guided camera'
                            : latestObs.engagementLevel.toUpperCase(),
                        color: AppTheme.gentlePurple,
                        icon: Icons.videocam_outlined,
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => ObservationHistoryScreen(
                              child: child,
                              state: provider,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _MetricTile(
                        title: 'Home Activities',
                        value: '$completedCount / ${activities.length}',
                        subtitle: 'Completed',
                        color: AppTheme.lowColor,
                        icon: Icons.extension_outlined,
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => PersonalizedActivitiesScreen(
                              child: child,
                              state: provider,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),

                Text(
                  'Monitoring Modules',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 10),

                _ModuleNavCard(
                  icon: Icons.quiz_outlined,
                  color: AppTheme.primaryTeal,
                  title: '1. Developmental Assessment',
                  subtitle:
                      'One-question-at-a-time age-appropriate screening & history',
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          AssessmentScreen(child: child, state: provider),
                    ),
                  ),
                ),
                _ModuleNavCard(
                  icon: Icons.face_retouching_natural_outlined,
                  color: AppTheme.gentlePurple,
                  title: '2. AI Facial & Behavioral Observation',
                  subtitle:
                      'On-device Google ML Kit guided play observation (no video stored)',
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => CameraActivitySelectionScreen(
                        child: child,
                        state: provider,
                      ),
                    ),
                  ),
                ),
                _ModuleNavCard(
                  icon: Icons.schedule_rounded,
                  color: AppTheme.softBlue,
                  title: '3. Screen-Time & Daily Behavior',
                  subtitle:
                      'Log daily usage, view history & WHO age-based trend alerts',
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ScreenTimeHistoryScreen(
                        child: child,
                        state: provider,
                      ),
                    ),
                  ),
                  trailingAction: IconButton(
                    tooltip: 'Quick log screen time',
                    icon: const Icon(Icons.add_circle_outline),
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ScreenTimeEntryScreen(
                          child: child,
                          state: provider,
                        ),
                      ),
                    ),
                  ),
                ),
                _ModuleNavCard(
                  icon: Icons.lightbulb_outline_rounded,
                  color: AppTheme.lowColor,
                  title: '4. Personalized Home Guidance',
                  subtitle:
                      'Parent-guided play activities ranked by age & assessment needs',
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => PersonalizedActivitiesScreen(
                        child: child,
                        state: provider,
                      ),
                    ),
                  ),
                ),
                _ModuleNavCard(
                  icon: Icons.insights_rounded,
                  color: AppTheme.deepTeal,
                  title: '5. Developmental Progress & Analytics',
                  subtitle:
                      'Domain charts, CDC milestones, concern & screen trends',
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          AnalyticsScreen(child: child, state: provider),
                    ),
                  ),
                  trailingAction: IconButton(
                    tooltip: 'CDC Milestones & Progress',
                    icon: const Icon(Icons.timeline_rounded),
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => DevelopmentalProgressScreen(
                          child: child,
                          state: provider,
                        ),
                      ),
                    ),
                  ),
                ),
                _ModuleNavCard(
                  icon: Icons.picture_as_pdf_outlined,
                  color: AppTheme.moderateColor,
                  title: 'PDF Progress Reports',
                  subtitle:
                      'Generate, preview, save & share clinician-ready PDF summaries',
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          PdfReportsScreen(child: child, state: provider),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                const DisclaimerBanner(text: Disclaimers.medical),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ChildHeaderCard extends StatelessWidget {
  const _ChildHeaderCard({required this.child, required this.onSwitch});

  final ChildProfile child;
  final VoidCallback onSwitch;

  @override
  Widget build(BuildContext context) {
    final months = AgeUtils.calculateAgeInMonths(child.dateOfBirth);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppTheme.deepTeal, AppTheme.primaryTeal],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        children: [
          ChildAvatar(
            radius: 30,
            avatarId: child.avatarId,
            backgroundColor: Colors.white.withValues(alpha: 0.2),
            showBorder: false,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  child.childName,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 19,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  AgeUtils.formatAgeBreakdown(
                    child.dateOfBirth,
                    isUrdu: NurtureLanguage.isUrdu,
                  ),
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                ),
                const SizedBox(height: 2),
                Text(
                  '$months ${NurtureLanguage.t('months', 'ماہ')} • ${AgeUtils.ageBandForMonths(months)}',
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: onSwitch,
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            child: const Text('Switch'),
          ),
        ],
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.color,
    required this.icon,
    required this.onTap,
  });

  final String title;
  final String value;
  final String subtitle;
  final Color color;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Icon(icon, color: color, size: 20),
                  const Icon(
                    Icons.arrow_forward_ios,
                    size: 12,
                    color: AppTheme.textMuted,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                ),
              ),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppTheme.textMuted,
                  fontSize: 11.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModuleNavCard extends StatelessWidget {
  const _ModuleNavCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailingAction,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Widget? trailingAction;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: 0.12),
          child: Icon(icon, color: color),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Text(subtitle, style: const TextStyle(fontSize: 12.5)),
        trailing: trailingAction ?? const Icon(Icons.chevron_right_rounded),
        onTap: onTap,
      ),
    );
  }
}

class _DoctorNurtureInteractiveCard extends StatelessWidget {
  const _DoctorNurtureInteractiveCard({required this.childName});

  final String childName;

  @override
  Widget build(BuildContext context) {
    return AnimatedEntrance(
      delay: Duration.zero,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: AppTheme.mintSurface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: AppTheme.primaryTeal.withValues(alpha: 0.25),
          ),
          boxShadow: [
            BoxShadow(
              color: AppTheme.primaryTeal.withValues(alpha: 0.08),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          children: [
            const InteractiveMedicalMascot(size: 54, showSpeechBubble: true),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Text(
                        'Dr. Nurture',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 14.5,
                          color: AppTheme.deepTeal,
                        ),
                      ),
                      SizedBox(width: 6),
                      Icon(
                        Icons.verified_rounded,
                        size: 16,
                        color: AppTheme.primaryTeal,
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Watching over $childName\'s milestones. Tap Dr. Nurture for quick tips!',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppTheme.textPrimary,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

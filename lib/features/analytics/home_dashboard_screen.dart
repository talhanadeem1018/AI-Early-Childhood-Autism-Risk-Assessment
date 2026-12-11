import 'package:flutter/material.dart';

import '../../core/constants/disclaimers.dart';
import '../../core/localization/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/age_utils.dart';
import '../../core/widgets/app_shell.dart';
import '../../core/widgets/child_avatar.dart';
import '../../models/child_profile.dart';
import '../../providers/app_state_provider.dart';
import '../assessment/assessment_history_screen.dart';
import '../assessment/assessment_screen.dart';
import '../camera_observation/camera_activity_selection_screen.dart';
import '../camera_observation/observation_history_screen.dart';
import '../child_profiles/child_profile_list_screen.dart';
import '../child_profiles/add_child_profile_screen.dart';
import '../profile/parent_profile_screen.dart';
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

        return Scaffold(
          appBar: AppBar(
            automaticallyImplyLeading: false,
            toolbarHeight: 78,
            titleSpacing: 16,
            title: _ParentHeader(provider: provider, child: child),
            actions: [
              if (provider.pendingSyncCount > 0)
                IconButton(
                  tooltip: '${provider.pendingSyncCount} pending sync',
                  onPressed: provider.syncNow,
                  icon: const Icon(Icons.sync),
                ),
              IconButton(
                tooltip: NurtureLanguage.t('Settings', 'ترتیبات'),
                icon: const Icon(Icons.settings_outlined),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => SettingsScreen(state: provider),
                  ),
                ),
              ),
              const SizedBox(width: 8),
            ],
          ),
          body: RefreshIndicator(
            onRefresh: () async {
              await provider.syncNow();
              await provider.refreshChildModules(child.id);
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 900),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _ChildSelector(provider: provider, child: child),
                        const SizedBox(height: 16),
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
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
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
                                    builder: (_) => AssessmentScreen(
                                      child: child,
                                      state: provider,
                                    ),
                                  ),
                                ),
                                child: Text(
                                  NurtureLanguage.t('Start', 'شروع کریں'),
                                ),
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),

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
                                  'Incomplete Assessment',
                                  'نامکمل اسیسمنٹ ڈرافٹ',
                                ),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              subtitle: Text(
                                NurtureLanguage.t(
                                  'Continue where you left off.',
                                  '${child.childName} کے لیے جہاں چھوڑا تھا وہاں سے جاری رکھیں۔',
                                ),
                              ),
                              trailing: FilledButton(
                                onPressed: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => AssessmentScreen(
                                      child: child,
                                      state: provider,
                                    ),
                                  ),
                                ),
                                child: Text(
                                  NurtureLanguage.t('Resume', 'جاری رکھیں'),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],

                        _MetricTile(
                          featured: true,
                          title: NurtureLanguage.t(
                            'Latest Assessment',
                            'تازہ ترین اسیسمنٹ',
                          ),
                          value: latestAssessment == null
                              ? NurtureLanguage.t('Not done', 'مکمل نہیں')
                              : _localizedDashboardLevel(
                                  latestAssessment.concernLevel,
                                ),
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
                              builder: (_) => latestAssessment == null
                                  ? AssessmentScreen(
                                      child: child,
                                      state: provider,
                                    )
                                  : AssessmentHistoryScreen(
                                      child: child,
                                      state: provider,
                                    ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          NurtureLanguage.t(
                            'Development overview',
                            'نشوونما کا جائزہ',
                          ),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 10),
                        _ResponsiveTiles(
                          children: [
                            _MetricTile(
                              title: NurtureLanguage.t(
                                'Today Screen Time',
                                'آج کا اسکرین ٹائم',
                              ),
                              value: NurtureLanguage.t(
                                '${todayScreenMins}m',
                                '$todayScreenMins منٹ',
                              ),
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
                            _MetricTile(
                              title: NurtureLanguage.t(
                                'Recent Observation',
                                'حالیہ مشاہدہ',
                              ),
                              value: latestObs == null
                                  ? NurtureLanguage.t(
                                      'None yet',
                                      'ابھی کوئی نہیں',
                                    )
                                  : '${latestObs.attentionProxyScore.toStringAsFixed(0)}%',
                              subtitle: latestObs == null
                                  ? NurtureLanguage.t(
                                      'Guided camera',
                                      'رہنمائی کے ساتھ کیمرہ',
                                    )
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
                            _MetricTile(
                              title: NurtureLanguage.t(
                                'Home Activities',
                                'گھریلو سرگرمیاں',
                              ),
                              value: '$completedCount / ${activities.length}',
                              subtitle: NurtureLanguage.t('Completed', 'مکمل'),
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
                          ],
                        ),
                        const SizedBox(height: 18),

                        Text(
                          NurtureLanguage.t(
                            'Development tools',
                            'نشوونما کے اوزار',
                          ),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 10),

                        _ResponsiveTiles(
                          children: [
                            _ModuleNavCard(
                              icon: Icons.quiz_outlined,
                              color: AppTheme.primaryTeal,
                              title: NurtureLanguage.t('Assessment', 'اسیسمنٹ'),
                              subtitle: NurtureLanguage.t(
                                'One-question-at-a-time age-appropriate screening & history',
                                'عمر کے مطابق سوالات اور اسیسمنٹ کی تاریخ',
                              ),
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => AssessmentScreen(
                                    child: child,
                                    state: provider,
                                  ),
                                ),
                              ),
                            ),
                            _ModuleNavCard(
                              icon: Icons.face_retouching_natural_outlined,
                              color: AppTheme.gentlePurple,
                              title: NurtureLanguage.t(
                                'AI Observation',
                                'اے آئی مشاہدہ',
                              ),
                              subtitle: NurtureLanguage.t(
                                'On-device Google ML Kit guided play observation (no video stored)',
                                'گوگل ایم ایل کٹ کے ذریعے کھیل کا مشاہدہ، ویڈیو محفوظ نہیں ہوتی',
                              ),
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
                              title: NurtureLanguage.t(
                                'Screen Time',
                                'اسکرین ٹائم',
                              ),
                              subtitle: NurtureLanguage.t(
                                'Log daily usage, view history & WHO age-based trend alerts',
                                'روزانہ استعمال، سابقہ ریکارڈ اور عمر کے مطابق عالمی ادارہ صحت کی ہدایات',
                              ),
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
                                tooltip: NurtureLanguage.t(
                                  'Quick log screen time',
                                  'اسکرین ٹائم درج کریں',
                                ),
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
                              title: NurtureLanguage.t(
                                'Home Guidance',
                                'گھریلو رہنمائی',
                              ),
                              subtitle: NurtureLanguage.t(
                                'Parent-guided play activities ranked by age & assessment needs',
                                'عمر اور اسیسمنٹ کے مطابق والدین کی رہنمائی میں سرگرمیاں',
                              ),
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
                              title: NurtureLanguage.t(
                                'Progress & Analytics',
                                'پیش رفت اور تجزیہ',
                              ),
                              subtitle: NurtureLanguage.t(
                                'Domain charts, CDC milestones, concern & screen trends',
                                'نشوونما کے چارٹس، مراحل، تشویش اور اسکرین ٹائم کے رجحانات',
                              ),
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => AnalyticsScreen(
                                    child: child,
                                    state: provider,
                                  ),
                                ),
                              ),
                              trailingAction: IconButton(
                                tooltip: NurtureLanguage.t(
                                  'CDC Milestones & Progress',
                                  'نشوونما کے مراحل اور پیش رفت',
                                ),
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
                              title: NurtureLanguage.t(
                                'PDF Reports',
                                'پی ڈی ایف رپورٹس',
                              ),
                              subtitle: NurtureLanguage.t(
                                'Generate, preview, save & share clinician-ready PDF summaries',
                                'طبی ماہرین کے لیے پی ڈی ایف رپورٹس بنائیں، دیکھیں، محفوظ کریں اور شیئر کریں',
                              ),
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => PdfReportsScreen(
                                    child: child,
                                    state: provider,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        const SizedBox(height: 12),
                        DisclaimerBanner(
                          text: NurtureLanguage.t(
                            Disclaimers.medical,
                            NurtureLanguage.disclaimer,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ChildSelector extends StatelessWidget {
  const _ChildSelector({required this.provider, required this.child});
  final AppStateProvider provider;
  final ChildProfile child;
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                NurtureLanguage.t('Select Child', 'بچہ منتخب کریں'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),

            Text(
              NurtureLanguage.t(
                '${provider.children.length} children',
                '${provider.children.length} بچے',
              ),
              style: const TextStyle(fontSize: 12, color: AppTheme.textMuted),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final item in provider.children)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () async {
                      if (item.id == child.id) {
                        return;
                      }
                      final error = await provider.selectChild(item.id);
                      if (error != null && context.mounted) {
                        ScaffoldMessenger.of(
                          context,
                        ).showSnackBar(SnackBar(content: Text(error)));
                      }
                    },
                    child: SizedBox(
                      width: 76,
                      child: Column(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: item.id == child.id
                                    ? AppTheme.primaryTeal
                                    : Colors.transparent,
                                width: 2,
                              ),
                            ),
                            child: ChildAvatar(
                              avatarId: item.avatarId,
                              radius: 24,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            item.childName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: item.id == child.id
                                  ? FontWeight.w800
                                  : FontWeight.w500,
                            ),
                          ),
                          Text(
                            _compactAge(item.dateOfBirth),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppTheme.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => AddChildProfileScreen(state: provider),
                  ),
                ),
                child: SizedBox(
                  width: 72,
                  child: Column(
                    children: [
                      Container(
                        width: 58,
                        height: 58,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppTheme.primaryTeal.withValues(alpha: .45),
                          ),
                        ),
                        child: const Icon(
                          Icons.add_rounded,
                          color: AppTheme.primaryTeal,
                          size: 30,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        NurtureLanguage.t('Add child', 'بچہ شامل کریں'),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ResponsiveTiles extends StatelessWidget {
  const _ResponsiveTiles({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = constraints.maxWidth >= 720
          ? 3
          : constraints.maxWidth >= 300
          ? 2
          : 1;
      final width = (constraints.maxWidth - (columns - 1) * 12) / columns;
      return Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (var i = 0; i < children.length; i++)
            SizedBox(
              width:
                  columns == 2 &&
                      children.length.isOdd &&
                      i == children.length - 1
                  ? constraints.maxWidth
                  : width,
              child: children[i],
            ),
        ],
      );
    },
  );
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.color,
    required this.icon,
    required this.onTap,
    this.featured = false,
  });
  final String title, value, subtitle;
  final Color color;
  final IconData icon;
  final VoidCallback onTap;
  final bool featured;
  @override
  Widget build(BuildContext context) {
    final foreground = featured ? Colors.white : color;
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: featured
          ? AppTheme.deepTeal
          : Color.alphaBlend(
              color.withValues(alpha: .10),
              Theme.of(context).colorScheme.surface,
            ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: foreground, size: 26),
                  const Spacer(),
                  Icon(
                    Icons.arrow_forward_rounded,
                    color: foreground,
                    size: 18,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                title,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: featured ? Colors.white70 : AppTheme.textPrimary,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                value,
                style: TextStyle(
                  fontSize: featured ? 25 : 21,
                  fontWeight: FontWeight.w800,
                  color: foreground,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 12,
                  color: featured ? Colors.white70 : AppTheme.textMuted,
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
  final String title, subtitle;
  final VoidCallback onTap;
  final Widget? trailingAction;
  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    elevation: 1,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: .13),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(icon, color: color),
                ),
                const Spacer(),
                trailingAction ??
                    Icon(Icons.arrow_forward_rounded, color: color, size: 18),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              style: const TextStyle(
                fontSize: 12,
                color: AppTheme.textMuted,
                height: 1.35,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

String _localizedDashboardLevel(String level) {
  switch (level.toLowerCase()) {
    case 'low':
      return NurtureLanguage.t('LOW', 'کم تشویش');
    case 'moderate':
      return NurtureLanguage.t('MODERATE', 'معتدل تشویش');
    case 'high':
      return NurtureLanguage.t('HIGH', 'زیادہ تشویش');
    case 'insufficient_information':
    case 'insufficient_data':
      return NurtureLanguage.t('INSUFFICIENT INFORMATION', 'ناکافی معلومات');
    default:
      return level.replaceAll('_', ' ').toUpperCase();
  }
}

String _compactAge(DateTime dob) {
  final months = AgeUtils.calculateAgeInMonths(dob);
  return NurtureLanguage.t(
    '${months ~/ 12}y ${months % 12}m',
    '${months ~/ 12} سال ${months % 12} ماہ',
  );
}

class _ParentHeader extends StatelessWidget {
  const _ParentHeader({required this.provider, required this.child});
  final AppStateProvider provider;
  final ChildProfile child;

  @override
  Widget build(BuildContext context) {
    final parent = provider.parentProfile;
    final name = (parent?.fullName ?? NurtureLanguage.t('Parent', 'والدین'))
        .trim();
    final displayName = name
        .split(RegExp(r'\s+'))
        .map(
          (word) =>
              word.isEmpty ? word : word[0].toUpperCase() + word.substring(1),
        )
        .join(' ');
    final relation = child.relationship;
    final relationship = switch (relation) {
      'father' => NurtureLanguage.t('Father', 'والد'),
      'mother' => NurtureLanguage.t('Mother', 'والدہ'),
      'guardian' => NurtureLanguage.t('Guardian', 'سرپرست'),
      'grandfather' => NurtureLanguage.t('Grandfather', 'دادا / نانا'),
      'grandmother' => NurtureLanguage.t('Grandmother', 'دادی / نانی'),
      'other_caregiver' =>
        child.relationshipOther.trim().isNotEmpty
            ? child.relationshipOther
            : NurtureLanguage.t('Caregiver', 'نگہداشت کرنے والا'),
      'parent' => NurtureLanguage.t('Parent', 'والدین'),
      _ => NurtureLanguage.t('Relationship not set', 'رشتہ درج نہیں'),
    };
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => ParentProfileScreen(state: provider)),
      ),
      child: Row(
        children: [
          ChildAvatar(avatarId: parent?.avatarId ?? 'bear', radius: 25),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.deepTeal,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  relationship,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppTheme.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

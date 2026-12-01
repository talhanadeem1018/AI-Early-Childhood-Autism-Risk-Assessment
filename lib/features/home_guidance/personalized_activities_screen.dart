import 'package:flutter/material.dart';

import '../../core/constants/disclaimers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_shell.dart';
import '../../models/child_profile.dart';
import '../../providers/app_state_provider.dart';
import 'activity_completion_tracking_screen.dart';
import 'activity_details_screen.dart';

class PersonalizedActivitiesScreen extends StatefulWidget {
  const PersonalizedActivitiesScreen({
    super.key,
    required this.child,
    this.state,
  });

  final ChildProfile child;
  final AppStateProvider? state;

  @override
  State<PersonalizedActivitiesScreen> createState() =>
      _PersonalizedActivitiesScreenState();
}

class _PersonalizedActivitiesScreenState
    extends State<PersonalizedActivitiesScreen> {
  String _domainFilter = 'all';

  @override
  Widget build(BuildContext context) {
    final provider = widget.state ?? AppStateProvider.instance;

    return AnimatedBuilder(
      animation: provider,
      builder: (context, _) {
        final recommended = provider.recommendedActivitiesForChild(widget.child);
        final assessments = provider.assessmentsForChild(widget.child.id);
        final latestConcern = assessments.isNotEmpty
            ? assessments.first.concernLevel.toLowerCase()
            : 'none';

        final filtered = _domainFilter == 'all'
            ? recommended
            : recommended.where((a) => a.domain == _domainFilter).toList();

        return AppShellScaffold(
          title: 'Home Guidance',
          actions: [
            IconButton(
              tooltip: 'Completion tracking',
              icon: const Icon(Icons.checklist_rounded),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ActivityCompletionTrackingScreen(
                    child: widget.child,
                    state: provider,
                  ),
                ),
              ),
            ),
          ],
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const DisclaimerBanner(text: Disclaimers.homeGuidance),
              if (latestConcern == 'high') ...[
                const SizedBox(height: 10),
                const DisclaimerBanner(
                  text: Disclaimers.highConcernNote,
                  isWarning: true,
                ),
              ],
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final pair in const [
                      ['all', 'All'],
                      ['communication', 'Communication'],
                      ['social_interaction', 'Social'],
                      ['attention', 'Attention'],
                      ['motor_development', 'Motor'],
                      ['general_development', 'General'],
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(pair[1]),
                          selected: _domainFilter == pair[0],
                          onSelected: (_) =>
                              setState(() => _domainFilter = pair[0]),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (filtered.isEmpty)
                const EmptyStateWidget(
                  icon: Icons.extension_off_outlined,
                  title: 'No Activities in This Category',
                  message: 'Switch category filters to see age-appropriate home play activities.',
                )
              else
                for (final act in filtered)
                  Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    child: ListTile(
                      contentPadding: const EdgeInsets.all(14),
                      title: Row(
                        children: [
                          Expanded(
                            child: Text(
                              act.title,
                              style: const TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                          _statusChip(act.progressStatus),
                        ],
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 4),
                          Text(act.recommendationReason),
                          const SizedBox(height: 4),
                          Text(
                            '${act.domain.replaceAll('_', ' ')} • ${act.estimatedDurationMinutes} min',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppTheme.primaryTeal,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ActivityDetailsScreen(
                            child: widget.child,
                            activity: act,
                            state: provider,
                          ),
                        ),
                      ),
                    ),
                  ),
            ],
          ),
        );
      },
    );
  }

  Widget _statusChip(String status) {
    final color = status == 'completed'
        ? AppTheme.lowColor
        : (status == 'in_progress'
            ? AppTheme.softBlue
            : AppTheme.textMuted);
    return Chip(
      visualDensity: VisualDensity.compact,
      backgroundColor: color.withValues(alpha: 0.12),
      label: Text(
        status.replaceAll('_', ' ').toUpperCase(),
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }
}

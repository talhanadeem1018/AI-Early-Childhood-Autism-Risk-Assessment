import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/constants/disclaimers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/age_utils.dart';
import '../../core/widgets/app_shell.dart';
import '../../models/child_profile.dart';
import '../../providers/app_state_provider.dart';

class DevelopmentalProgressScreen extends StatelessWidget {
  const DevelopmentalProgressScreen({
    super.key,
    required this.child,
    this.state,
  });

  final ChildProfile child;
  final AppStateProvider? state;

  @override
  Widget build(BuildContext context) {
    final provider = state ?? AppStateProvider.instance;
    final ageMonths = AgeUtils.calculateAgeInMonths(child.dateOfBirth);
    final checklists = provider.cdcMilestones;

    // Pick closest CDC milestone age checklist <= child age (or earliest)
    Map<String, dynamic>? activeChecklist;
    for (final c in checklists) {
      final m = (c['age_months'] as num).toInt();
      if (m <= ageMonths || activeChecklist == null) {
        activeChecklist = c;
      }
    }

    final assessments = provider.assessmentsForChild(child.id);
    final activities = provider.recommendedActivitiesForChild(child);
    final completed =
        activities.where((a) => a.progressStatus == 'completed').length;

    return AppShellScaffold(
      title: 'Developmental Progress',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const DisclaimerBanner(text: Disclaimers.medical),
          const SizedBox(height: 14),
          Card(
            color: AppTheme.mintSurface,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${child.childName} — ${AgeUtils.formatAgeLabel(child.dateOfBirth)}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Assessments Completed: ${assessments.length} • Home Activities Completed: $completed/${activities.length}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          if (assessments.length >= 2) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Concern-Level Progression',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    for (final a in assessments.take(5))
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${a.concernLevel.toUpperCase()} (${a.concernPercentage?.toStringAsFixed(0) ?? '--'}%)',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        trailing: Text(
                          DateFormat.yMMMd().format(a.createdAt),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
          ],
          if (activeChecklist != null) ...[
            Text(
              'CDC Milestone Reference (${activeChecklist['label']})',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              'Skills most children (75%+) show by ${activeChecklist['label']}. Reference: CDC Learn the Signs. Act Early.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            for (final entry
                in (activeChecklist['domains'] as Map<String, dynamic>).entries)
              Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.key.replaceAll('_', ' ').toUpperCase(),
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: AppTheme.primaryTeal,
                          fontSize: 12.5,
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (final item in (entry.value as List))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 5),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                Icons.check_circle_outline,
                                size: 16,
                                color: AppTheme.primaryTeal,
                              ),
                              const SizedBox(width: 8),
                              Expanded(child: Text(item.toString())),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

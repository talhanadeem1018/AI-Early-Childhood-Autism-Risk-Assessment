import 'package:flutter/material.dart';

import '../../core/constants/disclaimers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/age_utils.dart';
import '../../core/widgets/app_shell.dart';
import '../../models/child_profile.dart';
import '../../providers/app_state_provider.dart';
import 'live_camera_observation_screen.dart';
import 'observation_history_screen.dart';

class CameraActivitySelectionScreen extends StatelessWidget {
  const CameraActivitySelectionScreen({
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
    final activities = provider.guidedCameraActivities;

    return AppShellScaffold(
      title: 'Camera Observation',
      actions: [
        IconButton(
          tooltip: 'Observation history',
          icon: const Icon(Icons.history_rounded),
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) =>
                  ObservationHistoryScreen(child: child, state: provider),
            ),
          ),
        ),
      ],
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const DisclaimerBanner(text: Disclaimers.observation),
          const SizedBox(height: 14),
          Text(
            'Guided Activities for ${child.childName} ($ageMonths months)',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            'Select an interactive play prompt. Processing runs locally with Google ML Kit (max 5 minutes) and never uploads raw video.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 14),
          if (activities.isEmpty)
            const EmptyStateWidget(
              icon: Icons.videocam_off_outlined,
              title: 'No Camera Activities Configured',
              message: 'Observation dataset is currently unavailable.',
            )
          else
            for (final act in activities)
              Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              act.title,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 16,
                              ),
                            ),
                          ),
                          Chip(
                            visualDensity: VisualDensity.compact,
                            backgroundColor: AppTheme.mintSurface,
                            label: Text(
                              '${act.recommendedDurationSeconds}s',
                              style: const TextStyle(
                                color: AppTheme.primaryTeal,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Ages ${act.minAgeMonths}–${act.maxAgeMonths} months • Max ${act.maxDurationSeconds}s',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 10),
                      for (var i = 0; i < act.instructions.length; i++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            '${i + 1}. ${act.instructions[i]}',
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => LiveCameraObservationScreen(
                                child: child,
                                activity: act,
                                state: provider,
                              ),
                            ),
                          ),
                          icon: const Icon(Icons.videocam_rounded),
                          label: const Text('Start Guided Observation'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

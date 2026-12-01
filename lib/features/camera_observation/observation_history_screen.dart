import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/constants/disclaimers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_shell.dart';
import '../../models/child_profile.dart';
import '../../providers/app_state_provider.dart';
import 'camera_activity_selection_screen.dart';
import 'observation_result_screen.dart';

class ObservationHistoryScreen extends StatelessWidget {
  const ObservationHistoryScreen({
    super.key,
    required this.child,
    this.state,
  });

  final ChildProfile child;
  final AppStateProvider? state;

  @override
  Widget build(BuildContext context) {
    final provider = state ?? AppStateProvider.instance;

    return AnimatedBuilder(
      animation: provider,
      builder: (context, _) {
        final sessions = provider.observationsForChild(child.id);

        return AppShellScaffold(
          title: 'Observation History',
          body: sessions.isEmpty
              ? EmptyStateWidget(
                  icon: Icons.visibility_outlined,
                  title: 'No Observations Yet',
                  message:
                      'Run a short guided camera activity to record on-device engagement indicators for ${child.childName}.',
                  actionLabel: 'Start Camera Activity',
                  onAction: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => CameraActivitySelectionScreen(
                        child: child,
                        state: provider,
                      ),
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    const DisclaimerBanner(text: Disclaimers.observation),
                    const SizedBox(height: 12),
                    for (final s in sessions)
                      Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: ListTile(
                          leading: const CircleAvatar(
                            backgroundColor: AppTheme.mintSurface,
                            child: Icon(
                              Icons.videocam_rounded,
                              color: AppTheme.primaryTeal,
                            ),
                          ),
                          title: Text(
                            s.activityTitle,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            '${DateFormat.yMMMd().add_jm().format(s.recordedAt)}\n'
                            'Engagement: ${s.attentionProxyScore.toStringAsFixed(0)}% • Face vis: ${s.faceVisibilityRatio.toStringAsFixed(0)}%',
                          ),
                          isThreeLine: true,
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ObservationResultScreen(
                                child: child,
                                session: s,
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
}

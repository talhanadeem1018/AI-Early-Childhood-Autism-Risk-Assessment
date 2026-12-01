import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_shell.dart';
import '../../models/child_profile.dart';
import '../../providers/app_state_provider.dart';
import 'activity_details_screen.dart';

class ActivityCompletionTrackingScreen extends StatefulWidget {
  const ActivityCompletionTrackingScreen({
    super.key,
    required this.child,
    this.state,
  });

  final ChildProfile child;
  final AppStateProvider? state;

  @override
  State<ActivityCompletionTrackingScreen> createState() =>
      _ActivityCompletionTrackingScreenState();
}

class _ActivityCompletionTrackingScreenState
    extends State<ActivityCompletionTrackingScreen> {
  String _statusFilter = 'all';

  @override
  Widget build(BuildContext context) {
    final provider = widget.state ?? AppStateProvider.instance;

    return AnimatedBuilder(
      animation: provider,
      builder: (context, _) {
        final all = provider.recommendedActivitiesForChild(widget.child);
        final completed =
            all.where((a) => a.progressStatus == 'completed').length;
        final inProgress =
            all.where((a) => a.progressStatus == 'in_progress').length;
        final pending = all.length - completed - inProgress;
        final pct = all.isEmpty ? 0.0 : (completed / all.length);

        final visible = _statusFilter == 'all'
            ? all
            : all.where((a) => a.progressStatus == _statusFilter).toList();

        return AppShellScaffold(
          title: 'Activity Progress',
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                color: AppTheme.mintSurface,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${(pct * 100).toStringAsFixed(0)}% Completed ($completed of ${all.length})',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: LinearProgressIndicator(
                          value: pct,
                          minHeight: 10,
                          color: AppTheme.lowColor,
                          backgroundColor: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Completed: $completed • In Progress: $inProgress • Pending: $pending',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'all', label: Text('All')),
                  ButtonSegment(value: 'completed', label: Text('Done')),
                  ButtonSegment(value: 'in_progress', label: Text('Active')),
                  ButtonSegment(value: 'pending', label: Text('Pending')),
                ],
                selected: {_statusFilter},
                onSelectionChanged: (s) =>
                    setState(() => _statusFilter = s.first),
              ),
              const SizedBox(height: 12),
              for (final act in visible)
                Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    title: Text(
                      act.title,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      'Status: ${act.progressStatus.replaceAll('_', ' ')}'
                      '${act.parentNotes.isEmpty ? '' : '\nNote: ${act.parentNotes}'}',
                    ),
                    trailing: IconButton(
                      tooltip: act.progressStatus == 'completed'
                          ? 'Undo completion'
                          : 'Mark completed',
                      icon: Icon(
                        act.progressStatus == 'completed'
                            ? Icons.undo_rounded
                            : Icons.check_circle_outline_rounded,
                        color: AppTheme.primaryTeal,
                      ),
                      onPressed: () => provider.updateActivityStatus(
                        childId: widget.child.id,
                        activityCode: act.activityId,
                        status: act.progressStatus == 'completed'
                            ? 'pending'
                            : 'completed',
                        parentNotes: act.parentNotes,
                      ),
                    ),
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
}

import 'package:flutter/material.dart';

import '../../core/constants/disclaimers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_shell.dart';
import '../../models/activity_model.dart';
import '../../models/child_profile.dart';
import '../../providers/app_state_provider.dart';

class ActivityDetailsScreen extends StatefulWidget {
  const ActivityDetailsScreen({
    super.key,
    required this.child,
    required this.activity,
    this.state,
  });

  final ChildProfile child;
  final DevelopmentalActivity activity;
  final AppStateProvider? state;

  @override
  State<ActivityDetailsScreen> createState() => _ActivityDetailsScreenState();
}

class _ActivityDetailsScreenState extends State<ActivityDetailsScreen> {
  late String _status;
  late final TextEditingController _notesController;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _status = widget.activity.progressStatus;
    _notesController = TextEditingController(text: widget.activity.parentNotes);
  }

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _updateStatus(String nextStatus) async {
    setState(() => _saving = true);
    try {
      await (widget.state ?? AppStateProvider.instance).updateActivityStatus(
        childId: widget.child.id,
        activityCode: widget.activity.activityId,
        status: nextStatus,
        parentNotes: _notesController.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _status = nextStatus;
        _saving = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Activity marked as ${nextStatus.replaceAll('_', ' ')}.',
          ),
        ),
      );
    } catch (err) {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.activity;

    return AppShellScaffold(
      title: 'Activity Details',
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        a.title,
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${a.domain.replaceAll('_', ' ').toUpperCase()} • Ages ${a.minAgeMonths}–${a.maxAgeMonths}m • ~${a.estimatedDurationMinutes} min',
                        style: const TextStyle(
                          color: AppTheme.primaryTeal,
                          fontWeight: FontWeight.w700,
                          fontSize: 12.5,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(a.description),
                      const SizedBox(height: 12),
                      const Text(
                        'Objective',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      Text(a.objective),
                      const SizedBox(height: 12),
                      const Text(
                        'Materials Needed',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      for (final m in a.requiredMaterials) Text('• $m'),
                      const SizedBox(height: 12),
                      const Text(
                        'Step-by-Step Instructions',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 4),
                      for (var i = 0; i < a.steps.length; i++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text('${i + 1}. ${a.steps[i]}'),
                        ),
                      if (a.safetyGuidance.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          'Safety note: ${a.safetyGuidance}',
                          style: const TextStyle(
                            color: AppTheme.moderateColor,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      Text(
                        'Source: ${a.sourceReference} (v${a.datasetVersion})',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Track Completion (${_status.replaceAll('_', ' ').toUpperCase()})',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _notesController,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'Parent Notes (how your child responded)',
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            onPressed: _saving
                                ? null
                                : () => _updateStatus('completed'),
                            icon: const Icon(Icons.check_circle_outline),
                            label: const Text('Mark Completed'),
                          ),
                          OutlinedButton(
                            onPressed: _saving
                                ? null
                                : () => _updateStatus('in_progress'),
                            child: const Text('In Progress'),
                          ),
                          if (_status != 'pending')
                            TextButton(
                              onPressed: _saving
                                  ? null
                                  : () => _updateStatus('pending'),
                              child: const Text('Undo / Reset to Pending'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const DisclaimerBanner(text: Disclaimers.homeGuidance),
            ],
          ),
        ),
      ),
    );
  }
}

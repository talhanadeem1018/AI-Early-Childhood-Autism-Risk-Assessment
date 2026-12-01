import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/constants/disclaimers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_shell.dart';
import '../../models/child_profile.dart';
import '../../models/observation_model.dart';

class ObservationResultScreen extends StatelessWidget {
  const ObservationResultScreen({
    super.key,
    required this.child,
    required this.session,
  });

  final ChildProfile child;
  final ObservationSessionRecord session;

  @override
  Widget build(BuildContext context) {
    return AppShellScaffold(
      title: 'Observation Summary',
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                color: AppTheme.mintSurface,
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        session.activityTitle,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${child.childName} • ${DateFormat.yMMMd().add_jm().format(session.recordedAt)}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          _statPill(
                            'Engagement Indicator',
                            '${session.attentionProxyScore.toStringAsFixed(0)}% (${session.engagementLevel.toUpperCase()})',
                          ),
                          const SizedBox(width: 10),
                          _statPill(
                            'Face Visibility',
                            '${session.faceVisibilityRatio.toStringAsFixed(0)}%',
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(session.summaryText),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Extracted On-Device Indicators (No Video Stored)',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 10),
                      _metricRow('Duration', '${session.durationSeconds} s'),
                      _metricRow(
                        'Frames Processed',
                        '${session.framesProcessed} (${session.faceDetectedFrames} with face)',
                      ),
                      _metricRow('Lighting Quality', session.lightingStatus),
                      for (final m in session.metrics)
                        _metricRow(
                          m.metricName.replaceAll('_', ' '),
                          '${m.metricValue.toStringAsFixed(2)} ${m.unit}',
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const DisclaimerBanner(
                text: Disclaimers.observation,
                isWarning: true,
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Done'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statPill(String label, String value) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
            const SizedBox(height: 2),
            Text(
              value,
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                color: AppTheme.deepTeal,
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _metricRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(color: AppTheme.textMuted, fontSize: 13),
            ),
          ),
          Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
          ),
        ],
      ),
    );
  }
}

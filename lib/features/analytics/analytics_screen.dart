import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../core/constants/disclaimers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_shell.dart';
import '../../models/child_profile.dart';
import '../../providers/app_state_provider.dart';

class AnalyticsScreen extends StatefulWidget {
  const AnalyticsScreen({
    super.key,
    required this.child,
    this.state,
  });

  final ChildProfile child;
  final AppStateProvider? state;

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  String _period = 'monthly'; // daily | weekly | monthly | custom
  DateTimeRange? _customRange;
  bool _refreshing = false;

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 2),
      lastDate: now,
      initialDateRange: _customRange ??
          DateTimeRange(
            start: now.subtract(const Duration(days: 30)),
            end: now,
          ),
    );
    if (picked != null) {
      setState(() {
        _period = 'custom';
        _customRange = picked;
      });
    }
  }

  DateTimeRange _effectiveRange() {
    final now = DateUtils.dateOnly(DateTime.now());
    if (_period == 'custom' && _customRange != null) {
      return _customRange!;
    }
    final days = _period == 'daily' ? 0 : (_period == 'weekly' ? 6 : 29);
    return DateTimeRange(
      start: now.subtract(Duration(days: days)),
      end: now,
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = widget.state ?? AppStateProvider.instance;

    return AnimatedBuilder(
      animation: provider,
      builder: (context, _) {
        final range = _effectiveRange();
        final start = range.start;
        final end = DateTime(
          range.end.year,
          range.end.month,
          range.end.day,
          23,
          59,
          59,
        );

        final assessments = provider
            .assessmentsForChild(widget.child.id)
            .where((a) => !a.createdAt.isBefore(start) && !a.createdAt.isAfter(end))
            .toList()
            .reversed
            .toList();

        final observations = provider
            .observationsForChild(widget.child.id)
            .where((o) => !o.recordedAt.isBefore(start) && !o.recordedAt.isAfter(end))
            .toList()
            .reversed
            .toList();

        final screenEntries = provider
            .screenTimeForChild(widget.child.id)
            .where((s) => !s.entryDate.isBefore(start) && !s.entryDate.isAfter(end))
            .toList();

        final activities = provider.recommendedActivitiesForChild(widget.child);
        final done =
            activities.where((a) => a.progressStatus == 'completed').length;
        final active =
            activities.where((a) => a.progressStatus == 'in_progress').length;
        final pending = activities.length - done - active;

        return AppShellScaffold(
          title: 'Analytics',
          actions: [
            IconButton(
              tooltip: 'Custom date range',
              icon: const Icon(Icons.date_range_rounded),
              onPressed: _pickCustomRange,
            ),
            IconButton(
              tooltip: 'Refresh analytics',
              icon: _refreshing
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded),
              onPressed: _refreshing
                  ? null
                  : () async {
                      setState(() => _refreshing = true);
                      await provider.refreshChildModules(widget.child.id);
                      if (mounted) setState(() => _refreshing = false);
                    },
            ),
          ],
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'daily', label: Text('Daily')),
                  ButtonSegment(value: 'weekly', label: Text('Weekly')),
                  ButtonSegment(value: 'monthly', label: Text('Monthly')),
                  ButtonSegment(value: 'custom', label: Text('Custom')),
                ],
                selected: {_period},
                onSelectionChanged: (s) {
                  if (s.first == 'custom') {
                    _pickCustomRange();
                  } else {
                    setState(() => _period = s.first);
                  }
                },
              ),
              const SizedBox(height: 8),
              Text(
                'Filter: ${start.toIso8601String().substring(0, 10)} to ${range.end.toIso8601String().substring(0, 10)}',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 14),

              // 1. Assessment Score Trend
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Assessment Score Trend (${assessments.length})',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 12),
                      if (assessments.where((a) => a.concernPercentage != null).isEmpty)
                        const Text(
                          'No scored assessments in this date range yet.',
                          style: TextStyle(color: AppTheme.textMuted),
                        )
                      else
                        SizedBox(
                          height: 180,
                          child: LineChart(
                            LineChartData(
                              minY: 0,
                              maxY: 100,
                              borderData: FlBorderData(show: false),
                              titlesData: const FlTitlesData(
                                topTitles: AxisTitles(),
                                rightTitles: AxisTitles(),
                                bottomTitles: AxisTitles(),
                              ),
                              lineBarsData: [
                                LineChartBarData(
                                  isCurved: true,
                                  color: AppTheme.primaryTeal,
                                  barWidth: 3,
                                  spots: [
                                    for (var i = 0; i < assessments.length; i++)
                                      if (assessments[i].concernPercentage != null)
                                        FlSpot(
                                          i.toDouble(),
                                          assessments[i].concernPercentage!,
                                        ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // 2. Domain-Wise Latest Scores
              if (assessments.isNotEmpty && assessments.last.domains.isNotEmpty) ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Latest Domain-Wise Scores',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          height: 180,
                          child: BarChart(
                            BarChartData(
                              maxY: 100,
                              borderData: FlBorderData(show: false),
                              titlesData: FlTitlesData(
                                topTitles: const AxisTitles(),
                                rightTitles: const AxisTitles(),
                                bottomTitles: AxisTitles(
                                  sideTitles: SideTitles(
                                    showTitles: true,
                                    getTitlesWidget: (val, _) {
                                      final i = val.toInt();
                                      final doms = assessments.last.domains;
                                      if (i < 0 || i >= doms.length) {
                                        return const SizedBox.shrink();
                                      }
                                      final short = doms[i].domain.length > 5
                                          ? doms[i].domain.substring(0, 5)
                                          : doms[i].domain;
                                      return Text(
                                        short,
                                        style: const TextStyle(fontSize: 10),
                                      );
                                    },
                                  ),
                                ),
                              ),
                              barGroups: [
                                for (var i = 0;
                                    i < assessments.last.domains.length;
                                    i++)
                                  BarChartGroupData(
                                    x: i,
                                    barRods: [
                                      BarChartRodData(
                                        toY: assessments
                                                .last.domains[i].concernPercentage ??
                                            0.0,
                                        width: 18,
                                        borderRadius: BorderRadius.circular(6),
                                        color: assessments.last.domains[i].isFlagged
                                            ? AppTheme.moderateColor
                                            : AppTheme.primaryTeal,
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],

              // 3. Camera Observation Engagement & Screen-Time Summary
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Camera Observation & Screen-Time Summary',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Observation Sessions: ${observations.length}\n'
                        'Average Engagement Indicator: ${observations.isEmpty ? '--' : '${(observations.fold<double>(0, (s, e) => s + e.attentionProxyScore) / observations.length).toStringAsFixed(0)}%'}\n'
                        'Screen-Time Entries: ${screenEntries.length} (${screenEntries.fold<int>(0, (s, e) => s + e.durationMinutes)} min total)',
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // 4. Activity Completion Statistics
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Home Activity Completion Statistics',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Completed: $done • In Progress: $active • Pending: $pending',
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const DisclaimerBanner(text: Disclaimers.medical),
            ],
          ),
        );
      },
    );
  }
}

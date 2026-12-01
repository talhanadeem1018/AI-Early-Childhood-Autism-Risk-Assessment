import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../core/constants/disclaimers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_shell.dart';
import '../../models/child_profile.dart';
import '../../providers/app_state_provider.dart';

class ScreenTimeTrendsScreen extends StatefulWidget {
  const ScreenTimeTrendsScreen({
    super.key,
    required this.child,
    this.state,
  });

  final ChildProfile child;
  final AppStateProvider? state;

  @override
  State<ScreenTimeTrendsScreen> createState() => _ScreenTimeTrendsScreenState();
}

class _ScreenTimeTrendsScreenState extends State<ScreenTimeTrendsScreen> {
  String _period = 'weekly'; // daily | weekly | monthly

  @override
  Widget build(BuildContext context) {
    final provider = widget.state ?? AppStateProvider.instance;

    return AnimatedBuilder(
      animation: provider,
      builder: (context, _) {
        final entries = provider.screenTimeForChild(widget.child.id);
        final today = DateUtils.dateOnly(DateTime.now());
        final daysBack = _period == 'daily' ? 1 : (_period == 'monthly' ? 30 : 7);
        final cutoff = today.subtract(Duration(days: daysBack - 1));

        final inPeriod = entries
            .where((e) => !e.entryDate.isBefore(cutoff))
            .toList();

        final dailyTotals = <String, int>{};
        var edu = 0;
        var ent = 0;
        var gam = 0;
        for (final e in inPeriod) {
          dailyTotals[e.formattedDate] =
              (dailyTotals[e.formattedDate] ?? 0) + e.durationMinutes;
          if (e.category == 'educational') edu += e.durationMinutes;
          if (e.category == 'entertainment') ent += e.durationMinutes;
          if (e.category == 'gaming_video') gam += e.durationMinutes;
        }

        final sortedDays = dailyTotals.keys.toList()..sort();
        final totalMins = edu + ent + gam;
        final avgMins =
            sortedDays.isEmpty ? 0 : (totalMins / sortedDays.length).round();
        final todayMins =
            provider.dailyScreenTimeTotal(widget.child.id, today);
        final guideline = provider.whoGuidelineForChild(
          widget.child,
          todayMins > 0 ? todayMins : avgMins,
        );

        return AppShellScaffold(
          title: 'Screen-Time Trends',
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'daily', label: Text('Daily')),
                  ButtonSegment(value: 'weekly', label: Text('Weekly')),
                  ButtonSegment(value: 'monthly', label: Text('Monthly')),
                ],
                selected: {_period},
                onSelectionChanged: (s) => setState(() => _period = s.first),
              ),
              const SizedBox(height: 14),
              DisclaimerBanner(
                text: guideline['alert_message'].toString(),
                isWarning: guideline['exceeds'] == true,
              ),
              const SizedBox(height: 14),
              if (inPeriod.isEmpty)
                const EmptyStateWidget(
                  icon: Icons.show_chart_rounded,
                  title: 'No Data in Selected Period',
                  message:
                      'Add screen-time entries to visualize daily usage and category breakdown charts.',
                )
              else ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Daily Usage (minutes) — Avg $avgMins min/day',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 16),
                        SizedBox(
                          height: 200,
                          child: BarChart(
                            BarChartData(
                              borderData: FlBorderData(show: false),
                              gridData: const FlGridData(show: true),
                              titlesData: FlTitlesData(
                                topTitles: const AxisTitles(),
                                rightTitles: const AxisTitles(),
                                bottomTitles: AxisTitles(
                                  sideTitles: SideTitles(
                                    showTitles: true,
                                    getTitlesWidget: (val, meta) {
                                      final i = val.toInt();
                                      if (i < 0 || i >= sortedDays.length) {
                                        return const SizedBox.shrink();
                                      }
                                      return Text(
                                        sortedDays[i].substring(5),
                                        style: const TextStyle(fontSize: 10),
                                      );
                                    },
                                  ),
                                ),
                              ),
                              barGroups: [
                                for (var i = 0; i < sortedDays.length; i++)
                                  BarChartGroupData(
                                    x: i,
                                    barRods: [
                                      BarChartRodData(
                                        toY: dailyTotals[sortedDays[i]]!
                                            .toDouble(),
                                        width: 18,
                                        borderRadius: BorderRadius.circular(6),
                                        color: dailyTotals[sortedDays[i]]! >
                                                (guideline['limit'] as int)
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
                const SizedBox(height: 14),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Category Breakdown ($totalMins min total)',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          height: 180,
                          child: PieChart(
                            PieChartData(
                              centerSpaceRadius: 36,
                              sections: [
                                if (edu > 0)
                                  PieChartSectionData(
                                    value: edu.toDouble(),
                                    title: 'Edu\n${edu}m',
                                    color: AppTheme.primaryTeal,
                                    radius: 56,
                                    titleStyle: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                if (ent > 0)
                                  PieChartSectionData(
                                    value: ent.toDouble(),
                                    title: 'Ent\n${ent}m',
                                    color: AppTheme.softBlue,
                                    radius: 56,
                                    titleStyle: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                if (gam > 0)
                                  PieChartSectionData(
                                    value: gam.toDouble(),
                                    title: 'Game\n${gam}m',
                                    color: AppTheme.gentlePurple,
                                    radius: 56,
                                    titleStyle: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              const DisclaimerBanner(text: Disclaimers.screenTime),
            ],
          ),
        );
      },
    );
  }
}

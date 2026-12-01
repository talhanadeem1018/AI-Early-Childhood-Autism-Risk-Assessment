import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_shell.dart';
import '../../models/child_profile.dart';
import '../../models/screen_time_model.dart';
import '../../providers/app_state_provider.dart';
import 'screen_time_entry_screen.dart';
import 'screen_time_trends_screen.dart';

class ScreenTimeHistoryScreen extends StatefulWidget {
  const ScreenTimeHistoryScreen({super.key, required this.child, this.state});

  final ChildProfile child;
  final AppStateProvider? state;

  @override
  State<ScreenTimeHistoryScreen> createState() =>
      _ScreenTimeHistoryScreenState();
}

class _ScreenTimeHistoryScreenState extends State<ScreenTimeHistoryScreen> {
  String _categoryFilter = 'all';

  Future<void> _deleteEntry(
    AppStateProvider provider,
    ScreenTimeEntry entry,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Screen-Time Entry?'),
        content: Text(
          'Remove ${entry.durationMinutes} min (${entry.category}) on ${entry.formattedDate}?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: AppTheme.highColor),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await provider.deleteScreenTimeEntry(widget.child.id, entry.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = widget.state ?? AppStateProvider.instance;

    return AnimatedBuilder(
      animation: provider,
      builder: (context, _) {
        final allEntries = provider.screenTimeForChild(widget.child.id);
        final filtered = _categoryFilter == 'all'
            ? allEntries
            : allEntries.where((e) => e.category == _categoryFilter).toList();
        final todayTotal = provider.dailyScreenTimeTotal(
          widget.child.id,
          DateTime.now(),
        );
        final guideline = provider.whoGuidelineForChild(
          widget.child,
          todayTotal,
        );

        return AppShellScaffold(
          title: 'Screen-Time History',
          pendingSyncCount: provider.pendingSyncCount,
          actions: [
            IconButton(
              tooltip: 'Screen-time trends',
              icon: const Icon(Icons.bar_chart_rounded),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ScreenTimeTrendsScreen(
                    child: widget.child,
                    state: provider,
                  ),
                ),
              ),
            ),
          ],
          floatingActionButton: FloatingActionButton.extended(
            heroTag: 'screen-time-history-fab',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) =>
                    ScreenTimeEntryScreen(child: widget.child, state: provider),
              ),
            ),
            icon: const Icon(Icons.add),
            label: const Text('Log Usage'),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 90),
            children: [
              DisclaimerBanner(
                text: guideline['alert_message'].toString(),
                isWarning: guideline['exceeds'] == true,
              ),
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final pair in const [
                      ['all', 'All'],
                      ['educational', 'Educational'],
                      ['entertainment', 'Entertainment'],
                      ['gaming_video', 'Gaming/Video'],
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(pair[1]),
                          selected: _categoryFilter == pair[0],
                          onSelected: (_) =>
                              setState(() => _categoryFilter = pair[0]),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (filtered.isEmpty)
                EmptyStateWidget(
                  icon: Icons.devices_other_rounded,
                  title: 'No Screen-Time Records',
                  message:
                      'Log daily educational, entertainment, or gaming/video minutes to monitor habits against WHO guidelines.',
                  actionLabel: 'Log Screen Time',
                  onAction: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ScreenTimeEntryScreen(
                        child: widget.child,
                        state: provider,
                      ),
                    ),
                  ),
                )
              else
                for (final e in filtered)
                  Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: AppTheme.mintSurface,
                        child: Text(
                          '${e.durationMinutes}m',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.primaryTeal,
                          ),
                        ),
                      ),
                      title: Text(
                        '${e.category.replaceAll('_', ' ').toUpperCase()} • ${e.formattedDate}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                        ),
                      ),
                      subtitle: Text(
                        '${e.sessionCount} session(s) on ${e.device}'
                        '${e.behaviorTags.isEmpty ? '' : '\nTags: ${e.behaviorTags.join(', ')}'}',
                      ),
                      isThreeLine: e.behaviorTags.isNotEmpty,
                      trailing: PopupMenuButton<String>(
                        onSelected: (val) {
                          if (val == 'edit') {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => ScreenTimeEntryScreen(
                                  child: widget.child,
                                  existing: e,
                                  state: provider,
                                ),
                              ),
                            );
                          } else if (val == 'delete') {
                            _deleteEntry(provider, e);
                          }
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'edit', child: Text('Edit')),
                          PopupMenuItem(value: 'delete', child: Text('Delete')),
                        ],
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

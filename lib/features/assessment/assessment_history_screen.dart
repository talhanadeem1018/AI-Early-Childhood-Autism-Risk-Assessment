import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/localization/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_shell.dart';
import '../../models/assessment_model.dart';
import '../../models/child_profile.dart';
import '../../providers/app_state_provider.dart';
import 'assessment_result_screen.dart';
import 'assessment_screen.dart';

class AssessmentHistoryScreen extends StatefulWidget {
  const AssessmentHistoryScreen({super.key, required this.child, this.state});

  final ChildProfile child;
  final AppStateProvider? state;

  @override
  State<AssessmentHistoryScreen> createState() =>
      _AssessmentHistoryScreenState();
}

class _AssessmentHistoryScreenState extends State<AssessmentHistoryScreen> {
  bool _loadingDetails = false;

  Color _colorFor(String level) {
    switch (level.toLowerCase()) {
      case 'low':
        return AppTheme.lowColor;
      case 'moderate':
        return AppTheme.moderateColor;
      case 'high':
        return AppTheme.highColor;
      default:
        return AppTheme.softBlue;
    }
  }

  String _labelFor(String level) {
    switch (level.toLowerCase()) {
      case 'low':
        return NurtureLanguage.t('LOW CONCERN', 'کم تشویش');
      case 'moderate':
        return NurtureLanguage.t('MODERATE CONCERN', 'معتدل تشویش');
      case 'high':
        return NurtureLanguage.t('HIGH CONCERN', 'زیادہ تشویش');
      case 'insufficient_information':
      case 'insufficient_data':
        return NurtureLanguage.t('INSUFFICIENT INFORMATION', 'ناکافی معلومات');
      default:
        return level.toUpperCase();
    }
  }

  Future<void> _openDetails(
    AppStateProvider provider,
    AssessmentRecord item,
  ) async {
    if (_loadingDetails) return;
    if (item.id.isEmpty) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => AssessmentResultScreen(
            child: widget.child,
            result: item,
            state: provider,
          ),
        ),
      );
      return;
    }

    setState(() => _loadingDetails = true);
    try {
      final full = await provider.fetchAssessmentDetails(
        item.id,
        language: NurtureLanguage.current,
      );
      if (!mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => AssessmentResultScreen(
            child: widget.child,
            // The details endpoint omits aggregate score fields that the
            // history row already contains; keep the richer values.
            result: full.mergeFallback(item),
            state: provider,
          ),
        ),
      );
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(err.toString())));
    } finally {
      if (mounted) setState(() => _loadingDetails = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = widget.state ?? AppStateProvider.instance;

    return AnimatedBuilder(
      animation: Listenable.merge([provider, NurtureLanguage.localeNotifier]),
      builder: (context, _) {
        final history = provider.assessmentsForChild(widget.child.id);

        return AppShellScaffold(
          title: NurtureLanguage.t('Assessment History', 'اسیسمنٹ کی تاریخ'),
          pendingSyncCount: provider.pendingSyncCount,
          floatingActionButton: FloatingActionButton.extended(
            heroTag: 'assessment-history-fab',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) =>
                    AssessmentScreen(child: widget.child, state: provider),
              ),
            ),
            icon: const Icon(Icons.assignment_add),
            label: Text(NurtureLanguage.t('New Assessment', 'نئی اسیسمنٹ')),
          ),
          body: Stack(
            children: [
              RefreshIndicator(
                onRefresh: () => provider.refreshAssessmentHistory(
                  widget.child.id,
                  language: NurtureLanguage.current,
                ),
                child: history.isEmpty
                    ? ListView(
                        children: [
                          SizedBox(
                            height: 420,
                            child: EmptyStateWidget(
                              icon: Icons.assignment_outlined,
                              title: NurtureLanguage.t(
                                'No Assessments Yet',
                                'ابھی تک کوئی اسیسمنٹ نہیں',
                              ),
                              message: NurtureLanguage.t(
                                'Complete your first age-based developmental monitoring questionnaire for ${widget.child.childName}.',
                                '${widget.child.childName} کے لیے پہلا عمر کے مطابق سوالنامہ مکمل کریں۔',
                              ),
                              actionLabel: NurtureLanguage.t(
                                'Start Assessment',
                                'اسیسمنٹ شروع کریں',
                              ),
                              onAction: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => AssessmentScreen(
                                    child: widget.child,
                                    state: provider,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      )
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 90),
                        children: [
                          DisclaimerBanner(text: NurtureLanguage.disclaimer),
                          const SizedBox(height: 14),
                          for (final item in history)
                            Card(
                              margin: const EdgeInsets.only(bottom: 10),
                              child: ListTile(
                                leading: CircleAvatar(
                                  backgroundColor: _colorFor(
                                    item.concernLevel,
                                  ).withValues(alpha: 0.14),
                                  child: Icon(
                                    Icons.assignment_turned_in_rounded,
                                    color: _colorFor(item.concernLevel),
                                  ),
                                ),
                                title: Text(
                                  _labelFor(item.concernLevel),
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: _colorFor(item.concernLevel),
                                  ),
                                ),
                                subtitle: Text(
                                  '${DateFormat.yMMMd().add_jm().format(item.createdAt.toLocal())}\n'
                                  '${item.ageGroup} • ${item.concernPercentage != null ? '${item.concernPercentage!.toStringAsFixed(1)}%' : NurtureLanguage.t('Insufficient information', 'ناکافی معلومات')}',
                                ),
                                isThreeLine: true,
                                trailing: const Icon(
                                  Icons.chevron_right_rounded,
                                ),
                                onTap: () => _openDetails(provider, item),
                              ),
                            ),
                        ],
                      ),
              ),
              if (_loadingDetails)
                Container(
                  color: Colors.black12,
                  child: const Center(child: CircularProgressIndicator()),
                ),
            ],
          ),
        );
      },
    );
  }
}

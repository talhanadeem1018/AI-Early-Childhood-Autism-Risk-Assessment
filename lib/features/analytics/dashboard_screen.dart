import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

const String _sampleChildName = 'Ayan';
const String _sampleChildAge = '2 years, 4 months';
const String _sampleLatestResult = 'Low concern';
const String _sampleAssessmentDate = '1 Dec 2026';

const Color _dashboardBackground = Color(0xFFF7F8F5);
const Color _dashboardText = Color(0xFF293437);
const Color _dashboardMutedText = Color(0xFF687477);
const Color _dashboardBorder = Color(0xFFE2E7E4);
const Color _dashboardSoftTeal = Color(0xFFEAF3F1);

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  static const List<_QuickAction> _actions = [
    _QuickAction(
      icon: Icons.videocam_outlined,
      title: 'Video Observation',
      description: 'Upload a video',
    ),
    _QuickAction(
      icon: Icons.schedule_outlined,
      title: 'Screen-Time Log',
      description: 'Add today’s screen time',
    ),
    _QuickAction(
      icon: Icons.lightbulb_outline_rounded,
      title: 'Home Activities',
      description: 'Browse suggested activities',
    ),
    _QuickAction(
      icon: Icons.show_chart_rounded,
      title: 'Progress',
      description: 'See trends over time',
    ),
  ];

  void _showPreviewMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _dashboardBackground,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          children: [
            _buildHeader(),
            const SizedBox(height: 26),
            _buildSectionLabel('Child profile'),
            const SizedBox(height: 10),
            _buildChildProfile(),
            const SizedBox(height: 22),
            _buildAssessmentCard(),
            const SizedBox(height: 24),
            _buildSectionLabel('Quick Actions'),
            const SizedBox(height: 12),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _actions.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: 1.08,
              ),
              itemBuilder: (context, index) {
                final action = _actions[index];
                return _QuickActionTile(
                  action: action,
                  onTap: () => _showPreviewMessage(
                    '${action.title} will be available here.',
                  ),
                );
              },
            ),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        backgroundColor: Colors.white,
        indicatorColor: _dashboardSoftTeal,
        selectedIndex: 0,
        onDestinationSelected: (index) {
          if (index != 0) {
            const destinations = ['Home', 'Assessments', 'Progress', 'Profile'];
            _showPreviewMessage(
              '${destinations[index]} will be available here.',
            );
          }
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.assignment_outlined),
            selectedIcon: Icon(Icons.assignment_rounded),
            label: 'Assessments',
          ),
          NavigationDestination(
            icon: Icon(Icons.insights_outlined),
            selectedIcon: Icon(Icons.insights_rounded),
            label: 'Progress',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline_rounded),
            selectedIcon: Icon(Icons.person_rounded),
            label: 'Profile',
          ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Row(
      children: [
        const Expanded(
          child: Text(
            'GrowSteps',
            style: TextStyle(
              color: _dashboardText,
              fontSize: 23,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: _dashboardBorder),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: _dashboardSoftTeal,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: const Text(
                  'EN',
                  style: TextStyle(
                    color: AppTheme.deepTeal,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(9),
                onTap: () => _showPreviewMessage(
                  'Urdu translation will be added separately.',
                ),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  child: Text(
                    'اردو',
                    style: TextStyle(
                      color: _dashboardMutedText,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSectionLabel(String label) {
    return Text(
      label,
      style: const TextStyle(
        color: _dashboardText,
        fontSize: 16,
        fontWeight: FontWeight.w700,
      ),
    );
  }

  Widget _buildChildProfile() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration(),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: _dashboardSoftTeal,
              shape: BoxShape.circle,
            ),
            child: const Text(
              'AY',
              style: TextStyle(
                color: AppTheme.deepTeal,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 13),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _sampleChildName,
                  style: TextStyle(
                    color: _dashboardText,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(height: 3),
                Text(
                  _sampleChildAge,
                  style: TextStyle(color: _dashboardMutedText, fontSize: 13),
                ),
              ],
            ),
          ),
          const Icon(
            Icons.chevron_right_rounded,
            color: _dashboardMutedText,
            size: 22,
          ),
        ],
      ),
    );
  }

  Widget _buildAssessmentCard() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: _cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Developmental Assessment',
            style: TextStyle(
              color: _dashboardText,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 17),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Latest result',
                      style: TextStyle(
                        color: _dashboardMutedText,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    SizedBox(height: 5),
                    Text(
                      _sampleAssessmentDate,
                      style: TextStyle(
                        color: _dashboardText,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F3F1),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Text(
                  _sampleLatestResult,
                  style: TextStyle(
                    color: _dashboardMutedText,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Text(
            'A helpful snapshot of Ayan’s development, not a diagnosis.',
            style: TextStyle(
              color: _dashboardMutedText,
              fontSize: 13,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () => _showPreviewMessage(
                'Assessment preview — your responses are not being saved.',
              ),
              child: const Text('Start Assessment'),
            ),
          ),
          Align(
            alignment: Alignment.center,
            child: TextButton(
              onPressed: () => _showPreviewMessage(
                'Assessment history will be available here.',
              ),
              style: TextButton.styleFrom(
                foregroundColor: AppTheme.deepTeal,
                minimumSize: const Size(48, 40),
                textStyle: const TextStyle(fontWeight: FontWeight.w600),
              ),
              child: const Text('View History'),
            ),
          ),
        ],
      ),
    );
  }

  BoxDecoration _cardDecoration() {
    return BoxDecoration(
      color: Colors.white,
      border: Border.all(color: _dashboardBorder),
      borderRadius: BorderRadius.circular(18),
    );
  }
}

class _QuickAction {
  const _QuickAction({
    required this.icon,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final String title;
  final String description;
}

class _QuickActionTile extends StatelessWidget {
  const _QuickActionTile({required this.action, required this.onTap});

  final _QuickAction action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: _dashboardBorder),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: _dashboardSoftTeal,
                  borderRadius: BorderRadius.all(Radius.circular(11)),
                ),
                child: Icon(action.icon, color: AppTheme.primaryTeal, size: 20),
              ),
              const Spacer(),
              Text(
                action.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: _dashboardText,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                action.description,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: _dashboardMutedText,
                  fontSize: 11,
                  height: 1.25,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

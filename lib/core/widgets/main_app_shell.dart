import 'package:flutter/material.dart';

import '../../features/analytics/analytics_screen.dart';
import '../../features/analytics/home_dashboard_screen.dart';
import '../../features/chatbot/chatbot_screen.dart';
import '../../features/child_profiles/child_profile_list_screen.dart';
import '../../features/home_guidance/personalized_activities_screen.dart';
import '../../features/settings/settings_screen.dart';
import '../../providers/app_state_provider.dart';
import '../localization/app_strings.dart';
import '../services/session_service.dart';
import '../theme/app_theme.dart';

class MainAppShell extends StatefulWidget {
  const MainAppShell({
    super.key,
    this.session,
    this.state,
    this.initialTab = 0,
  });

  final SessionService? session;
  final AppStateProvider? state;
  final int initialTab;

  @override
  State<MainAppShell> createState() => _MainAppShellState();
}

class _MainAppShellState extends State<MainAppShell> {
  late int _currentIndex;
  late final SessionService _session;
  late final AppStateProvider _provider;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialTab;
    _session = widget.session ?? SessionService.instance;
    _provider = widget.state ?? AppStateProvider.instance;
  }

  void _onTabSelected(int index) {
    if (_currentIndex != index) {
      setState(() => _currentIndex = index);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([_provider, NurtureLanguage.localeNotifier]),
      builder: (context, _) {
        final activeChild = _provider.activeChild;

        final List<Widget> pages = [
          // Tab 0: Home Dashboard
          HomeDashboardScreen(state: _provider),

          // Tab 1: Children Profiles
          ChildProfileListScreen(
            state: _provider,
            openDashboardOnSelect: false,
          ),

          // Tab 2: Personalized Activities
          activeChild != null
              ? PersonalizedActivitiesScreen(
                  child: activeChild,
                  state: _provider,
                )
              : Scaffold(
                  appBar: AppBar(title: Text(NurtureLanguage.activities)),
                  body: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        NurtureLanguage.t(
                          'Please select or add a child profile first to view personalized activities.',
                          'سرگرمیاں دیکھنے کے لیے پہلے بچے کا پروفائل منتخب یا شامل کریں۔',
                        ),
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 16),
                      ),
                    ),
                  ),
                ),

          // Tab 3: Progress & Analytics
          activeChild != null
              ? AnalyticsScreen(
                  child: activeChild,
                  state: _provider,
                )
              : Scaffold(
                  appBar: AppBar(title: Text(NurtureLanguage.progress)),
                  body: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        NurtureLanguage.t(
                          'Please select or add a child profile first to view progress analytics.',
                          'پیش رفت اور تجزیات دیکھنے کے لیے پہلے بچے کا پروفائل منتخب یا شامل کریں۔',
                        ),
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 16),
                      ),
                    ),
                  ),
                ),

          // Tab 4: Profile & Settings
          SettingsScreen(
            session: _session,
            state: _provider,
            onBack: () => setState(() => _currentIndex = 0),
          ),
        ];

        return PopScope(
          canPop: _currentIndex == 0,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && _currentIndex != 0) {
              setState(() => _currentIndex = 0);
            }
          },
          child: Scaffold(
            body: IndexedStack(
              index: _currentIndex,
              children: pages,
            ),
            floatingActionButton: FloatingActionButton(
              key: const Key('main-chatbot-fab'),
              // All tabs live in an IndexedStack, so every FAB must own a
              // unique hero tag to avoid duplicate-hero errors on navigation.
              heroTag: 'main-chatbot-fab',
              backgroundColor: AppTheme.primaryTeal,
              foregroundColor: Colors.white,
              tooltip: NurtureLanguage.chatbot,
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => ChatbotScreen(
                      session: _session,
                      child: _provider.activeChild,
                      state: _provider,
                    ),
                  ),
                );
              },
              child: const Icon(Icons.smart_toy_outlined, size: 28),
            ),
            bottomNavigationBar: NavigationBar(
              selectedIndex: _currentIndex,
              onDestinationSelected: _onTabSelected,
              backgroundColor: Colors.white,
              indicatorColor: AppTheme.primaryTeal.withValues(alpha: 0.15),
              destinations: [
                NavigationDestination(
                  icon: const Icon(Icons.home_outlined),
                  selectedIcon: const Icon(Icons.home, color: AppTheme.primaryTeal),
                  label: NurtureLanguage.home,
                ),
                NavigationDestination(
                  icon: const Icon(Icons.people_outline),
                  selectedIcon: const Icon(Icons.people, color: AppTheme.primaryTeal),
                  label: NurtureLanguage.children,
                ),
                NavigationDestination(
                  icon: const Icon(Icons.sports_esports_outlined),
                  selectedIcon: const Icon(Icons.sports_esports, color: AppTheme.primaryTeal),
                  label: NurtureLanguage.activities,
                ),
                NavigationDestination(
                  icon: const Icon(Icons.insights_outlined),
                  selectedIcon: const Icon(Icons.insights, color: AppTheme.primaryTeal),
                  label: NurtureLanguage.progress,
                ),
                NavigationDestination(
                  icon: const Icon(Icons.person_outline),
                  selectedIcon: const Icon(Icons.person, color: AppTheme.primaryTeal),
                  label: NurtureLanguage.profile,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

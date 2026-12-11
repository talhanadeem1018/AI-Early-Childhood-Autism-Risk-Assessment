import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/age_utils.dart';
import '../../core/widgets/animated_ui_wrappers.dart';
import '../../core/widgets/app_shell.dart';
import '../../core/widgets/child_avatar.dart';
import '../../models/child_profile.dart';
import '../../providers/app_state_provider.dart';
import '../analytics/home_dashboard_screen.dart';
import 'add_child_profile_screen.dart';
import 'edit_child_profile_screen.dart';

class ChildProfileListScreen extends StatelessWidget {
  const ChildProfileListScreen({
    super.key,
    this.state,
    this.openDashboardOnSelect = true,
  });

  final AppStateProvider? state;
  final bool openDashboardOnSelect;

  @override
  Widget build(BuildContext context) {
    final provider = state ?? AppStateProvider.instance;

    return AnimatedBuilder(
      animation: Listenable.merge([provider, NurtureLanguage.localeNotifier]),
      builder: (context, _) {
        final children = provider.children;
        final activeId = provider.activeChild?.id;

        return AppShellScaffold(
          title: NurtureLanguage.t('Child Profiles', 'بچوں کے پروفائلز'),
          pendingSyncCount: provider.pendingSyncCount,
          onSyncTap: provider.syncNow,
          floatingActionButton: FloatingActionButton.extended(
            key: const Key('add-child-fab'),
            // FABs inside the shell's IndexedStack must each own a unique hero
            // tag; a null tag trips the shell's duplicate-hero guard test.
            heroTag: 'add-child-fab',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => AddChildProfileScreen(state: provider),
              ),
            ),
            icon: const Icon(Icons.person_add_alt_1_rounded),
            label: Text(NurtureLanguage.t('Add Child', 'بچہ شامل کریں')),
          ),
          body: children.isEmpty
              ? EmptyStateWidget(
                  icon: Icons.child_care_rounded,
                  title: NurtureLanguage.t(
                    'No Child Profiles Yet',
                    'ابھی تک کوئی پروفائل نہیں',
                  ),
                  message: NurtureLanguage.t(
                    'Add your child’s profile (0–60 months) to start age-appropriate developmental monitoring.',
                    'عمر کے مطابق نشوونما کی نگرانی شروع کرنے کے لیے اپنے بچے کا پروفائل (0–60 ماہ) شامل کریں۔',
                  ),
                  actionLabel: NurtureLanguage.t(
                    'Add Child Profile',
                    'بچے کا پروفائل شامل کریں',
                  ),
                  onAction: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => AddChildProfileScreen(state: provider),
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: provider.refreshChildrenFromServer,
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 90),
                    itemCount: children.length,
                    itemBuilder: (context, idx) {
                      final child = children[idx];
                      final isSelected = child.id == activeId;
                      return AnimatedEntrance(
                        delay: Duration(milliseconds: idx * 50),
                        child: _ChildCard(
                          child: child,
                          isSelected: isSelected,
                          onSelect: () async {
                            await provider.selectChild(child.id);
                            if (!context.mounted) return;
                            if (openDashboardOnSelect) {
                              Navigator.pushReplacement(
                                context,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      HomeDashboardScreen(state: provider),
                                ),
                              );
                            } else {
                              Navigator.pop(context);
                            }
                          },
                          onEdit: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => EditChildProfileScreen(
                                child: child,
                                state: provider,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
        );
      },
    );
  }
}

class _ChildCard extends StatelessWidget {
  const _ChildCard({
    required this.child,
    required this.isSelected,
    required this.onSelect,
    required this.onEdit,
  });

  final ChildProfile child;
  final bool isSelected;
  final VoidCallback onSelect;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final months = AgeUtils.calculateAgeInMonths(child.dateOfBirth);
    final band = AgeUtils.localizedAgeBand(
      months,
      isUrdu: NurtureLanguage.isUrdu,
    );

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: isSelected ? AppTheme.mintSurface : Colors.white,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onSelect,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              ChildAvatar(
                radius: 28,
                avatarId: child.avatarId,
                backgroundColor: AppTheme.primaryTeal.withValues(alpha: 0.14),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            child.childName,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                            ),
                          ),
                        ),
                        if (isSelected) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.primaryTeal,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              NurtureLanguage.t('Active', 'فعال'),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${AgeUtils.localizedAgeLabel(child.dateOfBirth, isUrdu: NurtureLanguage.isUrdu)} • $band',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    if (child.isPendingSync)
                      Text(
                        NurtureLanguage.t(
                          'Pending cloud sync',
                          'کلاؤڈ سنک باقی ہے',
                        ),
                        style: const TextStyle(
                          color: AppTheme.moderateColor,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: NurtureLanguage.t(
                  'Edit child profile',
                  'بچے کا پروفائل تبدیل کریں',
                ),
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined, color: AppTheme.deepTeal),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

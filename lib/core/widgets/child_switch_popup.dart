import 'package:flutter/material.dart';

import '../localization/app_strings.dart';
import '../theme/app_theme.dart';
import '../utils/age_utils.dart';
import '../../models/child_profile.dart';
import 'child_avatar.dart';

/// Result of the Switch Child selector.
enum ChildSwitchAction { select, addAnother }

/// A single row inside the Switch Child dropdown.
class ChildSwitchChoice {
  const ChildSwitchChoice({required this.child, required this.isSelected});

  final ChildProfile child;
  final bool isSelected;
}

/// Builds the rows for the "Switch Child" dropdown.
///
/// Children must come from the backend-scoped list ([AppStateProvider.children]);
/// this helper only formats and orders them so no child is ever fabricated.
List<ChildSwitchChoice> buildChildSwitchChoices(
  List<ChildProfile> children, {
  required String activeChildId,
}) {
  final ordered = List<ChildProfile>.from(children)
    ..sort((a, b) {
      final aActive = a.id == activeChildId ? 0 : 1;
      final bActive = b.id == activeChildId ? 0 : 1;
      if (aActive != bActive) return aActive.compareTo(bActive);
      return a.childName.toLowerCase().compareTo(b.childName.toLowerCase());
    });
  return [
    for (final child in ordered)
      ChildSwitchChoice(child: child, isSelected: child.id == activeChildId),
  ];
}

/// The dropdown popup for switching the active child.
///
/// Renders every child registered for the authenticated parent, marks the
/// current selection with a teal checkmark and offers "Add Another Child".
/// It never signs out or switches parent accounts.
class ChildSwitchPopup extends StatelessWidget {
  const ChildSwitchPopup({
    super.key,
    required this.children,
    required this.activeChildId,
    required this.onSelect,
    required this.onAddAnother,
  });

  final List<ChildProfile> children;
  final String activeChildId;
  final ValueChanged<ChildProfile> onSelect;
  final VoidCallback onAddAnother;

  @override
  Widget build(BuildContext context) {
    final choices = buildChildSwitchChoices(
      children,
      activeChildId: activeChildId,
    );
    final theme = Theme.of(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final choice in choices)
          _ChoiceRow(choice: choice, onTap: () => onSelect(choice.child)),
        const Divider(height: 1, thickness: 1),
        ListTile(
          visualDensity: VisualDensity.compact,
          contentPadding: const EdgeInsetsDirectional.only(start: 16, end: 16),
          leading: CircleAvatar(
            radius: 17,
            backgroundColor: AppTheme.primaryTeal.withValues(alpha: 0.12),
            child: const Icon(
              Icons.add_rounded,
              color: AppTheme.primaryTeal,
              size: 20,
            ),
          ),
          title: Text(
            NurtureLanguage.t('Add Another Child', 'ایک اور بچہ شامل کریں'),
            style: const TextStyle(
              color: AppTheme.primaryTeal,
              fontWeight: FontWeight.w700,
            ),
          ),
          trailing: const Icon(
            Icons.chevron_right_rounded,
            color: AppTheme.primaryTeal,
          ),
          onTap: onAddAnother,
        ),
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Text(
              NurtureLanguage.t(
                'Only this parent’s children are shown.',
                'اس والد کے بچے ہی دکھائی دیے جاتے ہیں۔',
              ),
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppTheme.textMuted,
                fontSize: 11,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({required this.choice, required this.onTap});

  final ChildSwitchChoice choice;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selected = choice.isSelected;
    return Material(
      color: selected
          ? AppTheme.primaryTeal.withValues(alpha: 0.08)
          : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              ChildAvatar(
                avatarId: choice.child.avatarId,
                radius: 20,
                backgroundColor: AppTheme.primaryTeal.withValues(alpha: 0.14),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      choice.child.childName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: selected
                            ? FontWeight.w800
                            : FontWeight.w600,
                        color: selected ? AppTheme.deepTeal : null,
                      ),
                    ),
                    Text(
                      _subtitle(choice.child),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppTheme.textMuted,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              if (selected)
                const Icon(
                  Icons.check_rounded,
                  color: AppTheme.primaryTeal,
                  size: 22,
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _subtitle(ChildProfile child) {
    final age = AgeUtils.formatAgeLabel(child.dateOfBirth);
    return '${child.gender == 'female' ? 'F' : 'M'} • $age';
  }
}

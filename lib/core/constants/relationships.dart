import '../localization/app_strings.dart';

/// Caregiver relationship options. These are profile information only — they
/// do not change authorization or account roles.
class CaregiverRelationshipOption {
  const CaregiverRelationshipOption(this.value, this.english, this.urdu);

  final String value;
  final String english;
  final String urdu;

  String label() => NurtureLanguage.t(english, urdu);
}

class CaregiverRelationships {
  CaregiverRelationships._();

  static const String otherCaregiverValue = 'other_caregiver';

  static const List<CaregiverRelationshipOption> options = [
    CaregiverRelationshipOption('father', 'Father', 'والد'),
    CaregiverRelationshipOption('mother', 'Mother', 'والدہ'),
    CaregiverRelationshipOption('guardian', 'Guardian', 'سرپرست'),
    CaregiverRelationshipOption('grandfather', 'Grandfather', 'دادا / نانا'),
    CaregiverRelationshipOption('grandmother', 'Grandmother', 'دادی / نانی'),
    CaregiverRelationshipOption(
      otherCaregiverValue,
      'Other caregiver',
      'دیگر نگہداشت کرنے والا',
    ),
  ];

  /// Value used when a legacy row (or the parent profile) has no relationship.
  static const String unspecifiedValue = 'parent';

  static bool isValid(String value) =>
      value == unspecifiedValue ||
      options.any((option) => option.value == value);

  static String labelFor(String value, {String? other}) {
    if (value == otherCaregiverValue && (other ?? '').trim().isNotEmpty) {
      return other!.trim();
    }
    for (final option in options) {
      if (option.value == value) return option.label();
    }
    return NurtureLanguage.t('Not specified', 'غیر متعین');
  }
}

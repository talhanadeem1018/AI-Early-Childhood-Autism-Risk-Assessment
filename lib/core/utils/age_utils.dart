/// Exact calendar age of a child, derived from the date of birth.
///
/// The date of birth is the permanent source of truth; this value is always
/// recalculated and never stored.
class ChildAge {
  const ChildAge({
    required this.years,
    required this.months,
    required this.days,
    required this.totalMonths,
  });

  /// Completed calendar years.
  final int years;

  /// Calendar months completed after the last full year (0-11).
  final int months;

  /// Remaining calendar days after the last completed month (0-30).
  final int days;

  /// Total completed calendar months since birth.
  final int totalMonths;

  int get totalDays =>
      years * 365 + months * 30 + days; // display-only approximation
}

class AgeUtils {
  AgeUtils._();

  static int calculateAgeInMonths(DateTime dateOfBirth, {DateTime? now}) {
    final ref = now ?? DateTime.now();
    var months =
        (ref.year - dateOfBirth.year) * 12 + ref.month - dateOfBirth.month;
    if (ref.day < dateOfBirth.day) {
      months--;
    }
    return months;
  }

  /// Calendar-correct breakdown using real month lengths (not days / 30).
  ///
  /// Example: born 2021-01-31, today 2021-03-01 -> 0 years, 1 month, 1 day.
  static ChildAge breakdown(DateTime dateOfBirth, {DateTime? now}) {
    final ref = now ?? DateTime.now();
    final totalMonths = calculateAgeInMonths(dateOfBirth, now: ref);
    if (totalMonths <= 0) {
      return ChildAge(
        years: 0,
        months: 0,
        days: ref.isAfter(dateOfBirth) ? ref.difference(dateOfBirth).inDays : 0,
        totalMonths: totalMonths < 0 ? 0 : totalMonths,
      );
    }

    // Anchor date of the last completed calendar month, clamped so a 31st
    // birthday does not overflow a shorter month.
    final anchor = _addMonthsClamped(dateOfBirth, totalMonths);
    final days = ref.difference(anchor).inDays;

    return ChildAge(
      years: totalMonths ~/ 12,
      months: totalMonths % 12,
      days: days < 0 ? 0 : days,
      totalMonths: totalMonths,
    );
  }

  static DateTime _addMonthsClamped(DateTime date, int months) {
    final target = DateTime(date.year, date.month + months, 1);
    final lastDay = DateTime(target.year, target.month + 1, 0).day;
    final day = date.day > lastDay ? lastDay : date.day;
    return DateTime(target.year, target.month, day);
  }

  /// Localized, human-readable breakdown for the dashboard.
  static String formatAgeBreakdown(
    DateTime dateOfBirth, {
    DateTime? now,
    bool isUrdu = false,
  }) {
    final age = breakdown(dateOfBirth, now: now);
    if (isUrdu) {
      return '${age.years} سال ${age.months} ماہ ${age.days} دن';
    }
    final yearPart = age.years == 1 ? '1 year' : '${age.years} years';
    final monthPart = age.months == 1 ? '1 month' : '${age.months} months';
    final dayPart = age.days == 1 ? '1 day' : '${age.days} days';
    return '$yearPart $monthPart $dayPart';
  }

  static String formatAgeLabel(DateTime dateOfBirth, {DateTime? now}) {
    final months = calculateAgeInMonths(dateOfBirth, now: now).clamp(0, 120);
    if (months < 12) {
      return '$months month${months == 1 ? '' : 's'} old';
    }
    final years = months ~/ 12;
    final rem = months % 12;
    if (rem == 0) {
      return '$years year${years == 1 ? '' : 's'} old';
    }
    return '$years y, $rem m old';
  }

  static String localizedAgeLabel(
    DateTime dateOfBirth, {
    bool isUrdu = false,
    DateTime? now,
  }) {
    if (!isUrdu) {
      return formatAgeLabel(dateOfBirth, now: now);
    }

    final months = calculateAgeInMonths(dateOfBirth, now: now).clamp(0, 120);

    if (months < 12) {
      return '$months ماہ';
    }

    final years = months ~/ 12;
    final remaining = months % 12;

    return remaining == 0 ? '$years سال' : '$years سال $remaining ماہ';
  }

  static String localizedAgeBand(int months, {bool isUrdu = false}) {
    final band = ageBandForMonths(months);
    return isUrdu ? band.replaceAll('months', 'ماہ') : band;
  }

  static String ageBandForMonths(int months) {
    if (months <= 5) return '0-5 months';
    if (months <= 11) return '6-11 months';
    if (months <= 23) return '12-23 months';
    if (months <= 35) return '24-35 months';
    return '36-60 months';
  }

  /// Normalises the backend's assessment age group (`36_60_months`,
  /// `36-60 months`, `36_60`) into the same label used by the dashboard.
  static String normalizeAgeGroup(String? raw) {
    final value = (raw ?? '').trim();
    if (value.isEmpty) return '';
    final numbers = RegExp(r'\d+')
        .allMatches(value)
        .map((m) => int.tryParse(m.group(0)!))
        .whereType<int>()
        .toList();
    if (numbers.length < 2) return value;
    final min = numbers[0];
    final max = numbers[1];
    if (min <= 5 && max == 5) return '0-5 months';
    if (min == 6 && max == 11) return '6-11 months';
    if (min == 12 && max == 23) return '12-23 months';
    if (min == 24 && max == 35) return '24-35 months';
    if (min == 36 && max >= 60) return '36-60 months';
    return '$min-$max months';
  }

  /// True when the child's current age group differs from the age group of
  /// their latest saved assessment, i.e. a new age-appropriate assessment is
  /// available. Historical records and their recorded ages are untouched.
  static bool needsNewAssessment({
    required DateTime dateOfBirth,
    required String? lastAssessmentAgeGroup,
    DateTime? now,
  }) {
    final recorded = normalizeAgeGroup(lastAssessmentAgeGroup);
    if (recorded.isEmpty) return false;
    final currentMonths = calculateAgeInMonths(dateOfBirth, now: now);
    if (currentMonths < 0 || currentMonths > 60) return false;
    final current = ageBandForMonths(currentMonths);
    return current != recorded;
  }

  static DateTime subtractMonths(DateTime reference, int months) {
    final target = DateTime(reference.year, reference.month - months, 1);
    final lastDay = DateTime(target.year, target.month + 1, 0).day;
    final day = reference.day > lastDay ? lastDay : reference.day;
    return DateTime(target.year, target.month, day);
  }
}

/// Turns a saved name or an email username into a readable display name.
///
/// Saved names always win; the fallback only fills the gap when the parent has
/// not corrected their name. The fallback must never include the email domain,
/// numeric suffixes or punctuation: `talhanadeem1018@gmail.com` -> `Talhanadeem`.
class DisplayNameFormatter {
  DisplayNameFormatter._();

  // Non-letter/non-digit characters are separators/punctuation. Digits are
  // stripped separately because they are numeric suffixes.
  static final _junk = RegExp(r"[^\p{L}\p{N} ._'\-]", unicode: true);
  static final _digitsAndJunk = RegExp(r"[\d.]+");
  static final _separators = RegExp(r"[\s_\-'\.]+");
  static final _repeatedSeparator = RegExp(r"\s+");

  /// Reads a name from any of the plausible server/mobile field names.
  static String fromProfile(Map<String, dynamic> json) {
    for (final key in const [
      'full_name',
      'fullName',
      'name',
      'display_name',
      'displayName',
      'username',
    ]) {
      final raw = json[key];
      if (raw is String && raw.trim().isNotEmpty) return raw.trim();
    }
    return '';
  }

  /// Returns the original saved name when present and non-blank.
  static String saved(String? raw) => (raw ?? '').trim();

  /// Builds the primary heading: the saved name, or an email-derived fallback.
  static String parentHeading({
    required String savedFullName,
    required String? email,
  }) {
    final savedName = saved(savedFullName);
    if (savedName.isNotEmpty) return savedName;
    return fallbackFromEmail(email);
  }

  /// Derives a readable name from an email username.
  ///
  /// Rules:
  ///  * the domain is dropped entirely;
  ///  * digits (`1018`) and punctuation are stripped;
  ///  * `_`, `.` and `-` splits separate words;
  ///  * every word is capitalized.
  ///
  /// A single run of letters is kept as one word: `talhanadeem` is a
  /// concatenated first+last name and there is no reliable way to split it
  /// without a dictionary. A server-provided full name always takes priority.
  static String fallbackFromEmail(String? email) {
    final clean = (email ?? '').trim();
    if (clean.isEmpty) return 'Parent Account';

    final username = clean.split('@').first;
    final expanded = _collapse(username);
    if (expanded.isEmpty) return 'Parent Account';

    final words = _splitCamelCase(expanded).split(_separators)
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .map(capitalize)
        .toList();
    if (words.isEmpty) return 'Parent Account';

    return _limitLength(words.join(' '));
  }

  static String _collapse(String username) {
    final withoutDomain = username.split(RegExp(r'@\S*$')).first;
    // Digits inside the username are numeric suffixes (the trailing 1018 in
    // `talhanadeem1018`), not meaningful characters; drop them before the
    // separator pass so they do not fragment the name.
    final cleaned = withoutDomain
        .replaceAll(_digitsAndJunk, ' ')
        .replaceAll(_junk, ' ')
        .replaceAll(_repeatedSeparator, ' ')
        .trim();
    return cleaned;
  }

  static final _camelBoundary = RegExp(
    r"(?<=\p{Ll})(?=\p{Lu})|(?<=\p{Lu})(?=\p{Lu}\p{Ll})",
    unicode: true,
  );

  /// Splits `talhaNadeem` into `talha Nadeem` without touching
  /// all-lowercase usernames (which stay a single token).
  static String _splitCamelCase(String value) {
    final hasUpper = value.contains(RegExp(r'\p{Lu}', unicode: true));
    if (!hasUpper) return value;
    return value.replaceAll(_camelBoundary, ' ');
  }

  static String capitalize(String word) {
    if (word.isEmpty) return word;
    if (word.length == 1) return word.toUpperCase();
    return word[0].toUpperCase() + word.substring(1).toLowerCase();
  }

  /// Keeps the heading readable on narrow phones.
  static String _limitLength(
    String name, {
    int maxWords = 4,
    int maxLength = 40,
  }) {
    final words = name.split(' ').where((w) => w.isNotEmpty).toList();
    final trimmed = words.length > maxWords
        ? words.take(maxWords).join(' ')
        : name;
    return trimmed.length > maxLength
        ? trimmed.substring(0, maxLength).trimRight()
        : trimmed;
  }
}

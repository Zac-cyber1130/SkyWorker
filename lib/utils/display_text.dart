/// Removes redundant airline prefixes and duplicated code labels from roster
/// titles when the code badge is already rendered beside the title.
String compactRosterTitle({
  required String title,
  required String code,
  String airline = '',
}) {
  var result = title.trim();
  if (result.isEmpty) return result;

  final trimmedAirline = airline.trim();
  if (trimmedAirline.isNotEmpty && result.startsWith(trimmedAirline)) {
    final stripped = result.substring(trimmedAirline.length).trim();
    if (stripped.isNotEmpty) result = stripped;
  }

  final normCode = code.trim().toUpperCase().replaceAll(' ', '');
  if (normCode.isNotEmpty) {
    // Strip trailing "(CODE)" / "（CODE）" duplicated from the badge,
    // e.g. "休假 (DO)" -> "休假".
    final parenCode = RegExp(
      r'\s*[（(]\s*' + RegExp.escape(normCode) + r'\s*[)）]\s*$',
      caseSensitive: false,
    );
    final withoutParen = result.replaceFirst(parenCode, '').trim();
    if (withoutParen.isNotEmpty) result = withoutParen;

    // Strip leading duplicated flight/duty code with optional space between
    // letters and digits, e.g. "JX 800 (TPE → NRT)" -> "(TPE → NRT)".
    final spacedPattern = normCode.replaceFirstMapped(
      RegExp(r'^([A-Z]+)(\d+)$'),
      (m) => '${RegExp.escape(m.group(1)!)}\\s*${RegExp.escape(m.group(2)!)}',
    );
    final leadingCode = RegExp(
      '^$spacedPattern(?:\\s+|(?=[(（]))',
      caseSensitive: false,
    );
    final withoutLeading = result.replaceFirst(leadingCode, '').trim();
    if (withoutLeading.isNotEmpty) result = withoutLeading;
  }

  // Unwrap redundant outer parentheses, e.g. "(TPE → NRT)" -> "TPE → NRT".
  if (result.length >= 2 &&
      ((result.startsWith('(') && result.endsWith(')')) ||
          (result.startsWith('（') && result.endsWith('）')))) {
    final inner = result.substring(1, result.length - 1).trim();
    if (inner.isNotEmpty) result = inner;
  }

  return result;
}

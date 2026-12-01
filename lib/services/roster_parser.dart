import '../models/flight_code.dart';
import '../models/ocr_roster_entry.dart';

/// Parses raw OCR text from a monthly flight roster screenshot into structured
/// [OcrRosterEntry] items matched against the local [FlightCode] database.
class RosterParser {
  // Matches dates like 2026/12/01, 2026-12-01, 12/01, 12-01, 12月1日
  static final RegExp _datePattern = RegExp(
    r'(?:(\d{4})[/\-.])?(\d{1,2})[/\-.月](\d{1,2})日?',
  );

  // Matches flight numbers (e.g., JX800, JX002|LAX, JX 800, BR198) or duty codes (OFF, DO, AIC, SH06, SBY, REST, TRN)
  static final RegExp _codePattern = RegExp(
    r'\b([A-Z]{2}\s?\d{2,4}(?:\|[A-Z]{3})?|OFF|DO|AIC|SH\d{2}|SBY|REST|TRN|AL|SL|RDO|STBY)\b',
    caseSensitive: false,
  );

  /// Parses raw text into [OcrRosterEntry] rows and matches them against [codeLookup].
  static List<OcrRosterEntry> parse({
    required String rawText,
    required Map<String, FlightCode> codeLookup,
    int? fallbackYear,
  }) {
    final year = fallbackYear ?? DateTime.now().year;
    final lines = rawText
        .split(RegExp(r'[\r\n]+'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();

    final results = <OcrRosterEntry>[];
    DateTime? pendingDate;
    var index = 0;

    for (final line in lines) {
      final dateMatch = _datePattern.firstMatch(line);
      DateTime? lineDate;

      if (dateMatch != null) {
        final parsedYear = dateMatch.group(1) != null
            ? int.tryParse(dateMatch.group(1)!) ?? year
            : year;
        final month = int.tryParse(dateMatch.group(2) ?? '');
        final day = int.tryParse(dateMatch.group(3) ?? '');

        if (month != null &&
            day != null &&
            month >= 1 &&
            month <= 12 &&
            day >= 1 &&
            day <= 31) {
          lineDate = DateTime(parsedYear, month, day);
          pendingDate = lineDate;
        }
      }

      // Remove date substring before searching for flight/duty codes on the same line
      final remainingText = dateMatch != null
          ? line.replaceFirst(dateMatch.group(0)!, ' ')
          : line;

      final codeMatches = _codePattern.allMatches(remainingText).toList();
      final effectiveDate = lineDate ?? pendingDate;

      if (effectiveDate != null && codeMatches.isNotEmpty) {
        for (final match in codeMatches) {
          final normalizedCode = match
              .group(1)!
              .split('|')
              .first
              .replaceAll(RegExp(r'\s+'), '')
              .toUpperCase();

          final matched = codeLookup[normalizedCode];
          results.add(
            OcrRosterEntry(
              id: 'ocr_${index++}_${effectiveDate.millisecondsSinceEpoch}_$normalizedCode',
              date: effectiveDate,
              rawCode: normalizedCode,
              matchedCode: matched,
              selected: matched != null,
            ),
          );
        }
        // Reset pendingDate only if we consumed a date from a previous line
        if (lineDate == null) {
          pendingDate = null;
        }
      }
    }

    results.sort((a, b) => a.date.compareTo(b.date));
    return results;
  }

  /// Re-evaluates existing [entries] against an updated [codeLookup] map.
  static List<OcrRosterEntry> rematch(
    List<OcrRosterEntry> entries,
    Map<String, FlightCode> codeLookup,
  ) {
    return entries.map((entry) {
      final normalized = entry.rawCode.trim().toUpperCase();
      final matched = codeLookup[normalized];
      return entry.copyWith(
        rawCode: normalized,
        matchedCode: matched,
        clearMatchedCode: matched == null,
      );
    }).toList();
  }
}

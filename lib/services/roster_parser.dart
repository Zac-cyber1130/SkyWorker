import '../models/calendar_event.dart';
import '../models/flight_code.dart';
import '../models/ocr_roster_entry.dart';

/// Parses raw OCR text from a monthly flight roster screenshot into structured
/// [OcrRosterEntry] items matched against the local [FlightCode] database, and
/// expands round-trip flight pairings (including multi-day, cross-week, and
/// cross-month consecutive spans).
class RosterParser {
  // Matches dates like 2026/12/01, 2026-12-01, 12/01, 12-01, 12月1日
  static final RegExp _datePattern = RegExp(
    r'(?:(\d{4})[/\-.])?(\d{1,2})[/\-.月](\d{1,2})日?',
  );

  // Matches flight numbers (e.g., JX800, JX002|LAX, JX 800, BR198) or general
  // duty/training codes including compound '+' and parenthesized variants
  // (e.g., OFF, DO, HDO, ANL, ICT, ICRT+AIC, AIC, AIC(A), CCD, MTM, PT4, PT5, SH06, SH08).
  static final RegExp _codePattern = RegExp(
    r'(?<![A-Z0-9])([A-Z]{2}\s?\d{2,4}(?:\|[A-Z]{3})?|[A-Z]{2,6}\d{0,2}(?:\+[A-Z]{2,6}\d{0,2})?(?:\([A-Z0-9]{1,3}\))?)(?![A-Z0-9(+])',
    caseSensitive: false,
  );

  static final RegExp _parenVariantPattern =
      RegExp(r'^([A-Z0-9]+)\(([A-Z0-9]{1,3})\)$');

  /// Common non-duty English words that can appear in raw unstructured OCR text
  /// (headers, weekday labels, month names, UI buttons).
  static const Set<String> _ignoredNoiseTokens = {
    'SUN', 'MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT',
    'JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN',
    'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC',
    'AM', 'PM', 'UTC', 'LT', 'HR', 'HRS', 'MIN', 'MINS',
    'BLOCK', 'CREDIT', 'HOURS', 'ROSTER', 'TODAY', 'NEXT',
    'PREV', 'PREVIOUS', 'STARLUX', 'TOTAL', 'MONTH', 'DATE',
  };

  /// Looks up [normalizedCode] in [codeLookup], falling back to:
  /// 1. Parenthesized base code (`AIC(A)` -> `AIC`, preserving `AIC(A)`)
  /// 2. Compound `+` duty codes (`ICRT+AIC` -> combines matched parts while preserving `ICRT+AIC`)
  static FlightCode? lookupFlightCode(
    String normalizedCode,
    Map<String, FlightCode> codeLookup,
  ) {
    final upper = normalizedCode.trim().toUpperCase();
    if (upper.isEmpty) return null;
    final exact = codeLookup[upper];
    if (exact != null) return exact;

    if (upper.contains('+')) {
      final parts = upper.split('+').where((p) => p.isNotEmpty).toList();
      final matchedParts = <FlightCode>[];
      for (final part in parts) {
        final found = lookupFlightCode(part, codeLookup);
        if (found != null) matchedParts.add(found);
      }
      if (matchedParts.isNotEmpty) {
        final primary = matchedParts.first;
        return primary.copyWith(
          code: upper,
          title: '複合地面勤務 ($upper)',
        );
      }
    }

    final parenMatch = _parenVariantPattern.firstMatch(upper);
    if (parenMatch != null) {
      final base = parenMatch.group(1)!;
      final baseCode = codeLookup[base];
      if (baseCode != null) {
        final updatedTitle = baseCode.title.contains('($base)')
            ? baseCode.title.replaceFirst('($base)', '($upper)')
            : '${baseCode.title} ($upper)';
        return baseCode.copyWith(
          code: upper,
          title: updatedTitle,
        );
      }
    }
    return null;
  }

  /// Parses raw text into [OcrRosterEntry] rows and matches them against [codeLookup].
  ///
  /// When [expandRoundTrips] is true, consecutive same-flight entries (including
  /// cross-week / cross-month / cross-year spans) and flights with a configured
  /// `returnCode` are expanded into full round-trip pairings with `pairingId`,
  /// `pairingStartDate`, `pairingEndDate`, and intermediate `LAYOVER` days.
  static List<OcrRosterEntry> parse({
    required String rawText,
    required Map<String, FlightCode> codeLookup,
    int? fallbackYear,
    bool expandRoundTrips = false,
  }) {
    var activeYear = fallbackYear ?? DateTime.now().year;
    int? lastParsedMonth;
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
        final explicitYear = dateMatch.group(1) != null
            ? int.tryParse(dateMatch.group(1)!)
            : null;
        final month = int.tryParse(dateMatch.group(2) ?? '');
        final day = int.tryParse(dateMatch.group(3) ?? '');

        if (month != null &&
            day != null &&
            month >= 1 &&
            month <= 12 &&
            day >= 1 &&
            day <= 31) {
          if (explicitYear != null) {
            activeYear = explicitYear;
          } else if (lastParsedMonth == 12 && month == 1) {
            activeYear += 1;
          }
          lastParsedMonth = month;
          lineDate = DateTime(activeYear, month, day);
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
        var addedAny = false;
        for (final match in codeMatches) {
          final normalizedCode = match
              .group(1)!
              .split('|')
              .first
              .replaceAll(RegExp(r'\s+'), '')
              .toUpperCase();
          if (normalizedCode.isEmpty ||
              _ignoredNoiseTokens.contains(normalizedCode)) {
            continue;
          }

          final matched = lookupFlightCode(normalizedCode, codeLookup);
          results.add(
            OcrRosterEntry(
              id: 'ocr_${index++}_${effectiveDate.millisecondsSinceEpoch}_$normalizedCode',
              date: effectiveDate,
              rawCode: normalizedCode,
              matchedCode: matched,
              selected: matched != null,
            ),
          );
          addedAny = true;
        }
        // Reset pendingDate only if we consumed a date from a previous line
        if (lineDate == null && addedAny) {
          pendingDate = null;
        }
      }
    }

    results.sort((a, b) => a.date.compareTo(b.date));
    if (!expandRoundTrips) {
      return results;
    }
    return RosterParser.expandRoundTrips(results, codeLookup);
  }

  /// Expands raw OCR entries into full round-trip pairings:
  /// - Consecutive identical flight codes across adjacent calendar days
  ///   (including cross-week, cross-month, and cross-year boundaries) are merged
  ///   into a single multi-day pairing span:
  ///   - 2-day span -> Day 1 Outbound, Day 2 Return
  ///   - 3+ day span -> Day 1 Outbound, Middle days LAYOVER, Last day Return
  /// - Explicit outbound + matching return code on the same day or within 1–4
  ///   days (without duplicating return legs) are linked under the same
  ///   `pairingId`, filling any empty intermediate days with `LAYOVER`.
  /// - Single-day flight with a known `returnCode` -> Outbound + Return on the
  ///   same day sharing the same `pairingId`.
  static List<OcrRosterEntry> expandRoundTrips(
    List<OcrRosterEntry> rawEntries,
    Map<String, FlightCode> codeLookup,
  ) {
    if (rawEntries.isEmpty) return const [];

    final sorted = List<OcrRosterEntry>.from(rawEntries)
      ..sort((a, b) => a.date.compareTo(b.date));
    final expanded = <OcrRosterEntry>[];
    var seq = 0;
    var idx = 0;

    while (idx < sorted.length) {
      final item = sorted[idx];
      final baseCode = item.rawCode.trim().toUpperCase();
      final outbound = item.matchedCode ?? codeLookup[baseCode];
      final retCodeKey = outbound?.normalizedReturnCode ?? '';
      final retFlight =
          retCodeKey.isNotEmpty ? codeLookup[retCodeKey] : null;

      // 1. Merge consecutive calendar days with the same flight code
      // (supports cross-week, cross-month, and cross-year adjacent dates).
      final block = <OcrRosterEntry>[item];
      var lookAhead = idx + 1;
      while (lookAhead < sorted.length) {
        final next = sorted[lookAhead];
        final nextCode = next.rawCode.trim().toUpperCase();
        if (nextCode == baseCode &&
            _calendarDayDiff(block.last.date, next.date) == 1) {
          block.add(next);
          lookAhead++;
        } else {
          break;
        }
      }

      if (outbound != null && retFlight != null) {
        // 2. Multi-day repeated-code block (e.g., 3 consecutive days of JX032)
        if (block.length >= 2) {
          final span = block.length;
          final startDate = CalendarEvent.formatDateKey(block.first.date);
          final endDate = CalendarEvent.formatDateKey(block.last.date);
          final pairingId = 'pair_${startDate}_${outbound.normalizedCode}';

          for (var b = 0; b < span; b++) {
            final cur = block[b];
            if (b == 0) {
              expanded.add(
                OcrRosterEntry(
                  id: 'exp_${seq++}_${cur.date.millisecondsSinceEpoch}_${outbound.normalizedCode}',
                  date: cur.date,
                  rawCode: outbound.normalizedCode,
                  matchedCode: outbound,
                  selected: cur.selected,
                  pairingId: pairingId,
                  pairingStartDate: startDate,
                  pairingEndDate: endDate,
                  legTag: '跨 $span 日 · 第 1 天出發',
                ),
              );
            } else if (b == span - 1) {
              expanded.add(
                OcrRosterEntry(
                  id: 'exp_${seq++}_${cur.date.millisecondsSinceEpoch}_${retFlight.normalizedCode}',
                  date: cur.date,
                  rawCode: retFlight.normalizedCode,
                  matchedCode: retFlight,
                  selected: cur.selected,
                  pairingId: pairingId,
                  pairingStartDate: startDate,
                  pairingEndDate: endDate,
                  legTag: '跨 $span 日 · 第 $span 天返台',
                ),
              );
            } else {
              final layoverCode = _buildLayoverCode(outbound, retFlight);
              expanded.add(
                OcrRosterEntry(
                  id: 'exp_${seq++}_${cur.date.millisecondsSinceEpoch}_LAYOVER',
                  date: cur.date,
                  rawCode: 'LAYOVER',
                  matchedCode: layoverCode,
                  selected: cur.selected,
                  pairingId: pairingId,
                  pairingStartDate: startDate,
                  pairingEndDate: endDate,
                  legTag: '跨 $span 日 · 第 ${b + 1} 天外站停留',
                ),
              );
            }
          }
          idx += block.length;
          continue;
        }

        // 3. Explicit outbound + matching return code (same day or 1..4 days apart)
        if (idx + 1 < sorted.length) {
          final next = sorted[idx + 1];
          final nextCode = next.rawCode.trim().toUpperCase();
          final dayGap = _calendarDayDiff(item.date, next.date);
          if (nextCode == retFlight.normalizedCode &&
              dayGap >= 0 &&
              dayGap <= 4) {
            final startDate = CalendarEvent.formatDateKey(item.date);
            final endDate = CalendarEvent.formatDateKey(next.date);
            final pairingId = 'pair_${startDate}_${outbound.normalizedCode}';
            final span = dayGap + 1;

            expanded.add(
              OcrRosterEntry(
                id: 'exp_${seq++}_${item.date.millisecondsSinceEpoch}_${outbound.normalizedCode}',
                date: item.date,
                rawCode: outbound.normalizedCode,
                matchedCode: outbound,
                selected: item.selected,
                pairingId: pairingId,
                pairingStartDate: startDate,
                pairingEndDate: endDate,
                legTag: span == 1 ? '當日來回 · 去程' : '跨 $span 日 · 第 1 天出發',
              ),
            );

            // Fill any intermediate days between outbound and explicit return with LAYOVER
            for (var d = 1; d < dayGap; d++) {
              final midDate = DateTime(
                item.date.year,
                item.date.month,
                item.date.day + d,
              );
              final layoverCode = _buildLayoverCode(outbound, retFlight);
              expanded.add(
                OcrRosterEntry(
                  id: 'exp_${seq++}_${midDate.millisecondsSinceEpoch}_LAYOVER',
                  date: midDate,
                  rawCode: 'LAYOVER',
                  matchedCode: layoverCode,
                  selected: item.selected && next.selected,
                  pairingId: pairingId,
                  pairingStartDate: startDate,
                  pairingEndDate: endDate,
                  legTag: '跨 $span 日 · 第 ${d + 1} 天外站停留',
                ),
              );
            }

            expanded.add(
              OcrRosterEntry(
                id: 'exp_${seq++}_${next.date.millisecondsSinceEpoch}_${retFlight.normalizedCode}',
                date: next.date,
                rawCode: retFlight.normalizedCode,
                matchedCode: retFlight,
                selected: next.selected,
                pairingId: pairingId,
                pairingStartDate: startDate,
                pairingEndDate: endDate,
                legTag: span == 1 ? '當日來回 · 回程' : '跨 $span 日 · 第 $span 天返台',
              ),
            );
            idx += 2;
            continue;
          }
        }

        // 4. Standalone single-day flight with returnCode -> same-day round trip
        final dateKey = CalendarEvent.formatDateKey(item.date);
        final pairingId = 'pair_${dateKey}_${outbound.normalizedCode}';
        expanded.add(
          OcrRosterEntry(
            id: 'exp_${seq++}_${item.date.millisecondsSinceEpoch}_${outbound.normalizedCode}',
            date: item.date,
            rawCode: outbound.normalizedCode,
            matchedCode: outbound,
            selected: item.selected,
            pairingId: pairingId,
            pairingStartDate: dateKey,
            pairingEndDate: dateKey,
            legTag: '當日來回 · 去程',
          ),
        );
        expanded.add(
          OcrRosterEntry(
            id: 'exp_${seq++}_${item.date.millisecondsSinceEpoch}_${retFlight.normalizedCode}',
            date: item.date,
            rawCode: retFlight.normalizedCode,
            matchedCode: retFlight,
            selected: item.selected,
            pairingId: pairingId,
            pairingStartDate: dateKey,
            pairingEndDate: dateKey,
            legTag: '當日來回 · 回程',
          ),
        );
        idx += 1;
        continue;
      }

      // Non-round-trip or unknown codes: keep as-is
      for (final cur in block) {
        expanded.add(cur);
      }
      idx += block.length;
    }

    return expanded;
  }

  static int _calendarDayDiff(DateTime a, DateTime b) {
    final aUtc = DateTime.utc(a.year, a.month, a.day);
    final bUtc = DateTime.utc(b.year, b.month, b.day);
    return bUtc.difference(aUtc).inDays;
  }

  static FlightCode _buildLayoverCode(
    FlightCode outbound,
    FlightCode returnFlight,
  ) {
    final dest = outbound.destination.trim().isNotEmpty
        ? outbound.destination.trim().toUpperCase()
        : '外站';
    return FlightCode(
      code: 'LAYOVER',
      airline: outbound.airline.isNotEmpty ? outbound.airline : '星宇航空',
      title: '外站停留 ($dest)',
      origin: dest,
      destination: dest,
      isAllDay: true,
      notes:
          '${outbound.normalizedCode} / ${returnFlight.normalizedCode} 外站過夜停留',
    );
  }

  /// Re-evaluates existing [entries] against an updated [codeLookup] map.
  static List<OcrRosterEntry> rematch(
    List<OcrRosterEntry> entries,
    Map<String, FlightCode> codeLookup,
  ) {
    return entries.map((entry) {
      final normalized = entry.rawCode.trim().toUpperCase();
      if (normalized == 'LAYOVER' && entry.matchedCode != null) {
        return entry;
      }
      final matched = lookupFlightCode(normalized, codeLookup);
      return entry.copyWith(
        rawCode: normalized,
        matchedCode: matched,
        clearMatchedCode: matched == null,
      );
    }).toList();
  }
}

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Rect;

import '../models/calendar_event.dart';
import '../models/flight_code.dart';
import 'ocr_recognition_result.dart';

enum _BarColor {
  red,
  blue,
  green,
  tan,
  lightGray,
  darkGray,
}

class _BarBand {
  final int y0;
  final int y1;

  const _BarBand(this.y0, this.y1);

  int get height => y1 - y0 + 1;
  double get centerY => (y0 + y1) / 2.0;
}

class _BarSegment {
  final int colStart;
  final int colEnd;
  final _BarColor color;

  const _BarSegment({
    required this.colStart,
    required this.colEnd,
    required this.color,
  });
}

/// A colored duty/flight bar whose text was missing, low-confidence, or
/// unmatched in Pass 1 — used for selective high-contrast Pass-2 Crop OCR and
/// hybrid Gemini Vision escalation.
class StarluxUncertainCell {
  final List<String> dateKeys;
  final Rect cropRect;
  final String colorName;
  final String currentCode;
  final bool isMissingText;

  const StarluxUncertainCell({
    required this.dateKeys,
    required this.cropRect,
    required this.colorName,
    required this.currentCode,
    required this.isMissingText,
  });
}

class StarluxGridParseResult {
  final String rosterText;
  final List<StarluxUncertainCell> uncertainCells;
  final int detectedYear;
  final int detectedMonth;
  final double gridLeft;
  final double gridRight;

  const StarluxGridParseResult({
    required this.rosterText,
    required this.uncertainCells,
    required this.detectedYear,
    required this.detectedMonth,
    required this.gridLeft,
    required this.gridRight,
  });
}

class StarluxVisualSegment {
  final int colStart;
  final int colEnd;
  final String colorName;

  const StarluxVisualSegment({
    required this.colStart,
    required this.colEnd,
    required this.colorName,
  });

  int get spanDays => colEnd - colStart + 1;
  bool get isMultiDay => colEnd > colStart;
}

class StarluxVisualWeek {
  final int weekIndex;
  final int y0;
  final int y1;
  final List<StarluxVisualSegment> segments;
  final List<({int col, String colorName})> subRowBars;

  const StarluxVisualWeek({
    required this.weekIndex,
    this.y0 = 0,
    this.y1 = 0,
    required this.segments,
    this.subRowBars = const [],
  });
}

/// Pure-pixel structural blueprint of a STARLUX monthly calendar grid.
/// Works identically on Android, iOS, and Web without requiring ML Kit.
class StarluxVisualGrid {
  final List<StarluxVisualWeek> weeks;
  final double gridLeft;
  final double gridRight;

  const StarluxVisualGrid({
    required this.weeks,
    required this.gridLeft,
    required this.gridRight,
  });

  static const List<String> _dayNames = [
    'Sun',
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
  ];

  /// Formats a concise, unambiguous per-week layout hint for Gemini Vision so
  /// the model never misaligns columns or truncates continuous multi-day bars.
  String toPromptBlueprint() {
    final buf = StringBuffer()
      ..writeln(
        'PIXEL-VERIFIED STARLUX GRID STRUCTURE (${weeks.length} rows, columns Sun..Sat):',
      );
    for (var i = 0; i < weeks.length; i++) {
      final week = weeks[i];
      final parts = <String>[];
      for (final seg in week.segments) {
        final cLabel = seg.colorName == 'lightGray' || seg.colorName == 'darkGray'
            ? 'gray'
            : seg.colorName;
        if (seg.isMultiDay) {
          final spanLabel = '${_dayNames[seg.colStart]}-${_dayNames[seg.colEnd]}';
          parts.add(
            '$spanLabel=${cLabel.toUpperCase()}_${seg.spanDays}DAY_CONTINUOUS_BAR',
          );
        } else {
          parts.add('${_dayNames[seg.colStart]}=$cLabel(1d)');
        }
      }
      if (week.subRowBars.isNotEmpty) {
        final subs = week.subRowBars
            .map((s) => '${_dayNames[s.col]}(2nd-row ${s.colorName})')
            .join(', ');
        parts.add('SUB_ROW: [$subs]');
      }
      buf.writeln('- Row ${i + 1}: ${parts.join(', ')}');
    }
    return buf.toString().trim();
  }
}

/// On-device parser for STARLUX monthly calendar roster screenshots.
///
/// Combines horizontal colored duty-bar detection (RGB + HSV) on RGBA pixels
/// with ML Kit bounding boxes, auto horizontal grid bounds, dual-engine month
/// detection, airport-verified database fuzzy correction, second-row sub-duty
/// detection, and selective high-contrast Pass-2 crop preparation.
class StarluxGridParser {
  static const Map<String, int> _monthMap = {
    'JAN': 1,
    '1AN': 1,
    'IAN': 1,
    'FEB': 2,
    'FE8': 2,
    'F3B': 2,
    'MAR': 3,
    'APR': 4,
    '4PR': 4,
    'MAY': 5,
    'JUN': 6,
    'JUL': 7,
    'JU1': 7,
    'JUI': 7,
    '1UL': 7,
    'AUG': 8,
    'AU6': 8,
    '4UG': 8,
    'SEP': 9,
    '5EP': 9,
    'S3P': 9,
    'OCT': 10,
    '0CT': 10,
    'O0T': 10,
    '0C7': 10,
    'OC7': 10,
    'QCT': 10,
    'DCT': 10,
    'NOV': 11,
    'N0V': 11,
    'DEC': 12,
    'D3C': 12,
    '0EC': 12,
  };

  /// Matches `2026.OCT`, `2026.0CT`, `2026OCT`, `2026 - NOV`, etc.
  static final RegExp _yearMonthEn = RegExp(
    r'\b(20\d{2})\s*[.\-/,·•:_\s]*\s*([A-Z01345678]{3})\b',
    caseSensitive: false,
  );

  /// Matches `OCT 2026` or `0CT.2026`.
  static final RegExp _monthYearEn = RegExp(
    r'\b([A-Z01345678]{3})\s*[.\-/,·•:_\s]+\s*(20\d{2})\b',
    caseSensitive: false,
  );

  static final RegExp _yearMonthNum = RegExp(
    r'\b(20\d{2})\s*[.\-/年]\s*(\d{1,2})\b',
  );

  static final RegExp _standaloneYear = RegExp(r'\b(20[2-3]\d)\b');

  static final RegExp _flightCodeRegex = RegExp(
    r'\b([A-Z018]{2}\s?[0-9ODQIlSBZ]{2,4})(?:\s*[|/I1l]\s*([A-Z]{3}))?\b',
    caseSensitive: false,
  );

  static final RegExp _dutyCodeRegex = RegExp(
    r'(?<![A-Z0-9])((?:HDO|DO|OFF|ANL|ICRT|ICT|AIC|CCD|MTM|SH\d{2}|SBY|STBY|REST|TRN|SIM|CBT|GTD|CRM|SEP|OJT|REC|GRD|RDO|AL|SL|VAC|LOA|PT\d)(?:\([A-Z0-9]{1,3}\))?)(?![A-Z0-9(])',
    caseSensitive: false,
  );

  static final RegExp _compoundDutyRegex = RegExp(
    r'(?<![A-Z0-9])([A-Z]{2,6}\d{0,2}\+[A-Z]{2,6}\d{0,2}(?:\([A-Z0-9]{1,3}\))?)(?![A-Z0-9(])',
    caseSensitive: false,
  );

  static final RegExp _flightOnlyRegex = RegExp(r'^[A-Z]{2}\d{2,4}$');
  static const Set<String> _offDayCodes = {'DO', 'HDO', 'OFF', 'REST', 'RDO'};

  /// Extracts a pure-pixel structural blueprint of a STARLUX monthly calendar
  /// grid (bands, column bounds, single/multi-day colored bar segments, and
  /// sub-row secondary bars). Runs in pure Dart with zero ML Kit dependency,
  /// enabling pixel-guided OCR & post-validation on BOTH Mobile and Web.
  static StarluxVisualGrid? extractVisualGrid({
    required Uint8List rgbaBytes,
    required int width,
    required int height,
  }) {
    if (width < 140 || height < 140 || rgbaBytes.length < width * height * 4) {
      return null;
    }

    final bands = _findBarBands(rgbaBytes, width, height);
    if (bands.length < 3) {
      return null;
    }

    final (gridLeft, gridRight) = _detectGridHorizontalBounds(
      rgbaBytes,
      width,
      height,
      bands,
    );
    final gridWidth = gridRight - gridLeft;
    final colW = gridWidth / 7.0;

    final visualWeeks = <StarluxVisualWeek>[];
    for (var i = 0; i < bands.length; i++) {
      final band = bands[i];
      final rawSegments = _segmentBand(
        rgbaBytes,
        width,
        height,
        band,
        gridLeft: gridLeft,
        colW: colW,
      );
      final segments = rawSegments
          .map(
            (s) => StarluxVisualSegment(
              colStart: s.colStart,
              colEnd: s.colEnd,
              colorName: s.color.name,
            ),
          )
          .toList();

      // Detect any colored sub-row bars sitting directly under this week band.
      final subRowBars = <({int col, String colorName})>[];
      final subTop = (band.y1 + 3).clamp(0, height - 1);
      final subBottom = (band.y1 + (band.height * 1.45).round()).clamp(
        subTop,
        height - 1,
      );
      if (subBottom - subTop >= 10) {
        for (var c = 0; c < 7; c++) {
          final xStart =
              (gridLeft + c * colW + colW * 0.12).round().clamp(0, width - 1);
          final xEnd = (gridLeft + (c + 1) * colW - colW * 0.12)
              .round()
              .clamp(xStart, width - 1);
          final counts = <_BarColor, int>{};
          var total = 0;
          final stepX = math.max(1, (xEnd - xStart) ~/ 14);
          final stepY = math.max(1, (subBottom - subTop + 1) ~/ 8);
          for (var y = subTop; y <= subBottom; y += stepY) {
            for (var x = xStart; x <= xEnd; x += stepX) {
              total++;
              final color = _pixelColorAt(rgbaBytes, width, height, x, y);
              if (color != null) {
                counts[color] = (counts[color] ?? 0) + 1;
              }
            }
          }
          if (counts.isNotEmpty && total > 0) {
            final top =
                counts.entries.reduce((a, b) => a.value >= b.value ? a : b);
            if (top.value / total >= 0.35) {
              subRowBars.add((col: c, colorName: top.key.name));
            }
          }
        }
      }

      visualWeeks.add(
        StarluxVisualWeek(
          weekIndex: i,
          y0: band.y0,
          y1: band.y1,
          segments: segments,
          subRowBars: subRowBars,
        ),
      );
    }

    if (visualWeeks.every((w) => w.segments.isEmpty)) {
      return null;
    }

    return StarluxVisualGrid(
      weeks: visualWeeks,
      gridLeft: gridLeft,
      gridRight: gridRight,
    );
  }

  /// Reconciles AI-extracted `(dateKey, code)` items against a pixel-verified
  /// [StarluxVisualGrid] so continuous multi-day colored bars (e.g. a 2-day
  /// continuous red `JX862|SDJ` bar spanning Wed–Thu) are never truncated into
  /// a single day or overwritten by a shifted `DO` on the remaining day(s).
  static List<String> reconcileAiItemsWithVisualGrid({
    required List<({String dateKey, String code})> aiItems,
    required StarluxVisualGrid visualGrid,
    Map<String, FlightCode>? codeLookup,
  }) {
    if (aiItems.isEmpty) return const [];

    // 1. Identify dominant (year, month) from AI items.
    final ymCounts = <(int, int), int>{};
    for (final item in aiItems) {
      final parts = item.dateKey.split('-');
      if (parts.length != 3) continue;
      final y = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      if (y != null && m != null && m >= 1 && m <= 12) {
        ymCounts[(y, m)] = (ymCounts[(y, m)] ?? 0) + 1;
      }
    }
    if (ymCounts.isEmpty) {
      return aiItems.map((e) => '${e.dateKey} ${e.code}').toList();
    }
    final dominantYm =
        ymCounts.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
    final calendarWeeks = buildMonthWeekDates(dominantYm.$1, dominantYm.$2);
    if (calendarWeeks.isEmpty) {
      return aiItems.map((e) => '${e.dateKey} ${e.code}').toList();
    }

    // 2. Align visualGrid.weeks to calendarWeeks (exact when lengths match,
    //    otherwise pick offset with highest date overlap).
    final dateToCodes = <String, List<String>>{};
    for (final item in aiItems) {
      final list = dateToCodes.putIfAbsent(item.dateKey, () => <String>[]);
      if (!list.contains(item.code)) {
        list.add(item.code);
      }
    }

    var startOffset = 0;
    if (visualGrid.weeks.length < calendarWeeks.length) {
      final maxOffset = calendarWeeks.length - visualGrid.weeks.length;
      var bestHits = -1;
      for (var off = 0; off <= maxOffset; off++) {
        var hits = 0;
        for (var wIdx = 0; wIdx < visualGrid.weeks.length; wIdx++) {
          final weekDates = calendarWeeks[wIdx + off];
          for (final seg in visualGrid.weeks[wIdx].segments) {
            for (var c = seg.colStart; c <= seg.colEnd; c++) {
              final dk = CalendarEvent.formatDateKey(weekDates[c]);
              if (dateToCodes.containsKey(dk)) hits++;
            }
          }
        }
        if (hits > bestHits) {
          bestHits = hits;
          startOffset = off;
        }
      }
    }

    // 3. Enforce pixel-verified continuous multi-day bar spans.
    for (var wIdx = 0; wIdx < visualGrid.weeks.length; wIdx++) {
      final calIdx = wIdx + startOffset;
      if (calIdx < 0 || calIdx >= calendarWeeks.length) continue;
      final weekDates = calendarWeeks[calIdx];
      final vWeek = visualGrid.weeks[wIdx];
      final subRowCols = {for (final s in vWeek.subRowBars) s.col};

      for (final seg in vWeek.segments) {
        if (!seg.isMultiDay) continue;

        final segDateKeys = <String>[
          for (var c = seg.colStart; c <= seg.colEnd; c++)
            CalendarEvent.formatDateKey(weekDates[c]),
        ];

        // Find the primary code inside this continuous bar matching its color.
        String? chosenCode;
        final candidateCounts = <String, int>{};

        for (final dk in segDateKeys) {
          final codes = dateToCodes[dk] ?? const <String>[];
          for (final code in codes) {
            final upper = code.toUpperCase();
            final isFlight = _flightOnlyRegex.hasMatch(upper);
            final isOff = _offDayCodes.contains(upper);
            if (seg.colorName == 'red') {
              if (isFlight) {
                candidateCounts[upper] = (candidateCounts[upper] ?? 0) + 1;
              }
            } else if (seg.colorName == 'tan') {
              if (!isFlight) {
                candidateCounts[upper] = (candidateCounts[upper] ?? 0) + 1;
              }
            } else {
              if (!isFlight && !isOff) {
                candidateCounts[upper] = (candidateCounts[upper] ?? 0) + 1;
              }
            }
          }
        }

        if (candidateCounts.isNotEmpty) {
          chosenCode = candidateCounts.entries
              .reduce((a, b) => a.value >= b.value ? a : b)
              .key;
        }

        if (chosenCode == null) continue;

        // Enforce chosenCode on EVERY day spanned by this continuous bar,
        // replacing any mis-aligned off-day (like a shifted DO) while keeping
        // genuine secondary sub-row duties (e.g. PT5).
        for (var i = 0; i < segDateKeys.length; i++) {
          final dk = segDateKeys[i];
          final col = seg.colStart + i;
          final existing = dateToCodes[dk] ?? <String>[];
          final preservedSubRow = subRowCols.contains(col)
              ? existing
                  .where((c) =>
                      c.toUpperCase() != chosenCode &&
                      !_offDayCodes.contains(c.toUpperCase()) &&
                      !_flightOnlyRegex.hasMatch(c.toUpperCase()))
                  .toList()
              : const <String>[];
          dateToCodes[dk] = <String>[chosenCode, ...preservedSubRow];
        }
      }
    }

    final sortedDates = dateToCodes.keys.toList()..sort();
    final lines = <String>[];
    final seen = <String>{};
    for (final dk in sortedDates) {
      for (final code in dateToCodes[dk]!) {
        final line = '$dk $code';
        if (seen.add(line)) {
          lines.add(line);
        }
      }
    }
    return lines;
  }

  /// Attempts to parse a STARLUX calendar grid screenshot into normalized
  /// `YYYY-MM-DD CODE` lines ready for [RosterParser.parse].
  ///
  /// Returns `null` when the image does not look like a STARLUX calendar grid,
  /// so callers can fall back to plain line-based OCR parsing.
  static String? tryParseToRosterText({
    required Uint8List rgbaBytes,
    required int width,
    required int height,
    required String rawText,
    required List<OcrTextBox> textBoxes,
    Map<String, FlightCode>? codeLookup,
    DateTime? fallbackDate,
  }) {
    final detailed = tryParseDetailed(
      rgbaBytes: rgbaBytes,
      width: width,
      height: height,
      rawText: rawText,
      textBoxes: textBoxes,
      codeLookup: codeLookup,
      fallbackDate: fallbackDate,
    );
    return detailed?.rosterText;
  }

  /// Detailed STARLUX grid parse that also reports uncertain/missed colored
  /// bars with pixel crop rectangles for selective Pass-2 high-contrast OCR
  /// and hybrid Gemini Vision escalation.
  static StarluxGridParseResult? tryParseDetailed({
    required Uint8List rgbaBytes,
    required int width,
    required int height,
    required String rawText,
    required List<OcrTextBox> textBoxes,
    Map<String, FlightCode>? codeLookup,
    DateTime? fallbackDate,
  }) {
    if (width < 140 || height < 140 || rgbaBytes.length < width * height * 4) {
      return null;
    }

    final bands = _findBarBands(rgbaBytes, width, height);
    if (bands.isEmpty) {
      return null;
    }

    final (gridLeft, gridRight) = _detectGridHorizontalBounds(
      rgbaBytes,
      width,
      height,
      bands,
    );
    final gridWidth = gridRight - gridLeft;
    final colW = gridWidth / 7.0;

    final headerYm = _detectYearMonth(
      rawText: rawText,
      textBoxes: textBoxes,
      imageHeight: height,
    );
    if (headerYm == null && bands.length < 3) {
      return null;
    }

    final now = fallbackDate ?? DateTime.now();
    final headerYear = headerYm?.$1 ??
        _detectHeaderYear(
          rawText: rawText,
          textBoxes: textBoxes,
          imageHeight: height,
        );

    final (year, month) = _resolveYearMonthWithGrid(
      headerYm: headerYm,
      headerYear: headerYear,
      fallbackDate: now,
      bands: bands,
      textBoxes: textBoxes,
      gridLeft: gridLeft,
      colW: colW,
    );

    final weeks = buildMonthWeekDates(year, month);
    final alignedWeeks = _alignBandsToWeeks(
      bands: bands,
      weeks: weeks,
      textBoxes: textBoxes,
      gridLeft: gridLeft,
      colW: colW,
    );

    final outputLines = <String>[];
    final uncertainCells = <StarluxUncertainCell>[];

    for (var i = 0; i < bands.length; i++) {
      final band = bands[i];
      final weekDates = alignedWeeks[i];
      final segments = _segmentBand(
        rgbaBytes,
        width,
        height,
        band,
        gridLeft: gridLeft,
        colW: colW,
      );

      for (final seg in segments) {
        final expectedDay = (seg.colStart == seg.colEnd &&
                seg.colStart >= 0 &&
                seg.colStart < weekDates.length)
            ? weekDates[seg.colStart].day
            : null;
        final extracted = _extractCodeForSegment(
          band: band,
          segment: seg,
          gridLeft: gridLeft,
          colW: colW,
          textBoxes: textBoxes,
          codeLookup: codeLookup,
          expectedDay: expectedDay,
        );

        final dateKeys = <String>[];
        for (var col = seg.colStart; col <= seg.colEnd; col++) {
          if (col < 0 || col >= weekDates.length) continue;
          dateKeys.add(CalendarEvent.formatDateKey(weekDates[col]));
        }
        if (dateKeys.isEmpty) continue;

        final cropRect = Rect.fromLTRB(
          (gridLeft + seg.colStart * colW).clamp(0.0, width.toDouble()),
          (band.y0 - 2).clamp(0, height - 1).toDouble(),
          (gridLeft + (seg.colEnd + 1) * colW).clamp(0.0, width.toDouble()),
          (band.y1 + 2).clamp(0, height - 1).toDouble(),
        );

        final finalCode = extracted.code ?? 'UNKNOWN';
        for (final dateKey in dateKeys) {
          outputLines.add('$dateKey $finalCode');
        }

        final upperFinal = finalCode.toUpperCase();
        final baseFinal = upperFinal.split('(').first;
        final compoundMatched = upperFinal.contains('+') &&
            upperFinal
                .split('+')
                .any((p) => codeLookup?.containsKey(p.split('(').first) ?? false);
        final unmatchedInDb = codeLookup != null &&
            codeLookup.isNotEmpty &&
            !codeLookup.containsKey(upperFinal) &&
            !codeLookup.containsKey(baseFinal) &&
            !compoundMatched;

        if (extracted.usedBlindFallback ||
            extracted.code == null ||
            unmatchedInDb) {
          uncertainCells.add(
            StarluxUncertainCell(
              dateKeys: dateKeys,
              cropRect: cropRect,
              colorName: seg.color.name,
              currentCode: finalCode,
              isMissingText: extracted.code == null || extracted.usedBlindFallback,
            ),
          );
        }
      }

      // Scan directly below the main week band for secondary single-cell duty
      // bars (e.g., dark-gray "PT5" below red "JX741|BKK" on 10/16).
      final subRowEntries = _detectSubRowEntries(
        rgba: rgbaBytes,
        width: width,
        height: height,
        band: band,
        weekDates: weekDates,
        gridLeft: gridLeft,
        colW: colW,
        textBoxes: textBoxes,
        codeLookup: codeLookup,
      );
      outputLines.addAll(subRowEntries);
    }

    if (outputLines.isEmpty) {
      return null;
    }
    return StarluxGridParseResult(
      rosterText: outputLines.join('\n'),
      uncertainCells: uncertainCells,
      detectedYear: year,
      detectedMonth: month,
      gridLeft: gridLeft,
      gridRight: gridRight,
    );
  }

  /// Builds Sunday-start weeks covering [year]/[month] (including leading
  /// previous-month and trailing next-month dates shown on STARLUX calendars).
  static List<List<DateTime>> buildMonthWeekDates(int year, int month) {
    final first = DateTime(year, month, 1);
    final last = DateTime(year, month + 1, 0);
    // DateTime.weekday: Mon=1 .. Sat=6, Sun=7 -> Sun=0..Sat=6
    final startOffset = first.weekday % 7;
    var cursor = DateTime(first.year, first.month, first.day - startOffset);

    final weeks = <List<DateTime>>[];
    while (true) {
      final week = List<DateTime>.generate(
        7,
        (d) => DateTime(cursor.year, cursor.month, cursor.day + d),
      );
      weeks.add(week);
      cursor = DateTime(cursor.year, cursor.month, cursor.day + 7);
      if (cursor.isAfter(last)) {
        break;
      }
    }
    return weeks;
  }

  static int? _parseMonthToken(String rawToken) {
    final token = rawToken.toUpperCase().trim();
    final direct = _monthMap[token];
    if (direct != null) return direct;

    // Secondary fuzzy normalization for common OCR digit/letter confusions
    final normalized = token
        .replaceAll('0', 'O')
        .replaceAll('5', 'S')
        .replaceAll('8', 'B')
        .replaceAll('6', 'G')
        .replaceAll('3', 'E')
        .replaceAll('7', 'T');
    return _monthMap[normalized];
  }

  static (int, int)? _detectYearMonth({
    required String rawText,
    required List<OcrTextBox> textBoxes,
    required int imageHeight,
  }) {
    // Prefer header text boxes below the device status bar (y >= 3% of height)
    // so iPad/iPhone status-bar dates like "12月23日" are not mistaken for the
    // roster title.
    final rosterHeaderBoxes = textBoxes.where((b) {
      final cy = b.boundingBox.center.dy;
      return cy >= imageHeight * 0.03 && cy <= imageHeight * 0.35;
    }).toList()
      ..sort((a, b) {
        final dy = (a.boundingBox.center.dy - b.boundingBox.center.dy).abs();
        if (dy > 14) {
          return a.boundingBox.center.dy.compareTo(b.boundingBox.center.dy);
        }
        return a.boundingBox.left.compareTo(b.boundingBox.left);
      });
    final headerText = rosterHeaderBoxes.map((b) => b.text).join(' ');

    final topText = textBoxes
        .where((b) => b.boundingBox.center.dy <= imageHeight * 0.35)
        .map((b) => b.text)
        .join(' ');

    for (final candidate in [headerText, topText, rawText]) {
      for (final enMatch in _yearMonthEn.allMatches(candidate)) {
        final y = int.tryParse(enMatch.group(1) ?? '');
        final m = _parseMonthToken(enMatch.group(2) ?? '');
        if (y != null && y >= 2020 && y <= 2039 && m != null) {
          return (y, m);
        }
      }

      for (final revMatch in _monthYearEn.allMatches(candidate)) {
        final m = _parseMonthToken(revMatch.group(1) ?? '');
        final y = int.tryParse(revMatch.group(2) ?? '');
        if (y != null && y >= 2020 && y <= 2039 && m != null) {
          return (y, m);
        }
      }

      final numMatch = _yearMonthNum.firstMatch(candidate);
      if (numMatch != null) {
        final y = int.tryParse(numMatch.group(1) ?? '');
        final m = int.tryParse(numMatch.group(2) ?? '');
        if (y != null && y >= 2020 && y <= 2039 && m != null && m >= 1 && m <= 12) {
          return (y, m);
        }
      }
    }
    return null;
  }

  static int? _detectHeaderYear({
    required String rawText,
    required List<OcrTextBox> textBoxes,
    required int imageHeight,
  }) {
    final headerText = textBoxes
        .where((b) {
          final cy = b.boundingBox.center.dy;
          return cy >= imageHeight * 0.03 && cy <= imageHeight * 0.35;
        })
        .map((b) => b.text)
        .join(' ');

    for (final candidate in [headerText, rawText]) {
      final m = _standaloneYear.firstMatch(candidate);
      if (m != null) {
        final y = int.tryParse(m.group(1) ?? '');
        if (y != null && y >= 2020 && y <= 2039) return y;
      }
    }
    return null;
  }

  /// Extracts the 7-column day numbers printed directly above each week band.
  static List<List<int?>> _extractBandDayNumbers({
    required List<_BarBand> bands,
    required List<OcrTextBox> textBoxes,
    required double gridLeft,
    required double colW,
  }) {
    final result = <List<int?>>[];
    for (final band in bands) {
      final numTop = band.y0 - band.height * 2.6;
      final numBottom = band.y0 + 4.0;
      final colDays = List<int?>.filled(7, null);
      for (final box in textBoxes) {
        final cy = box.boundingBox.center.dy;
        if (cy < numTop || cy > numBottom) continue;
        final cleaned = box.text.trim();
        final dayVal = int.tryParse(cleaned);
        if (dayVal == null || dayVal < 1 || dayVal > 31) continue;
        final col = ((box.boundingBox.center.dx - gridLeft) / colW)
            .floor()
            .clamp(0, 6);
        colDays[col] = dayVal;
      }
      result.add(colDays);
    }
    return result;
  }

  static int _scoreYearMonthAgainstBandDays(
    int year,
    int month,
    List<List<int?>> bandDays,
  ) {
    final weeks = buildMonthWeekDates(year, month);
    if (weeks.isEmpty || bandDays.isEmpty) return 0;

    // Score best order-preserving alignment (usually offset 0, or +1 if top
    // week was cropped out).
    var bestHits = 0;
    final maxStartOffset = math.max(0, weeks.length - bandDays.length);
    for (var offset = 0; offset <= maxStartOffset; offset++) {
      var hits = 0;
      for (var bIdx = 0; bIdx < bandDays.length; bIdx++) {
        final wIdx = bIdx + offset;
        if (wIdx >= weeks.length) break;
        final colDays = bandDays[bIdx];
        for (var c = 0; c < 7; c++) {
          if (colDays[c] != null && colDays[c] == weeks[wIdx][c].day) {
            hits++;
          }
        }
      }
      if (hits > bestHits) bestHits = hits;
    }
    return bestHits;
  }

  /// Cross-validates the header `(year, month)` against the actual calendar
  /// day numbers printed across the 7 weekday columns, and infers the exact
  /// `(year, month)` when the header month was misread or cropped out.
  static (int, int) _resolveYearMonthWithGrid({
    required (int, int)? headerYm,
    required int? headerYear,
    required DateTime fallbackDate,
    required List<_BarBand> bands,
    required List<OcrTextBox> textBoxes,
    required double gridLeft,
    required double colW,
  }) {
    final bandDays = _extractBandDayNumbers(
      bands: bands,
      textBoxes: textBoxes,
      gridLeft: gridLeft,
      colW: colW,
    );
    var totalObservedDays = 0;
    for (final row in bandDays) {
      for (final d in row) {
        if (d != null) totalObservedDays++;
      }
    }

    if (totalObservedDays < 4) {
      return headerYm ?? (headerYear ?? fallbackDate.year, fallbackDate.month);
    }

    if (headerYm != null) {
      final headerHits =
          _scoreYearMonthAgainstBandDays(headerYm.$1, headerYm.$2, bandDays);
      if (headerHits / totalObservedDays >= 0.60) {
        return headerYm;
      }
    }

    final anchorYear = headerYear ?? fallbackDate.year;
    final candidateYears = <int>[
      anchorYear,
      anchorYear - 1,
      anchorYear + 1,
    ];

    var bestYear = headerYm?.$1 ?? anchorYear;
    var bestMonth = headerYm?.$2 ?? fallbackDate.month;
    var bestHits = -1;
    var bestScore = -1.0;

    for (final y in candidateYears) {
      for (var m = 1; m <= 12; m++) {
        final hits = _scoreYearMonthAgainstBandDays(y, m, bandDays);
        final weeks = buildMonthWeekDates(y, m);
        var score = hits.toDouble();
        if (weeks.length == bands.length) score += 0.5;
        if (y == anchorYear) score += 0.25;
        if (headerYm != null && y == headerYm.$1 && m == headerYm.$2) {
          score += 0.2;
        }
        if (score > bestScore) {
          bestScore = score;
          bestHits = hits;
          bestYear = y;
          bestMonth = m;
        }
      }
    }

    if (bestHits >= 4 && bestHits / totalObservedDays >= 0.65) {
      if (headerYm == null) {
        return (bestYear, bestMonth);
      }
      final headerHits =
          _scoreYearMonthAgainstBandDays(headerYm.$1, headerYm.$2, bandDays);
      if (bestHits >= headerHits + 3) {
        return (bestYear, bestMonth);
      }
    }

    return headerYm ?? (anchorYear, fallbackDate.month);
  }

  /// Auto-detects the horizontal `[gridLeft, gridRight]` bounds of the 7-column
  /// calendar grid from the detected week bar bands, preventing column drift
  /// when screenshots include side borders or margins.
  static (double, double) _detectGridHorizontalBounds(
    Uint8List rgba,
    int width,
    int height,
    List<_BarBand> bands,
  ) {
    final fullBands = bands.length > 5 ? bands.sublist(0, 5) : bands;
    var leftEdge = width;
    var rightEdge = 0;

    for (final band in fullBands) {
      final midY = band.centerY.round().clamp(0, height - 1);
      for (var x = 0; x < width; x++) {
        if (_pixelColorAt(rgba, width, height, x, midY) != null) {
          if (x < leftEdge) leftEdge = x;
          break;
        }
      }
      for (var x = width - 1; x >= 0; x--) {
        if (_pixelColorAt(rgba, width, height, x, midY) != null) {
          if (x > rightEdge) rightEdge = x;
          break;
        }
      }
    }

    // Only apply custom side margins if bars span at least 60% of the image
    // width and there is a genuine margin (> 2% on either side).
    final span = rightEdge - leftEdge;
    if (span >= width * 0.60 &&
        (leftEdge > width * 0.02 || (width - 1 - rightEdge) > width * 0.02)) {
      final pad = (span / 7.0 * 0.03).round();
      final gl = (leftEdge - pad).clamp(0, width - 1).toDouble();
      final gr = (rightEdge + pad).clamp(gl.round() + 7, width).toDouble();
      return (gl, gr);
    }

    return (0.0, width.toDouble());
  }

  /// Classifies a pixel into one of the 5 STARLUX duty-bar colors using fast
  /// RGB checks backed by HSV hue/saturation checks for compression & tint
  /// tolerance (e.g., LINE image compression or Night Shift warmth).
  static _BarColor? _classifyPixel(int r, int g, int b) {
    // Ignore near-white and very light gray (calendar background & off-month cell tint ~230)
    if (r > 205 && g > 205 && b > 205) return null;

    // Fast exact RGB path (clean STARLUX screenshots)
    if (r > 100 && g < 60 && b < 60) return _BarColor.red;
    if (b > 105 && r < 65 && g < 135) return _BarColor.blue;
    if (g > 100 && r < 145 && b < 135 && (g - r) > 12) return _BarColor.green;

    final maxC = math.max(r, math.max(g, b));
    final minC = math.min(r, math.min(g, b));
    final delta = maxC - minC;

    // Warm tan/beige bars (STARLUX Annual Leave `ANL`, typically RGB ~(180,167,151))
    if (r >= 145 &&
        r <= 205 &&
        g >= 130 &&
        g <= 192 &&
        b >= 115 &&
        b <= 178 &&
        r > g &&
        g > b &&
        (r - b) >= 14 &&
        (r - b) <= 48) {
      return _BarColor.tan;
    }

    // Neutral gray bars (slightly tolerant to Night Shift warm tint)
    if (delta <= 22) {
      final avg = (r + g + b) ~/ 3;
      if (avg >= 135 && avg <= 198) return _BarColor.lightGray;
      if (avg >= 72 && avg < 135) return _BarColor.darkGray;
      return null;
    }

    // HSV fallback for compressed / tinted screenshots
    if (maxC < 65) return null;
    final sat = delta / maxC;
    if (sat < 0.25) return null;

    double hue;
    if (maxC == r) {
      hue = 60.0 * (((g - b) / delta) % 6.0);
    } else if (maxC == g) {
      hue = 60.0 * (((b - r) / delta) + 2.0);
    } else {
      hue = 60.0 * (((r - g) / delta) + 4.0);
    }
    if (hue < 0) hue += 360.0;

    if ((hue <= 16.0 || hue >= 342.0) && sat >= 0.45 && maxC >= 95 && maxC <= 225) {
      return _BarColor.red;
    }
    if (hue >= 190.0 && hue <= 235.0 && sat >= 0.40 && maxC >= 95) {
      return _BarColor.blue;
    }
    if (hue >= 80.0 && hue <= 155.0 && sat >= 0.22 && maxC >= 90 && maxC <= 210) {
      return _BarColor.green;
    }

    return null;
  }

  static _BarColor? _pixelColorAt(
    Uint8List rgba,
    int width,
    int height,
    int x,
    int y,
  ) {
    if (x < 0 || x >= width || y < 0 || y >= height) return null;
    final offset = (y * width + x) * 4;
    return _classifyPixel(rgba[offset], rgba[offset + 1], rgba[offset + 2]);
  }

  static List<_BarBand> _findBarBands(
    Uint8List rgba,
    int width,
    int height,
  ) {
    final startScanY = (height * 0.17).round();
    final stepX = math.max(1, width ~/ 240);
    final minBandH = math.max(10, height ~/ 120);

    final rowRatios = List<double>.filled(height, 0);
    for (var y = startScanY; y < height; y++) {
      var hits = 0;
      var total = 0;
      for (var x = 0; x < width; x += stepX) {
        total++;
        if (_pixelColorAt(rgba, width, height, x, y) != null) {
          hits++;
        }
      }
      rowRatios[y] = total > 0 ? hits / total : 0;
    }

    final bands = <_BarBand>[];
    var inBand = false;
    var bandStart = 0;
    for (var y = startScanY; y < height; y++) {
      final ratio = rowRatios[y];
      if (ratio >= 0.35 && !inBand) {
        inBand = true;
        bandStart = y;
      } else if (ratio < 0.25 && inBand) {
        inBand = false;
        if (y - bandStart >= minBandH) {
          bands.add(_BarBand(bandStart, y - 1));
        }
      }
    }
    if (inBand && height - bandStart >= minBandH) {
      bands.add(_BarBand(bandStart, height - 1));
    }

    // Detect partial trailing week (e.g., month ending on Sunday with only 1/7 bar width)
    // using the consistent vertical row pitch between detected week bands.
    if (bands.length >= 2 && bands.length < 6) {
      final diffs = <double>[
        for (var i = 0; i < bands.length - 1; i++)
          bands[i + 1].centerY - bands[i].centerY,
      ]..sort();
      final rowStep = diffs[diffs.length ~/ 2];
      final avgH = bands.map((b) => b.height).reduce((a, b) => a + b) /
          bands.length;

      final expectedNextCenter = bands.last.centerY + rowStep;
      final searchTop = (expectedNextCenter - avgH * 1.2).round().clamp(
            bands.last.y1 + 4,
            height - 1,
          );
      final searchBottom = (expectedNextCenter + avgH * 1.2).round().clamp(
            searchTop,
            height - 1,
          );

      var subIn = false;
      var subStart = 0;
      for (var y = searchTop; y <= searchBottom; y++) {
        if (rowRatios[y] >= 0.08 && !subIn) {
          subIn = true;
          subStart = y;
        } else if (rowRatios[y] < 0.06 && subIn) {
          subIn = false;
          if (y - subStart >= math.max(8, (avgH * 0.5).round())) {
            bands.add(_BarBand(subStart, y - 1));
            break;
          }
        }
      }
      if (subIn &&
          searchBottom - subStart + 1 >= math.max(8, (avgH * 0.5).round())) {
        bands.add(_BarBand(subStart, searchBottom));
      }
    }

    return bands;
  }

  static List<List<DateTime>> _alignBandsToWeeks({
    required List<_BarBand> bands,
    required List<List<DateTime>> weeks,
    required List<OcrTextBox> textBoxes,
    required double gridLeft,
    required double colW,
  }) {
    if (bands.length == weeks.length) {
      return weeks;
    }

    final matched = <List<DateTime>>[];
    final usedWeekIndices = <int>{};

    for (var bIdx = 0; bIdx < bands.length; bIdx++) {
      final band = bands[bIdx];
      final numTop = band.y0 - band.height * 2.6;
      final numBottom = band.y0 + 4.0;

      // Read day numbers above this band per column
      final colDays = List<int?>.filled(7, null);
      for (final box in textBoxes) {
        final cy = box.boundingBox.center.dy;
        if (cy < numTop || cy > numBottom) continue;
        final cleaned = box.text.trim();
        final dayVal = int.tryParse(cleaned);
        if (dayVal == null || dayVal < 1 || dayVal > 31) continue;
        final col = ((box.boundingBox.center.dx - gridLeft) / colW)
            .floor()
            .clamp(0, 6);
        colDays[col] = dayVal;
      }

      var bestWeekIdx = bIdx < weeks.length ? bIdx : weeks.length - 1;
      var bestScore = -1;
      for (var wIdx = 0; wIdx < weeks.length; wIdx++) {
        if (usedWeekIndices.contains(wIdx)) continue;
        var score = 0;
        for (var c = 0; c < 7; c++) {
          if (colDays[c] != null && colDays[c] == weeks[wIdx][c].day) {
            score++;
          }
        }
        if (score > bestScore) {
          bestScore = score;
          bestWeekIdx = wIdx;
        }
      }
      usedWeekIndices.add(bestWeekIdx);
      matched.add(weeks[bestWeekIdx]);
    }
    return matched;
  }

  static List<_BarSegment> _segmentBand(
    Uint8List rgba,
    int width,
    int height,
    _BarBand band, {
    required double gridLeft,
    required double colW,
  }) {
    final colColors = List<_BarColor?>.filled(7, null);

    // 1. Identify dominant bar color in each column (skipping outer margins)
    for (var c = 0; c < 7; c++) {
      final xStart =
          (gridLeft + c * colW + colW * 0.08).round().clamp(0, width - 1);
      final xEnd = (gridLeft + (c + 1) * colW - colW * 0.08)
          .round()
          .clamp(xStart, width - 1);
      final counts = <_BarColor, int>{};
      var total = 0;

      final stepX = math.max(1, (xEnd - xStart) ~/ 18);
      final stepY = math.max(1, band.height ~/ 8);
      for (var y = band.y0 + 1; y < band.y1; y += stepY) {
        for (var x = xStart; x <= xEnd; x += stepX) {
          total++;
          final color = _pixelColorAt(rgba, width, height, x, y);
          if (color != null) {
            counts[color] = (counts[color] ?? 0) + 1;
          }
        }
      }

      if (counts.isNotEmpty && total > 0) {
        final top = counts.entries.reduce((a, b) => a.value >= b.value ? a : b);
        if (top.value / total >= 0.30) {
          colColors[c] = top.key;
        }
      }
    }

    // 2. Merge adjacent columns with the same colored bar (red/blue/green) when
    // there is NO vertical white gap across the column boundary (continuous
    // multi-day flight/duty bar). Gray DO/HDO/CCD/MTM pills are single-day bars.
    final segments = <_BarSegment>[];
    var c = 0;
    while (c < 7) {
      final color = colColors[c];
      if (color == null) {
        c++;
        continue;
      }
      var endCol = c;
      final canSpanMultiDay = color == _BarColor.red ||
          color == _BarColor.blue ||
          color == _BarColor.green ||
          color == _BarColor.tan;
      while (canSpanMultiDay &&
          endCol + 1 < 7 &&
          colColors[endCol + 1] == color) {
        final boundaryX = (gridLeft + (endCol + 1) * colW).round();
        if (_isContinuousAcrossBoundary(
          rgba,
          width,
          height,
          band,
          boundaryX,
          color,
        )) {
          endCol++;
        } else {
          break;
        }
      }
      segments.add(_BarSegment(colStart: c, colEnd: endCol, color: color));
      c = endCol + 1;
    }

    return segments;
  }

  /// Scans immediately below [band] for single-column secondary duty bars
  /// (for example, dark-gray `PT5` printed under red `JX741|BKK`).
  static List<String> _detectSubRowEntries({
    required Uint8List rgba,
    required int width,
    required int height,
    required _BarBand band,
    required List<DateTime> weekDates,
    required double gridLeft,
    required double colW,
    required List<OcrTextBox> textBoxes,
    Map<String, FlightCode>? codeLookup,
  }) {
    final subTop = (band.y1 + 3).clamp(0, height - 1);
    final subBottom = (band.y1 + (band.height * 1.45).round()).clamp(
      subTop,
      height - 1,
    );
    if (subBottom - subTop < 10) return const [];

    final subBand = _BarBand(subTop, subBottom);
    final results = <String>[];

    for (var c = 0; c < 7 && c < weekDates.length; c++) {
      final xStart =
          (gridLeft + c * colW + colW * 0.12).round().clamp(0, width - 1);
      final xEnd = (gridLeft + (c + 1) * colW - colW * 0.12)
          .round()
          .clamp(xStart, width - 1);
      final counts = <_BarColor, int>{};
      var total = 0;

      final stepX = math.max(1, (xEnd - xStart) ~/ 14);
      final stepY = math.max(1, subBand.height ~/ 8);
      for (var y = subTop; y <= subBottom; y += stepY) {
        for (var x = xStart; x <= xEnd; x += stepX) {
          total++;
          final color = _pixelColorAt(rgba, width, height, x, y);
          if (color != null) {
            counts[color] = (counts[color] ?? 0) + 1;
          }
        }
      }

      if (counts.isEmpty || total == 0) continue;
      final top = counts.entries.reduce((a, b) => a.value >= b.value ? a : b);
      if (top.value / total < 0.35) continue;

      final extracted = _extractCodeForSegment(
        band: subBand,
        segment: _BarSegment(colStart: c, colEnd: c, color: top.key),
        gridLeft: gridLeft,
        colW: colW,
        textBoxes: textBoxes,
        codeLookup: codeLookup,
        expectedDay: weekDates[c].day,
        allowBlindGrayFallback: false,
      );
      if (extracted.code != null && extracted.code!.isNotEmpty) {
        final dateKey = CalendarEvent.formatDateKey(weekDates[c]);
        results.add('$dateKey ${extracted.code!}');
      }
    }

    return results;
  }

  static bool _isContinuousAcrossBoundary(
    Uint8List rgba,
    int width,
    int height,
    _BarBand band,
    int boundaryX,
    _BarColor expectedColor,
  ) {
    // Sample the top and bottom edge strips of the bar where white text never
    // appears; if ANY vertical column within ±12px of the ideal column boundary
    // is a white/background gap, the two adjacent bars are separate.
    final sampleYs = <int>[
      (band.y0 + 2).clamp(band.y0, band.y1),
      (band.y0 + 3).clamp(band.y0, band.y1),
      (band.y1 - 3).clamp(band.y0, band.y1),
      (band.y1 - 2).clamp(band.y0, band.y1),
    ];

    for (var dx = -12; dx <= 12; dx++) {
      final x = boundaryX + dx;
      var matches = 0;
      for (final y in sampleYs) {
        if (_pixelColorAt(rgba, width, height, x, y) == expectedColor) {
          matches++;
        }
      }
      if (matches < 2) {
        return false;
      }
    }
    return true;
  }

  static final RegExp _pureDayNumberRegex = RegExp(r'^\d{1,2}$');

  static final RegExp _gluedDutyDayRegex = RegExp(
    r'\b(HDO|DO|OFF|AIC|CCD|MTM|SBY|STBY|REST|TRN|RDO|AL|SL)\s*(\d{1,2})\b',
    caseSensitive: false,
  );

  static ({String? code, bool usedBlindFallback}) _extractCodeForSegment({
    required _BarBand band,
    required _BarSegment segment,
    required double gridLeft,
    required double colW,
    required List<OcrTextBox> textBoxes,
    Map<String, FlightCode>? codeLookup,
    int? expectedDay,
    bool allowBlindGrayFallback = true,
  }) {
    final xMin = gridLeft + segment.colStart * colW - colW * 0.08;
    final xMax = gridLeft + (segment.colEnd + 1) * colW + colW * 0.08;
    // Keep vertical sampling tight to the colored bar itself so the calendar
    // day number sitting just above band.y0 (e.g. "02" above "DO") is excluded.
    final yMin = band.y0 - band.height * 0.12;
    final yMax = band.y1 + band.height * 0.12;

    final matched = textBoxes.where((box) {
      final trimmed = box.text.trim();
      if (trimmed.isEmpty || _pureDayNumberRegex.hasMatch(trimmed)) {
        return false;
      }
      final cx = box.boundingBox.center.dx;
      final cy = box.boundingBox.center.dy;
      return cx >= xMin && cx <= xMax && cy >= yMin && cy <= yMax;
    }).toList()
      ..sort((a, b) => a.boundingBox.left.compareTo(b.boundingBox.left));

    final combined = matched.map((b) => b.text.trim()).join(' ').trim();
    if (combined.isNotEmpty) {
      final normalized = _normalizeBarCode(
        combined,
        color: segment.color,
        expectedDay: expectedDay,
        codeLookup: codeLookup,
      );
      if (normalized != null) {
        return (code: normalized, usedBlindFallback: false);
      }
    }

    // Fallback for faint gray DO bars where OCR might miss white-on-gray text.
    if (allowBlindGrayFallback &&
        segment.color == _BarColor.lightGray &&
        segment.colStart == segment.colEnd) {
      return (code: 'DO', usedBlindFallback: true);
    }
    return (code: null, usedBlindFallback: false);
  }

  /// Parses text returned by Pass-2 high-contrast Crop OCR for a specific
  /// uncertain cell.
  static String? parseSingleCropText({
    required String rawText,
    required String colorName,
    Map<String, FlightCode>? codeLookup,
  }) {
    final color = _BarColor.values.firstWhere(
      (c) => c.name == colorName,
      orElse: () => _BarColor.red,
    );
    return _normalizeBarCode(
      rawText,
      color: color,
      codeLookup: codeLookup,
    );
  }

  static String? _normalizeBarCode(
    String raw, {
    required _BarColor color,
    int? expectedDay,
    Map<String, FlightCode>? codeLookup,
  }) {
    final upper = raw.toUpperCase().replaceAll(RegExp(r'\s+'), ' ').trim();
    if (upper.isEmpty) return null;

    // Common OCR digit/letter confusions for duty codes
    final dutyNormalized = upper
        .replaceAll(RegExp(r'\bD0\b'), 'DO')
        .replaceAll(RegExp(r'\b0O\b'), 'DO')
        .replaceAll(RegExp(r'\bHD0\b'), 'HDO')
        .replaceAll(RegExp(r'\bH0O\b'), 'HDO')
        .replaceAll(RegExp(r'\b0FF\b'), 'OFF')
        .replaceAll(RegExp(r'\bA1C\b'), 'AIC')
        .replaceAll(RegExp(r'\b1CT\b'), 'ICT')
        .replaceAll(RegExp(r'\bLCT\b'), 'ICT')
        .replaceAll(RegExp(r'\bIC7\b'), 'ICT')
        .replaceAll(RegExp(r'\bCC0\b'), 'CCD')
        .replaceAll(RegExp(r'\bC0D\b'), 'CCD')
        .replaceAll(RegExp(r'\bSH0G\b'), 'SH06')
        .replaceAll(RegExp(r'\bSHOG\b'), 'SH06');

    // Guard against ML Kit merging a duty code with the adjacent/above day
    // number into a single token like "DO02", "DO 03", or "HDO01".
    final gluedDuty = _gluedDutyDayRegex.firstMatch(dutyNormalized);
    if (gluedDuty != null && color != _BarColor.red) {
      final duty = gluedDuty.group(1)!;
      final trailingNum = int.tryParse(gluedDuty.group(2) ?? '');
      if (trailingNum != null &&
          (expectedDay == null ||
              trailingNum == expectedDay ||
              (trailingNum >= 1 && trailingNum <= 31))) {
        return duty;
      }
    }

    // For non-flight colored bars (gray DO/HDO/CCD/MTM/PT5, tan ANL, blue AIC/ICT/ICRT+AIC, green SHxx),
    // always prioritize compound & duty-code matching before flight-number patterns.
    if (color != _BarColor.red) {
      final compoundMatch = _compoundDutyRegex.firstMatch(dutyNormalized);
      if (compoundMatch != null) {
        return compoundMatch.group(1)!.replaceAll(RegExp(r'\s+'), '');
      }
      final dutyMatch = _dutyCodeRegex.firstMatch(dutyNormalized);
      if (dutyMatch != null) {
        return dutyMatch.group(1)!.replaceAll(RegExp(r'\s+'), '');
      }
    }

    final flightMatch = _flightCodeRegex.firstMatch(dutyNormalized);
    if (flightMatch != null) {
      final rawFlight = flightMatch.group(1)!.replaceAll(RegExp(r'\s+'), '');
      final airportHint = flightMatch.group(2)?.toUpperCase();
      final repaired = _repairFlightDigits(rawFlight, color: color);

      // Never treat DO/AL/SL + 2-digit day number as a flight code.
      if (!RegExp(r'^(DO|AL|SL)\d{1,2}$').hasMatch(repaired)) {
        return correctCodeWithDatabase(
          rawCode: repaired,
          airportHint: airportHint,
          codeLookup: codeLookup,
        );
      }
    }

    final dutyMatch = _dutyCodeRegex.firstMatch(dutyNormalized);
    if (dutyMatch != null) {
      return dutyMatch.group(1)!.replaceAll(RegExp(r'\s+'), '');
    }

    // Fallback: take compact alphanumeric token (including parenthesized variants
    // like AIC(A) or custom 2..6 char airline/duty codes).
    final tokenMatch = RegExp(
      r'(?<![A-Z0-9])([A-Z]{2,6}\d{0,4}(?:\([A-Z0-9]{1,3}\))?)(?![A-Z0-9(])',
    ).firstMatch(
      dutyNormalized.split('|').first,
    );
    final fallbackToken = tokenMatch?.group(1);
    if (fallbackToken == null) return null;
    return correctCodeWithDatabase(
      rawCode: fallbackToken,
      codeLookup: codeLookup,
    );
  }

  /// Repairs common OCR character confusions in airline prefixes & flight
  /// number digits (e.g. `JK8O4` -> `JX804`, `JXB04` -> `JX804`).
  static String _repairFlightDigits(String raw, {required _BarColor color}) {
    if (raw.length < 4) return raw;
    var prefix = raw.substring(0, 2);
    var digits = raw.substring(2);

    // Fix letter-like OCR errors in the numeric flight-number portion
    digits = digits
        .replaceAll('O', '0')
        .replaceAll('D', '0')
        .replaceAll('Q', '0')
        .replaceAll('I', '1')
        .replaceAll('L', '1')
        .replaceAll('S', '5')
        .replaceAll('B', '8')
        .replaceAll('Z', '2');

    if (color == _BarColor.red && RegExp(r'^\d{3,4}$').hasMatch(digits)) {
      // Common ML Kit misreads of "JX" on narrow red bars
      const jxConfusions = {'JK', 'IX', 'UX', '1X', 'J8', 'VX'};
      if (jxConfusions.contains(prefix)) {
        prefix = 'JX';
      }
    }

    return '$prefix$digits';
  }

  /// Fuzzy-matches an OCR-read flight/duty code against [codeLookup], using
  /// any 3-letter [airportHint] (e.g., `NRT`, `SEA`, `OKA` from `JX804|NRT`)
  /// to disambiguate single-character OCR errors with near-100% precision.
  static String correctCodeWithDatabase({
    required String rawCode,
    String? airportHint,
    Map<String, FlightCode>? codeLookup,
  }) {
    final normalized = rawCode.trim().toUpperCase();
    if (codeLookup == null || codeLookup.isEmpty) return normalized;
    if (codeLookup.containsKey(normalized)) return normalized;

    // 1. If we have a 3-letter airport hint (e.g. "NRT"), prioritize known
    //    flight codes flying to/from that exact airport within edit distance <= 2.
    if (airportHint != null && airportHint.length == 3) {
      String? bestAirportCode;
      var bestDist = 99;
      for (final fc in codeLookup.values) {
        final dest = fc.destination.trim().toUpperCase();
        final orig = fc.origin.trim().toUpperCase();
        if (dest != airportHint && orig != airportHint) continue;
        final candidate = fc.normalizedCode;
        final dist = _levenshtein(normalized, candidate);
        if (dist < bestDist) {
          bestDist = dist;
          bestAirportCode = candidate;
        }
      }
      if (bestAirportCode != null && bestDist <= 2) {
        return bestAirportCode;
      }
    }

    // 2. General edit-distance-1 repair for flight numbers (same length, >= 5 chars)
    if (normalized.length >= 5 && RegExp(r'^[A-Z]{2}\d{3,4}$').hasMatch(normalized)) {
      String? uniqueMatch;
      var matchCount = 0;
      for (final key in codeLookup.keys) {
        if (key.length != normalized.length) continue;
        if (_levenshtein(normalized, key) == 1) {
          uniqueMatch = key;
          matchCount++;
        }
      }
      if (matchCount == 1 && uniqueMatch != null) {
        return uniqueMatch;
      }
    }

    return normalized;
  }

  static int _levenshtein(String a, String b) {
    if (a == b) return 0;
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;

    var prev = List<int>.generate(b.length + 1, (i) => i);
    var curr = List<int>.filled(b.length + 1, 0);

    for (var i = 1; i <= a.length; i++) {
      curr[0] = i;
      for (var j = 1; j <= b.length; j++) {
        final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
        curr[j] = math.min(
          math.min(curr[j - 1] + 1, prev[j] + 1),
          prev[j - 1] + cost,
        );
      }
      final tmp = prev;
      prev = curr;
      curr = tmp;
    }
    return prev[b.length];
  }

  /// Crops a colored bar rectangle from [rgbaBytes], upscales by [scale], and
  /// converts white-on-colored-bar text into high-contrast black text on pure
  /// white background with quiet padding so Pass-2 ML Kit reads faint `HDO`
  /// and narrow `JXxxx` bars reliably.
  static ({Uint8List rgba, int width, int height}) buildHighContrastCropRgba({
    required Uint8List rgbaBytes,
    required int imageWidth,
    required int imageHeight,
    required Rect cropRect,
    int scale = 3,
    int padding = 16,
  }) {
    final x0 = cropRect.left.floor().clamp(0, imageWidth - 1);
    final y0 = cropRect.top.floor().clamp(0, imageHeight - 1);
    final x1 = cropRect.right.ceil().clamp(x0 + 1, imageWidth);
    final y1 = cropRect.bottom.ceil().clamp(y0 + 1, imageHeight);
    final cw = x1 - x0;
    final ch = y1 - y0;

    // Estimate background luminance from the top/bottom 2px edges of the bar
    var bgSum = 0;
    var bgCount = 0;
    for (var x = x0; x < x1; x++) {
      for (final y in [y0, math.min(y0 + 1, y1 - 1), math.max(y0, y1 - 2), y1 - 1]) {
        final idx = (y * imageWidth + x) * 4;
        final lum = (rgbaBytes[idx] * 299 +
                rgbaBytes[idx + 1] * 587 +
                rgbaBytes[idx + 2] * 114) ~/
            1000;
        bgSum += lum;
        bgCount++;
      }
    }
    final bgLum = bgCount > 0 ? bgSum / bgCount : 128.0;
    // White-on-colored bars have bright text (lum > bgLum + delta).
    final threshold = (bgLum + 26.0).clamp(115.0, 225.0);

    final outW = cw * scale + padding * 2;
    final outH = ch * scale + padding * 2;
    final out = Uint8List(outW * outH * 4);
    // Fill quiet margin with pure white
    out.fillRange(0, out.length, 255);

    for (var sy = 0; sy < ch; sy++) {
      for (var sx = 0; sx < cw; sx++) {
        final srcIdx = ((y0 + sy) * imageWidth + (x0 + sx)) * 4;
        final lum = (rgbaBytes[srcIdx] * 299 +
                rgbaBytes[srcIdx + 1] * 587 +
                rgbaBytes[srcIdx + 2] * 114) /
            1000.0;

        // Invert + stretch contrast: bright white glyphs become dark black;
        // colored/gray bar background becomes pure white.
        int v;
        if (lum >= threshold) {
          final norm = ((lum - threshold) / (255.0 - threshold + 1.0))
              .clamp(0.0, 1.0);
          v = ((1.0 - norm) * 65.0).round().clamp(0, 255);
        } else {
          v = 255;
        }

        final baseY = padding + sy * scale;
        final baseX = padding + sx * scale;
        for (var dy = 0; dy < scale; dy++) {
          final rowOffset = (baseY + dy) * outW;
          for (var dx = 0; dx < scale; dx++) {
            final dstIdx = (rowOffset + baseX + dx) * 4;
            out[dstIdx] = v;
            out[dstIdx + 1] = v;
            out[dstIdx + 2] = v;
            out[dstIdx + 3] = 255;
          }
        }
      }
    }

    return (rgba: out, width: outW, height: outH);
  }
}

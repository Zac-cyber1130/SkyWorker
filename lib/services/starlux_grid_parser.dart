import 'dart:math' as math;
import 'dart:typed_data';

import '../models/calendar_event.dart';
import 'ocr_recognition_result.dart';

enum _BarColor {
  red,
  blue,
  green,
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

/// On-device parser for STARLUX monthly calendar roster screenshots.
///
/// Combines horizontal colored duty-bar detection on RGBA image pixels with
/// ML Kit word/line bounding boxes to map multi-day flight bars (e.g.
/// `JX804|NRT`, cross-week `JX032|SEA`) and duty codes (`DO`, `HDO`, `AIC`,
/// `CCD`, `MTM`, `SH06`) onto exact `YYYY-MM-DD` calendar dates.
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
    r'\b([A-Z]{2}\s?\d{2,4})(?:\s*[|/I1l]\s*[A-Z]{3})?\b',
    caseSensitive: false,
  );

  static final RegExp _dutyCodeRegex = RegExp(
    r'\b(HDO|DO|OFF|AIC|CCD|MTM|SH\d{2}|SBY|STBY|REST|TRN|RDO|AL|SL|PT\d)\b',
    caseSensitive: false,
  );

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
    DateTime? fallbackDate,
  }) {
    if (width < 140 || height < 140 || rgbaBytes.length < width * height * 4) {
      return null;
    }

    final bands = _findBarBands(rgbaBytes, width, height);
    if (bands.isEmpty) {
      return null;
    }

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
      width: width,
    );

    final weeks = buildMonthWeekDates(year, month);
    final alignedWeeks = _alignBandsToWeeks(
      bands: bands,
      weeks: weeks,
      textBoxes: textBoxes,
      width: width,
    );

    final colW = width / 7.0;
    final outputLines = <String>[];

    for (var i = 0; i < bands.length; i++) {
      final band = bands[i];
      final weekDates = alignedWeeks[i];
      final segments = _segmentBand(rgbaBytes, width, height, band);

      for (final seg in segments) {
        final expectedDay = (seg.colStart == seg.colEnd &&
                seg.colStart >= 0 &&
                seg.colStart < weekDates.length)
            ? weekDates[seg.colStart].day
            : null;
        final code = _extractCodeForSegment(
          band: band,
          segment: seg,
          colW: colW,
          textBoxes: textBoxes,
          expectedDay: expectedDay,
        );
        if (code == null || code.isEmpty) continue;

        for (var col = seg.colStart; col <= seg.colEnd; col++) {
          if (col < 0 || col >= weekDates.length) continue;
          final dateKey = CalendarEvent.formatDateKey(weekDates[col]);
          outputLines.add('$dateKey $code');
        }
      }
    }

    if (outputLines.isEmpty) {
      return null;
    }
    return outputLines.join('\n');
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
    required int width,
  }) {
    final colW = width / 7.0;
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
        final col = (box.boundingBox.center.dx / colW).floor().clamp(0, 6);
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
    required int width,
  }) {
    final bandDays = _extractBandDayNumbers(
      bands: bands,
      textBoxes: textBoxes,
      width: width,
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

  static _BarColor? _classifyPixel(int r, int g, int b) {
    // Ignore near-white and very light gray (calendar background & off-month cell tint ~230)
    if (r > 205 && g > 205 && b > 205) return null;
    // Dark crimson red (flight pairing bar)
    if (r > 100 && g < 60 && b < 60) return _BarColor.red;
    // Medium blue (AIC / training / office duty bar)
    if (b > 105 && r < 65 && g < 135) return _BarColor.blue;
    // Sage green (SH06 / SH15 standby bar)
    if (g > 100 && r < 145 && b < 135 && (g - r) > 12) return _BarColor.green;
    // Neutral gray bars: lightGray (DO / HDO ~165-185) and darkGray (CCD / MTM ~95-120)
    final maxC = math.max(r, math.max(g, b));
    final minC = math.min(r, math.min(g, b));
    if (maxC - minC <= 18) {
      if (r >= 135 && r <= 195) return _BarColor.lightGray;
      if (r >= 75 && r < 135) return _BarColor.darkGray;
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
    required int width,
  }) {
    if (bands.length == weeks.length) {
      return weeks;
    }

    final colW = width / 7.0;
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
        final col = (box.boundingBox.center.dx / colW).floor().clamp(0, 6);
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
    _BarBand band,
  ) {
    final colW = width / 7.0;
    final colColors = List<_BarColor?>.filled(7, null);

    // 1. Identify dominant bar color in each column (skipping outer margins)
    for (var c = 0; c < 7; c++) {
      final xStart = (c * colW + colW * 0.08).round().clamp(0, width - 1);
      final xEnd = ((c + 1) * colW - colW * 0.08).round().clamp(xStart, width - 1);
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
          color == _BarColor.green;
      while (canSpanMultiDay &&
          endCol + 1 < 7 &&
          colColors[endCol + 1] == color) {
        final boundaryX = ((endCol + 1) * colW).round();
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

  static String? _extractCodeForSegment({
    required _BarBand band,
    required _BarSegment segment,
    required double colW,
    required List<OcrTextBox> textBoxes,
    int? expectedDay,
  }) {
    final xMin = segment.colStart * colW - colW * 0.08;
    final xMax = (segment.colEnd + 1) * colW + colW * 0.08;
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
      );
      if (normalized != null) return normalized;
    }

    // Fallback for faint gray DO bars where OCR might miss white-on-gray text.
    if (segment.color == _BarColor.lightGray &&
        segment.colStart == segment.colEnd) {
      return 'DO';
    }
    return null;
  }

  static String? _normalizeBarCode(
    String raw, {
    required _BarColor color,
    int? expectedDay,
  }) {
    final upper = raw.toUpperCase().replaceAll(RegExp(r'\s+'), ' ').trim();

    // Common OCR digit/letter confusions for duty codes
    final dutyNormalized = upper
        .replaceAll(RegExp(r'\bD0\b'), 'DO')
        .replaceAll(RegExp(r'\bHD0\b'), 'HDO')
        .replaceAll(RegExp(r'\b0FF\b'), 'OFF');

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

    // For non-flight colored bars (gray DO/HDO/CCD/MTM, blue AIC, green SHxx),
    // always prioritize duty-code matching before flight-number patterns.
    if (color != _BarColor.red) {
      final dutyMatch = _dutyCodeRegex.firstMatch(dutyNormalized);
      if (dutyMatch != null) {
        return dutyMatch.group(1)!.replaceAll(RegExp(r'\s+'), '');
      }
    }

    final flightMatch = _flightCodeRegex.firstMatch(dutyNormalized);
    if (flightMatch != null) {
      final candidate = flightMatch.group(1)!.replaceAll(RegExp(r'\s+'), '');
      // Never treat DO/AL/SL + 2-digit day number as a flight code.
      if (!RegExp(r'^(DO|AL|SL)\d{1,2}$').hasMatch(candidate)) {
        return candidate;
      }
    }

    final dutyMatch = _dutyCodeRegex.firstMatch(dutyNormalized);
    if (dutyMatch != null) {
      return dutyMatch.group(1)!.replaceAll(RegExp(r'\s+'), '');
    }

    // Fallback: take compact alphanumeric token if 2..6 chars (e.g. custom airline code)
    final tokenMatch = RegExp(r'\b([A-Z]{2,4}\d{0,4})\b').firstMatch(
      dutyNormalized.split('|').first,
    );
    return tokenMatch?.group(1);
  }
}

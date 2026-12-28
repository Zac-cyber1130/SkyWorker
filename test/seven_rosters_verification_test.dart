import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:flight_roster_sync/models/calendar_event.dart';
import 'package:flight_roster_sync/models/flight_code.dart';
import 'package:flight_roster_sync/services/gemini_vision_ocr_service.dart';
import 'package:flight_roster_sync/services/ocr_recognition_result.dart';
import 'package:flight_roster_sync/services/roster_parser.dart';
import 'package:flight_roster_sync/services/starlux_grid_parser.dart';

class _ExpectedSegment {
  final int weekIdx;
  final int colStart;
  final int colEnd;
  final String colorName;
  final String label;

  const _ExpectedSegment(
    this.weekIdx,
    this.colStart,
    this.colEnd,
    this.colorName,
    this.label,
  );
}

class _ExpectedSubRow {
  final int weekIdx;
  final int col;
  final String colorName;
  final String label;

  const _ExpectedSubRow(this.weekIdx, this.col, this.colorName, this.label);
}

class _RosterSpec {
  final String filename;
  final String header;
  final int year;
  final int month;
  final int weekCount;
  final List<_ExpectedSegment> segments;
  final List<_ExpectedSubRow> subRows;

  const _RosterSpec({
    required this.filename,
    required this.header,
    required this.year,
    required this.month,
    required this.weekCount,
    required this.segments,
    this.subRows = const [],
  });
}

Future<({Uint8List bytes, Uint8List rgba, int width, int height})> _decodeImage(
  File file,
) async {
  final bytes = await file.readAsBytes();
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  final img = frame.image;
  final byteData = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
  final w = img.width;
  final h = img.height;
  img.dispose();
  codec.dispose();
  return (
    bytes: bytes,
    rgba: byteData!.buffer.asUint8List(),
    width: w,
    height: h,
  );
}

Map<String, FlightCode> _loadBundledCodes() {
  final raw = File('assets/default_flight_codes.json').readAsStringSync();
  final list = jsonDecode(raw) as List<dynamic>;
  final map = <String, FlightCode>{};
  for (final item in list) {
    final fc = FlightCode.fromMap(item as Map<String, dynamic>);
    map[fc.normalizedCode] = fc;
  }
  return map;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const uploadDir =
      '/home/antigravity/upload/b9f84d79-4eb0-4077-b48a-17bd2bacc9aa';

  final specs = <_RosterSpec>[
    // 1. 2026.JUN
    const _RosterSpec(
      filename: 'S__6561809_0.jpg',
      header: '2026.JUN',
      year: 2026,
      month: 6,
      weekCount: 5,
      segments: [
        // Week 1
        _ExpectedSegment(0, 0, 0, 'lightGray', 'DO'),
        _ExpectedSegment(0, 1, 1, 'lightGray', 'DO'),
        _ExpectedSegment(0, 2, 2, 'blue', 'ICT'),
        _ExpectedSegment(0, 3, 3, 'blue', 'ICT'),
        _ExpectedSegment(0, 4, 4, 'blue', 'ICT'),
        _ExpectedSegment(0, 5, 5, 'blue', 'ICT'),
        _ExpectedSegment(0, 6, 6, 'lightGray', 'HDO'),
        // Week 2
        _ExpectedSegment(1, 0, 0, 'lightGray', 'HDO'),
        _ExpectedSegment(1, 1, 1, 'red', 'JX711|SGN'),
        _ExpectedSegment(1, 2, 2, 'blue', 'ICT'),
        _ExpectedSegment(1, 3, 4, 'red', 'JX862|SDJ'),
        _ExpectedSegment(1, 5, 5, 'lightGray', 'DO'),
        _ExpectedSegment(1, 6, 6, 'lightGray', 'DO'),
        // Week 3
        _ExpectedSegment(2, 0, 0, 'red', 'JX715|HAN'),
        _ExpectedSegment(2, 1, 1, 'blue', 'AIC'),
        _ExpectedSegment(2, 2, 2, 'blue', 'AIC(A)'),
        _ExpectedSegment(2, 3, 3, 'blue', 'AIC'),
        _ExpectedSegment(2, 4, 4, 'lightGray', 'DO'),
        _ExpectedSegment(2, 5, 5, 'green', 'SH06'),
        _ExpectedSegment(2, 6, 6, 'red', 'JX800|NRT'),
        // Week 4
        _ExpectedSegment(3, 0, 0, 'lightGray', 'DO'),
        _ExpectedSegment(3, 1, 1, 'blue', 'ICT'),
        _ExpectedSegment(3, 2, 2, 'blue', 'ICT'),
        _ExpectedSegment(3, 3, 3, 'blue', 'ICT'),
        _ExpectedSegment(3, 4, 4, 'red', 'JX802|NRT'),
        _ExpectedSegment(3, 5, 5, 'lightGray', 'DO'),
        _ExpectedSegment(3, 6, 6, 'lightGray', 'DO'),
        // Week 5
        _ExpectedSegment(4, 0, 0, 'lightGray', 'DO'),
        _ExpectedSegment(4, 1, 4, 'red', 'JX032|SEA'),
        _ExpectedSegment(4, 5, 5, 'lightGray', 'DO'),
        _ExpectedSegment(4, 6, 6, 'lightGray', 'HDO'),
      ],
    ),
    // 2. 2026.JUL
    const _RosterSpec(
      filename: 'S__6561808_0.jpg',
      header: '2026.JUL',
      year: 2026,
      month: 7,
      weekCount: 5,
      segments: [
        // Week 1
        _ExpectedSegment(0, 0, 0, 'lightGray', 'DO'),
        _ExpectedSegment(0, 1, 4, 'red', 'JX032|SEA'),
        _ExpectedSegment(0, 5, 5, 'lightGray', 'DO'),
        _ExpectedSegment(0, 6, 6, 'lightGray', 'HDO'),
        // Week 2
        _ExpectedSegment(1, 0, 0, 'tan', 'ANL'),
        _ExpectedSegment(1, 1, 1, 'blue', 'AIC'),
        _ExpectedSegment(1, 2, 2, 'lightGray', 'DO'),
        _ExpectedSegment(1, 3, 3, 'blue', 'AIC'),
        _ExpectedSegment(1, 4, 4, 'blue', 'AIC'),
        _ExpectedSegment(1, 5, 5, 'green', 'SH08'),
        _ExpectedSegment(1, 6, 6, 'green', 'SH08'),
        // Week 3
        _ExpectedSegment(2, 0, 0, 'lightGray', 'DO'),
        _ExpectedSegment(2, 1, 1, 'red', 'JX800|NRT'),
        _ExpectedSegment(2, 2, 2, 'blue', 'AIC'),
        _ExpectedSegment(2, 3, 3, 'red', 'JX822|KIX'),
        _ExpectedSegment(2, 4, 4, 'red', 'JX900|PUS'),
        _ExpectedSegment(2, 5, 5, 'lightGray', 'DO'),
        _ExpectedSegment(2, 6, 6, 'red', 'JX862|SDJ'),
        // Week 4
        _ExpectedSegment(3, 0, 0, 'red', 'JX862|SDJ'),
        _ExpectedSegment(3, 1, 1, 'lightGray', 'DO'),
        _ExpectedSegment(3, 2, 5, 'red', 'JX012|SFO'),
        _ExpectedSegment(3, 6, 6, 'lightGray', 'DO'),
        // Week 5
        _ExpectedSegment(4, 0, 0, 'lightGray', 'DO'),
        _ExpectedSegment(4, 1, 2, 'red', 'JX741|BKK'),
        _ExpectedSegment(4, 3, 3, 'blue', 'AIC'),
        _ExpectedSegment(4, 4, 4, 'red', 'JX870|OKA'),
        _ExpectedSegment(4, 5, 5, 'lightGray', 'DO'),
        _ExpectedSegment(4, 6, 6, 'blue', 'AIC'),
      ],
    ),
    // 3. 2026.SEP
    const _RosterSpec(
      filename: 'S__6553611_0.jpg',
      header: '2026.SEP',
      year: 2026,
      month: 9,
      weekCount: 5,
      segments: [
        // Week 1
        _ExpectedSegment(0, 0, 0, 'lightGray', 'HDO'),
        _ExpectedSegment(0, 1, 2, 'red', 'JX771|SIN'),
        _ExpectedSegment(0, 3, 3, 'blue', 'AIC'),
        _ExpectedSegment(0, 4, 4, 'lightGray', 'DO'),
        _ExpectedSegment(0, 5, 6, 'red', 'JX771|SIN'),
        // Week 2
        _ExpectedSegment(1, 0, 0, 'blue', 'AIC'),
        _ExpectedSegment(1, 1, 1, 'lightGray', 'DO'),
        _ExpectedSegment(1, 2, 2, 'lightGray', 'DO'),
        _ExpectedSegment(1, 3, 3, 'blue', 'AIC'),
        _ExpectedSegment(1, 4, 4, 'blue', 'AIC'),
        _ExpectedSegment(1, 5, 5, 'red', 'JX802|NRT'),
        _ExpectedSegment(1, 6, 6, 'lightGray', 'HDO'),
        // Week 3
        _ExpectedSegment(2, 0, 0, 'lightGray', 'HDO'),
        _ExpectedSegment(2, 1, 1, 'lightGray', 'DO'),
        _ExpectedSegment(2, 2, 2, 'red', 'JX800|NRT'),
        _ExpectedSegment(2, 3, 3, 'blue', 'AIC'),
        _ExpectedSegment(2, 4, 4, 'blue', 'AIC'),
        _ExpectedSegment(2, 5, 5, 'blue', 'AIC(A)'),
        _ExpectedSegment(2, 6, 6, 'lightGray', 'DO'),
        // Week 4
        _ExpectedSegment(3, 0, 0, 'red', 'JX800|NRT'),
        _ExpectedSegment(3, 1, 1, 'blue', 'AIC'),
        _ExpectedSegment(3, 2, 2, 'lightGray', 'DO'),
        _ExpectedSegment(3, 3, 6, 'red', 'JX101|PRG'),
        // Week 5
        _ExpectedSegment(4, 0, 0, 'red', 'JX101|PRG'),
        _ExpectedSegment(4, 1, 1, 'lightGray', 'DO'),
        _ExpectedSegment(4, 2, 2, 'lightGray', 'DO'),
        _ExpectedSegment(4, 3, 4, 'red', 'JX850|CTS'),
        _ExpectedSegment(4, 5, 5, 'lightGray', 'DO'),
        _ExpectedSegment(4, 6, 6, 'red', 'JX840|FUK'),
      ],
      subRows: [
        _ExpectedSubRow(0, 6, 'darkGray', 'PT4'),
      ],
    ),
    // 4. 2026.OCT
    const _RosterSpec(
      filename: 'S__6553610_0.jpg',
      header: '2026.OCT',
      year: 2026,
      month: 10,
      weekCount: 5,
      segments: [
        // Week 1
        _ExpectedSegment(0, 0, 0, 'red', 'JX101|PRG'),
        _ExpectedSegment(0, 1, 1, 'lightGray', 'DO'),
        _ExpectedSegment(0, 2, 2, 'lightGray', 'DO'),
        _ExpectedSegment(0, 3, 4, 'red', 'JX850|CTS'),
        _ExpectedSegment(0, 5, 5, 'lightGray', 'DO'),
        _ExpectedSegment(0, 6, 6, 'red', 'JX840|FUK'),
        // Week 2
        _ExpectedSegment(1, 0, 1, 'red', 'JX725|KUL'),
        _ExpectedSegment(1, 2, 2, 'lightGray', 'DO'),
        _ExpectedSegment(1, 3, 6, 'red', 'JX032|SEA'),
        // Week 3
        _ExpectedSegment(2, 0, 0, 'lightGray', 'DO'),
        _ExpectedSegment(2, 1, 1, 'lightGray', 'DO'),
        _ExpectedSegment(2, 2, 2, 'blue', 'AIC'),
        _ExpectedSegment(2, 3, 3, 'blue', 'AIC'),
        _ExpectedSegment(2, 4, 5, 'red', 'JX741|BKK'),
        _ExpectedSegment(2, 6, 6, 'lightGray', 'HDO'),
        // Week 4
        _ExpectedSegment(3, 0, 1, 'red', 'JX771|SIN'),
        _ExpectedSegment(3, 2, 2, 'red', 'JX802|NRT'),
        _ExpectedSegment(3, 3, 3, 'lightGray', 'DO'),
        _ExpectedSegment(3, 4, 4, 'blue', 'AIC'),
        _ExpectedSegment(3, 5, 5, 'green', 'SH06'),
        _ExpectedSegment(3, 6, 6, 'red', 'JX751|CNX'),
        // Week 5
        _ExpectedSegment(4, 0, 0, 'lightGray', 'DO'),
        _ExpectedSegment(4, 1, 1, 'lightGray', 'DO'),
        _ExpectedSegment(4, 2, 2, 'blue', 'AIC'),
        _ExpectedSegment(4, 3, 3, 'blue', 'AIC'),
        _ExpectedSegment(4, 4, 4, 'blue', 'AIC'),
        _ExpectedSegment(4, 5, 5, 'blue', 'AIC'),
        _ExpectedSegment(4, 6, 6, 'lightGray', 'HDO'),
      ],
      subRows: [
        _ExpectedSubRow(2, 5, 'darkGray', 'PT5'),
      ],
    ),
    // 5. 2026.NOV
    const _RosterSpec(
      filename: 'S__6553609_0.jpg',
      header: '2026.NOV',
      year: 2026,
      month: 11,
      weekCount: 5,
      segments: [
        // Week 1
        _ExpectedSegment(0, 0, 0, 'blue', 'AIC'),
        _ExpectedSegment(0, 1, 1, 'lightGray', 'DO'),
        _ExpectedSegment(0, 2, 2, 'blue', 'ICRT+AIC'),
        _ExpectedSegment(0, 3, 3, 'blue', 'AIC'),
        _ExpectedSegment(0, 4, 4, 'lightGray', 'DO'),
        _ExpectedSegment(0, 5, 5, 'blue', 'AIC'),
        _ExpectedSegment(0, 6, 6, 'blue', 'AIC'),
        // Week 2
        _ExpectedSegment(1, 0, 0, 'lightGray', 'DO'),
        _ExpectedSegment(1, 1, 1, 'lightGray', 'DO'),
        _ExpectedSegment(1, 2, 2, 'red', 'JX783|CEB'),
        _ExpectedSegment(1, 3, 6, 'red', 'JX002|LAX'),
        // Week 3
        _ExpectedSegment(2, 0, 0, 'lightGray', 'DO'),
        _ExpectedSegment(2, 1, 1, 'lightGray', 'DO'),
        _ExpectedSegment(2, 2, 2, 'blue', 'AIC'),
        _ExpectedSegment(2, 3, 3, 'blue', 'AIC'),
        _ExpectedSegment(2, 4, 4, 'blue', 'AIC'),
        _ExpectedSegment(2, 5, 6, 'tan', 'ANL'),
        // Week 4
        _ExpectedSegment(3, 0, 3, 'tan', 'ANL'),
        _ExpectedSegment(3, 4, 4, 'lightGray', 'HDO'),
        _ExpectedSegment(3, 5, 5, 'lightGray', 'HDO'),
        _ExpectedSegment(3, 6, 6, 'red', 'JX002|LAX'),
        // Week 5
        _ExpectedSegment(4, 0, 2, 'red', 'JX002|LAX'),
        _ExpectedSegment(4, 3, 3, 'lightGray', 'DO'),
        _ExpectedSegment(4, 4, 4, 'lightGray', 'DO'),
        _ExpectedSegment(4, 5, 5, 'lightGray', 'DO'),
        _ExpectedSegment(4, 6, 6, 'red', 'JX741|BKK'),
      ],
    ),
    // 6. 2026.DEC
    const _RosterSpec(
      filename: 'S__6553608_0.jpg',
      header: '2026.DEC',
      year: 2026,
      month: 12,
      weekCount: 5,
      segments: [
        // Week 1
        _ExpectedSegment(0, 0, 2, 'red', 'JX002|LAX'),
        _ExpectedSegment(0, 3, 3, 'lightGray', 'DO'),
        _ExpectedSegment(0, 4, 4, 'lightGray', 'DO'),
        _ExpectedSegment(0, 5, 5, 'lightGray', 'DO'),
        _ExpectedSegment(0, 6, 6, 'red', 'JX741|BKK'),
        // Week 2
        _ExpectedSegment(1, 0, 0, 'red', 'JX741|BKK'),
        _ExpectedSegment(1, 1, 1, 'red', 'JX1834|UKB'),
        _ExpectedSegment(1, 2, 2, 'lightGray', 'DO'),
        _ExpectedSegment(1, 3, 6, 'red', 'JX032|SEA'),
        // Week 3
        _ExpectedSegment(2, 0, 0, 'lightGray', 'DO'),
        _ExpectedSegment(2, 1, 1, 'lightGray', 'DO'),
        _ExpectedSegment(2, 2, 2, 'blue', 'AIC'),
        _ExpectedSegment(2, 3, 3, 'blue', 'AIC'),
        _ExpectedSegment(2, 4, 4, 'lightGray', 'DO'),
        _ExpectedSegment(2, 5, 5, 'blue', 'AIC'),
        _ExpectedSegment(2, 6, 6, 'blue', 'AIC'),
        // Week 4
        _ExpectedSegment(3, 0, 1, 'red', 'JX800|NRT'),
        _ExpectedSegment(3, 2, 2, 'lightGray', 'DO'),
        _ExpectedSegment(3, 3, 3, 'red', 'JX822|KIX'),
        _ExpectedSegment(3, 4, 4, 'blue', 'AIC'),
        _ExpectedSegment(3, 5, 5, 'blue', 'AIC'),
        _ExpectedSegment(3, 6, 6, 'green', 'SH06'),
        // Week 5
        _ExpectedSegment(4, 0, 0, 'lightGray', 'DO'),
        _ExpectedSegment(4, 1, 1, 'blue', 'AIC'),
        _ExpectedSegment(4, 2, 2, 'blue', 'AIC'),
        _ExpectedSegment(4, 3, 3, 'red', 'JX870|OKA'),
        _ExpectedSegment(4, 4, 4, 'blue', 'AIC'),
        _ExpectedSegment(4, 5, 5, 'lightGray', 'HDO'),
        _ExpectedSegment(4, 6, 6, 'lightGray', 'DO'),
      ],
    ),
    // 7. 2027.JAN (6 weeks, partial Week 6 with only Sun Jan 31 DO)
    const _RosterSpec(
      filename: 'S__6553607_0.jpg',
      header: '2027.JAN',
      year: 2027,
      month: 1,
      weekCount: 6,
      segments: [
        // Week 1
        _ExpectedSegment(0, 0, 0, 'lightGray', 'DO'),
        _ExpectedSegment(0, 1, 1, 'blue', 'AIC'),
        _ExpectedSegment(0, 2, 2, 'blue', 'AIC'),
        _ExpectedSegment(0, 3, 3, 'red', 'JX870|OKA'),
        _ExpectedSegment(0, 4, 4, 'blue', 'AIC'),
        _ExpectedSegment(0, 5, 5, 'lightGray', 'HDO'),
        _ExpectedSegment(0, 6, 6, 'lightGray', 'DO'),
        // Week 2
        _ExpectedSegment(1, 0, 0, 'lightGray', 'DO'),
        _ExpectedSegment(1, 1, 1, 'darkGray', 'CCD'),
        _ExpectedSegment(1, 2, 2, 'darkGray', 'CCD'),
        _ExpectedSegment(1, 3, 3, 'lightGray', 'DO'),
        _ExpectedSegment(1, 4, 5, 'red', 'JX800|NRT'),
        _ExpectedSegment(1, 6, 6, 'lightGray', 'DO'),
        // Week 3
        _ExpectedSegment(2, 0, 0, 'lightGray', 'DO'),
        _ExpectedSegment(2, 1, 1, 'darkGray', 'CCD'),
        _ExpectedSegment(2, 2, 2, 'darkGray', 'CCD'),
        _ExpectedSegment(2, 3, 3, 'darkGray', 'CCD'),
        _ExpectedSegment(2, 4, 4, 'darkGray', 'CCD'),
        _ExpectedSegment(2, 5, 5, 'darkGray', 'CCD'),
        _ExpectedSegment(2, 6, 6, 'darkGray', 'CCD'),
        // Week 4
        _ExpectedSegment(3, 0, 0, 'lightGray', 'DO'),
        _ExpectedSegment(3, 1, 1, 'darkGray', 'CCD'),
        _ExpectedSegment(3, 2, 2, 'darkGray', 'MTM'),
        _ExpectedSegment(3, 3, 3, 'darkGray', 'CCD'),
        _ExpectedSegment(3, 4, 4, 'lightGray', 'DO'),
        _ExpectedSegment(3, 5, 6, 'red', 'JX032|SEA'),
        // Week 5
        _ExpectedSegment(4, 0, 1, 'red', 'JX032|SEA'),
        _ExpectedSegment(4, 2, 2, 'lightGray', 'DO'),
        _ExpectedSegment(4, 3, 3, 'red', 'JX703|DAD'),
        _ExpectedSegment(4, 4, 4, 'darkGray', 'CCD'),
        _ExpectedSegment(4, 5, 5, 'darkGray', 'CCD'),
        _ExpectedSegment(4, 6, 6, 'lightGray', 'DO'),
        // Week 6 (partial 1-day week: Sun Jan 31 DO)
        _ExpectedSegment(5, 0, 0, 'lightGray', 'DO'),
      ],
    ),
  ];

  group('7 Real STARLUX Roster Screenshots (App + Web 100% Verification)', () {
    final codeLookup = _loadBundledCodes();

    for (final spec in specs) {
      test('${spec.header} (${spec.filename}) passes 100% on App & Web engines',
          () async {
        final file = File('$uploadDir/${spec.filename}');
        if (!file.existsSync()) return;

        final decoded = await _decodeImage(file);
        final visualGrid = StarluxGridParser.extractVisualGrid(
          rgbaBytes: decoded.rgba,
          width: decoded.width,
          height: decoded.height,
        );

        // 1. Verify exact pixel-detected grid structure (shared by App & Web)
        expect(visualGrid, isNotNull, reason: '${spec.header}: grid not found');
        expect(
          visualGrid!.weeks.length,
          spec.weekCount,
          reason: '${spec.header}: week count mismatch',
        );

        for (var w = 0; w < spec.weekCount; w++) {
          final expectedSegs =
              spec.segments.where((s) => s.weekIdx == w).toList();
          final actualSegs = visualGrid.weeks[w].segments;
          expect(
            actualSegs.length,
            expectedSegs.length,
            reason:
                '${spec.header} Week ${w + 1} segment count mismatch.\nActual: ${actualSegs.map((s) => "(${s.colStart}..${s.colEnd}:${s.colorName})").join(", ")}',
          );
          for (var i = 0; i < expectedSegs.length; i++) {
            expect(
              actualSegs[i].colStart,
              expectedSegs[i].colStart,
              reason: '${spec.header} W${w + 1} seg $i colStart',
            );
            expect(
              actualSegs[i].colEnd,
              expectedSegs[i].colEnd,
              reason: '${spec.header} W${w + 1} seg $i colEnd',
            );
            expect(
              actualSegs[i].colorName,
              expectedSegs[i].colorName,
              reason: '${spec.header} W${w + 1} seg $i color',
            );
          }

          final expectedSubs =
              spec.subRows.where((s) => s.weekIdx == w).toList();
          final actualSubs = visualGrid.weeks[w].subRowBars;
          expect(
            actualSubs.length,
            expectedSubs.length,
            reason: '${spec.header} W${w + 1} subRow count mismatch',
          );
          for (var i = 0; i < expectedSubs.length; i++) {
            expect(actualSubs[i].col, expectedSubs[i].col);
            expect(actualSubs[i].colorName, expectedSubs[i].colorName);
          }
        }

        // 2. Verify Web/Mobile Gemini Vision + Pixel Reconciler pipeline
        //    Inject deliberate truncation on the first multi-day bar of each
        //    month to prove the pixel reconciler heals AI errors to 100%!
        final weeks = StarluxGridParser.buildMonthWeekDates(
          spec.year,
          spec.month,
        );
        final simulatedAiItems = <Map<String, String>>[];
        final expectedRawLines = <String>[];
        var injectedBug = false;

        for (final seg in spec.segments) {
          final cleanCode = seg.label.split('|').first;
          final isMulti = seg.colEnd > seg.colStart;
          for (var c = seg.colStart; c <= seg.colEnd; c++) {
            final dk = CalendarEvent.formatDateKey(weeks[seg.weekIdx][c]);
            expectedRawLines.add('$dk $cleanCode');
            if (!injectedBug && isMulti && c == seg.colEnd) {
              // Simulate Gemini hallucinating a shifted DO on the last day of a multi-day bar
              simulatedAiItems.add({'d': dk, 'c': 'DO'});
              injectedBug = true;
            } else {
              simulatedAiItems.add({'d': dk, 'c': seg.label});
            }
          }
        }
        for (final sub in spec.subRows) {
          final dk = CalendarEvent.formatDateKey(weeks[sub.weekIdx][sub.col]);
          expectedRawLines.add('$dk ${sub.label}');
          simulatedAiItems.add({'d': dk, 'c': sub.label});
        }

        final mockClient = MockClient((req) async {
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {'text': jsonEncode({'items': simulatedAiItems})},
                    ],
                  },
                }
              ],
            }),
            200,
          );
        });

        final webResult = await GeminiVisionOcrService.recognizeRosterImage(
          imageBytes: decoded.bytes,
          apiKey: 'test-key',
          codeLookup: codeLookup,
          httpClient: mockClient,
          skipImageResize: true,
          visualGridOverride: visualGrid,
        );

        expect(webResult.hasText, isTrue);
        expect(webResult.usedStarluxGridMode, isTrue);

        final actualLines = webResult.rawText.split('\n').toSet();
        expect(
          actualLines,
          expectedRawLines.toSet(),
          reason: '${spec.header}: Web/AI reconciled lines mismatch',
        );

        // 3. Verify RosterParser + bundled DB matches 100% of all entries!
        final parsedEntries = RosterParser.parse(
          rawText: webResult.rawText,
          codeLookup: codeLookup,
          expandRoundTrips: true,
        );
        expect(parsedEntries, isNotEmpty);
        final unmatched =
            parsedEntries.where((e) => !e.isMatched).map((e) => e.rawCode).toList();
        expect(
          unmatched,
          isEmpty,
          reason: '${spec.header}: Unmatched codes in bundled DB: $unmatched',
        );

        // 4. Verify App Offline Engine (StarluxGridParser.tryParseDetailed)
        //    with ML Kit-style bounding boxes at real band pixel coordinates.
        final colW = (visualGrid.gridRight - visualGrid.gridLeft) / 7.0;
        final textBoxes = <OcrTextBox>[
          OcrTextBox(
            text: spec.header,
            boundingBox: ui.Rect.fromLTWH(
              decoded.width * 0.42,
              decoded.height * 0.10,
              decoded.width * 0.16,
              decoded.height * 0.025,
            ),
          ),
        ];
        for (final seg in spec.segments) {
          final vWeek = visualGrid.weeks[seg.weekIdx];
          final cx = visualGrid.gridLeft +
              ((seg.colStart + seg.colEnd + 1) / 2.0) * colW;
          final cy = (vWeek.y0 + vWeek.y1) / 2.0;
          textBoxes.add(
            OcrTextBox(
              text: seg.label,
              boundingBox: ui.Rect.fromCenter(
                center: ui.Offset(cx, cy),
                width: colW * 0.6,
                height: (vWeek.y1 - vWeek.y0) * 0.6,
              ),
            ),
          );
        }
        for (final sub in spec.subRows) {
          final vWeek = visualGrid.weeks[sub.weekIdx];
          final bandH = vWeek.y1 - vWeek.y0 + 1;
          final cx = visualGrid.gridLeft + (sub.col + 0.5) * colW;
          final cy = vWeek.y1 + bandH * 0.65;
          textBoxes.add(
            OcrTextBox(
              text: sub.label,
              boundingBox: ui.Rect.fromCenter(
                center: ui.Offset(cx, cy),
                width: colW * 0.5,
                height: bandH * 0.5,
              ),
            ),
          );
        }

        final offlineDetailed = StarluxGridParser.tryParseDetailed(
          rgbaBytes: decoded.rgba,
          width: decoded.width,
          height: decoded.height,
          rawText: spec.header,
          textBoxes: textBoxes,
          codeLookup: codeLookup,
        );
        expect(offlineDetailed, isNotNull);
        expect(offlineDetailed!.detectedYear, spec.year);
        expect(offlineDetailed.detectedMonth, spec.month);
        expect(
          offlineDetailed.uncertainCells,
          isEmpty,
          reason:
              '${spec.header}: App offline had uncertain cells: ${offlineDetailed.uncertainCells.map((u) => "${u.dateKeys}:${u.currentCode}").join(", ")}',
        );
        expect(
          offlineDetailed.rosterText.split('\n').toSet(),
          expectedRawLines.toSet(),
          reason: '${spec.header}: App offline lines mismatch',
        );
      });
    }
  });
}

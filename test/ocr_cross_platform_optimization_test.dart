import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:flight_roster_sync/data/local_database.dart';
import 'package:flight_roster_sync/models/calendar_event.dart';
import 'package:flight_roster_sync/models/flight_code.dart';
import 'package:flight_roster_sync/services/ai_analysis_service.dart';
import 'package:flight_roster_sync/services/gemini_vision_ocr_service.dart';
import 'package:flight_roster_sync/services/roster_parser.dart';
import 'package:flight_roster_sync/services/starlux_grid_parser.dart';

void _fillRect(
  Uint8List rgba,
  int width,
  int height,
  int x0,
  int y0,
  int x1,
  int y1,
  int r,
  int g,
  int b,
) {
  final sx = x0.clamp(0, width - 1);
  final ex = x1.clamp(0, width - 1);
  final sy = y0.clamp(0, height - 1);
  final ey = y1.clamp(0, height - 1);
  for (var y = sy; y <= ey; y++) {
    for (var x = sx; x <= ex; x++) {
      final idx = (y * width + x) * 4;
      rgba[idx] = r;
      rgba[idx + 1] = g;
      rgba[idx + 2] = b;
      rgba[idx + 3] = 255;
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  const testLookup = <String, FlightCode>{
    'DO': FlightCode(code: 'DO', title: '休假 (DO)', isAllDay: true),
    'HDO': FlightCode(code: 'HDO', title: '國定／指定休假 (HDO)', isAllDay: true),
    'ICT': FlightCode(
      code: 'ICT',
      airline: '星宇航空',
      title: '地面訓練課程 (ICT)',
      origin: 'TPE',
      isAllDay: true,
    ),
    'AIC': FlightCode(
      code: 'AIC',
      airline: '星宇航空',
      title: '公司行政 / 訓練勤務 (AIC)',
      origin: 'TPE',
      startTime: '09:00',
      endTime: '17:00',
      duration: '8小時00分鐘',
    ),
    'SH06': FlightCode(
      code: 'SH06',
      airline: '星宇航空',
      title: '居家待命 (SH06)',
      origin: 'TPE',
      startTime: '06:00',
      endTime: '14:00',
      duration: '8小時00分鐘',
    ),
    'JX862': FlightCode(
      code: 'JX862',
      returnCode: 'JX863',
      airline: '星宇航空',
      title: '星宇航空 JX 862 (TPE → SDJ)',
      origin: 'TPE',
      destination: 'SDJ',
      startTime: '11:50',
      endTime: '16:15',
      duration: '3小時25分鐘',
    ),
    'JX863': FlightCode(
      code: 'JX863',
      airline: '星宇航空',
      title: '星宇航空 JX 863 (SDJ → TPE)',
      origin: 'SDJ',
      destination: 'TPE',
      startTime: '17:15',
      endTime: '20:10',
      duration: '3小時55分鐘',
    ),
    'JX032': FlightCode(
      code: 'JX032',
      returnCode: 'JX031',
      airline: '星宇航空',
      title: '星宇航空 JX 032 (TPE → SEA)',
      origin: 'TPE',
      destination: 'SEA',
      startTime: '20:30',
      endTime: '15:05',
      duration: '10小時35分鐘',
    ),
    'JX031': FlightCode(
      code: 'JX031',
      airline: '星宇航空',
      title: '星宇航空 JX 031 (SEA → TPE)',
      origin: 'SEA',
      destination: 'TPE',
      startTime: '23:45',
      endTime: '04:55(+2)',
      duration: '13小時10分鐘',
    ),
  };

  group('Cross-platform OCR optimization (ICT, AIC(A), pixel-verified spans)', () {
    test('bundled flight codes include ICT and it is NOT counted as an off day',
        () async {
      final db = LocalDatabase(customDbPath: inMemoryDatabasePath);
      addTearDown(() async => db.close());

      final codes = await db.getAllFlightCodes();
      final byCode = {for (final c in codes) c.normalizedCode: c};
      expect(byCode.containsKey('ICT'), isTrue);

      final ictEvent = CalendarEvent.fromFlightCode(
        date: DateTime(2026, 6, 2),
        flightCode: byCode['ICT']!,
      );
      expect(ictEvent.isOffDay, isFalse);

      final stats = AiAnalysisService.computeStats(
        year: 2026,
        month: 6,
        monthEvents: [ictEvent],
      );
      expect(stats.dutyStandbyDays, 1);
      expect(stats.flightLegs, 0);
      expect(stats.offDays, 0);
    });

    test(
        'RosterParser preserves ICT, parenthesized variants like AIC(A), and arbitrary new duty codes like SIM',
        () {
      const raw = '''
2026-06-02 ICT
2026-06-15 AIC
2026-06-16 AIC(A)
2026-06-17 SIM
''';
      final entries = RosterParser.parse(
        rawText: raw,
        codeLookup: testLookup,
        expandRoundTrips: true,
      );

      expect(entries.length, 4);
      expect(entries[0].rawCode, 'ICT');
      expect(entries[0].isMatched, isTrue);
      expect(entries[0].selected, isTrue);

      expect(entries[1].rawCode, 'AIC');
      expect(entries[1].isMatched, isTrue);

      // AIC(A) inherits AIC metadata while preserving AIC(A) code
      expect(entries[2].rawCode, 'AIC(A)');
      expect(entries[2].isMatched, isTrue);
      expect(entries[2].selected, isTrue);
      expect(entries[2].matchedCode?.normalizedCode, 'AIC(A)');
      expect(entries[2].matchedCode?.title, contains('AIC(A)'));

      // Unknown future duty code SIM is NOT silently dropped anymore
      expect(entries[3].rawCode, 'SIM');
      expect(entries[3].isMatched, isFalse);
      expect(entries[3].selected, isFalse);
    });

    test(
        'Pixel visual grid blueprint + reconciler heals truncated 2-day JX862|SDJ bar and preserves ICT & AIC(A)',
        () async {
      // Synthetic 700x900 5-week 2026.JUN STARLUX calendar image
      const w = 700;
      const h = 900;
      const colW = 100;
      final rgba = Uint8List(w * h * 4)..fillRange(0, w * h * 4, 255);
      const weekYs = [220, 355, 490, 625, 760];
      const barH = 22;

      void drawBar(int weekIdx, int cStart, int cEnd, int r, int g, int b) {
        final y0 = weekYs[weekIdx];
        final x0 = cStart * colW + 4;
        final x1 = (cEnd + 1) * colW - 5;
        _fillRect(rgba, w, h, x0, y0, x1, y0 + barH, r, g, b);
      }

      // Week 1: DO, DO, ICT, ICT, ICT, ICT, HDO
      drawBar(0, 0, 0, 175, 175, 175);
      drawBar(0, 1, 1, 175, 175, 175);
      for (var c = 2; c <= 5; c++) {
        drawBar(0, c, c, 12, 90, 152);
      }
      drawBar(0, 6, 6, 175, 175, 175);

      // Week 2: HDO, JX711, ICT, JX862|SDJ (CONTINUOUS 2-DAY RED col 3..4), DO, DO
      drawBar(1, 0, 0, 175, 175, 175);
      drawBar(1, 1, 1, 146, 12, 13);
      drawBar(1, 2, 2, 12, 90, 152);
      drawBar(1, 3, 4, 146, 12, 13); // Continuous 2-day red bar (Jun 10 - Jun 11)
      drawBar(1, 5, 5, 175, 175, 175);
      drawBar(1, 6, 6, 175, 175, 175);

      // Week 3: JX715, AIC, AIC(A), AIC, DO, SH06, JX800
      drawBar(2, 0, 0, 146, 12, 13);
      for (var c = 1; c <= 3; c++) {
        drawBar(2, c, c, 12, 90, 152);
      }
      drawBar(2, 4, 4, 175, 175, 175);
      drawBar(2, 5, 5, 108, 154, 114);
      drawBar(2, 6, 6, 146, 12, 13);

      // Week 4: DO, ICT, ICT, ICT, JX802, DO, DO
      drawBar(3, 0, 0, 175, 175, 175);
      for (var c = 1; c <= 3; c++) {
        drawBar(3, c, c, 12, 90, 152);
      }
      drawBar(3, 4, 4, 146, 12, 13);
      drawBar(3, 5, 5, 175, 175, 175);
      drawBar(3, 6, 6, 175, 175, 175);

      // Week 5: DO, JX032|SEA (CONTINUOUS 4-DAY RED col 1..4), DO, HDO
      drawBar(4, 0, 0, 175, 175, 175);
      drawBar(4, 1, 4, 146, 12, 13);
      drawBar(4, 5, 5, 175, 175, 175);
      drawBar(4, 6, 6, 175, 175, 175);

      final visualGrid = StarluxGridParser.extractVisualGrid(
        rgbaBytes: rgba,
        width: w,
        height: h,
      );
      expect(visualGrid, isNotNull);
      expect(visualGrid!.weeks.length, 5);

      final blueprint = visualGrid.toPromptBlueprint();
      expect(blueprint, contains('Wed-Thu=RED_2DAY_CONTINUOUS_BAR'));
      expect(blueprint, contains('Mon-Thu=RED_4DAY_CONTINUOUS_BAR'));

      // Simulate Gemini Vision making the EXACT error from the user's screenshot:
      // truncating Jun 10-11 JX862 into Jun 10 JX862 + Jun 11 DO!
      final mockClient = MockClient((req) async {
        // Verify blueprint was injected into Gemini prompt
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        final promptText =
            (body['contents'][0]['parts'][0]['text'] as String);
        expect(promptText, contains('RED_2DAY_CONTINUOUS_BAR'));

        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {
                      'text': jsonEncode({
                        'items': [
                          {'d': '2026-06-01', 'c': 'DO'},
                          {'d': '2026-06-02', 'c': 'ICT'},
                          {'d': '2026-06-03', 'c': 'ICT'},
                          {'d': '2026-06-04', 'c': 'ICT'},
                          {'d': '2026-06-05', 'c': 'ICT'},
                          {'d': '2026-06-06', 'c': 'HDO'},
                          {'d': '2026-06-07', 'c': 'HDO'},
                          {'d': '2026-06-09', 'c': 'ICT'},
                          // Hallucinated truncation: JX862 only on 6/10, DO on 6/11
                          {'d': '2026-06-10', 'c': 'JX862'},
                          {'d': '2026-06-11', 'c': 'DO'},
                          {'d': '2026-06-12', 'c': 'DO'},
                          {'d': '2026-06-13', 'c': 'DO'},
                          {'d': '2026-06-16', 'c': 'AIC(A)'},
                          {'d': '2026-06-29', 'c': 'JX032'},
                          {'d': '2026-06-30', 'c': 'JX032'},
                          {'d': '2026-07-01', 'c': 'JX032'},
                          {'d': '2026-07-02', 'c': 'JX032'},
                        ],
                      }),
                    }
                  ],
                },
              }
            ],
          }),
          200,
        );
      });

      final result = await GeminiVisionOcrService.recognizeRosterImage(
        imageBytes: Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]),
        apiKey: 'test-key',
        codeLookup: testLookup,
        httpClient: mockClient,
        skipImageResize: true,
        visualGridOverride: visualGrid,
      );

      expect(result.hasText, isTrue);
      expect(result.usedStarluxGridMode, isTrue);
      // Reconciler healed 2026-06-11 from DO -> JX862!
      expect(result.rawText, contains('2026-06-10 JX862'));
      expect(result.rawText, contains('2026-06-11 JX862'));
      expect(result.rawText, isNot(contains('2026-06-11 DO')));

      // Feed into RosterParser with round-trip expansion
      final entries = RosterParser.parse(
        rawText: result.rawText,
        codeLookup: testLookup,
        expandRoundTrips: true,
      );

      final byDate = <String, List<String>>{};
      for (final e in entries) {
        final dk = CalendarEvent.formatDateKey(e.date);
        byDate.putIfAbsent(dk, () => []).add(e.rawCode);
      }

      // Jun 10 = JX862 outbound, Jun 11 = JX863 return (NOT same-day + DO!)
      expect(byDate['2026-06-10'], ['JX862']);
      expect(byDate['2026-06-11'], ['JX863']);
      // All ICT days preserved
      expect(byDate['2026-06-02'], ['ICT']);
      expect(byDate['2026-06-09'], ['ICT']);
      // AIC(A) preserved
      expect(byDate['2026-06-16'], ['AIC(A)']);
    });

    test('real uploaded 2026.JUN screenshot pixel grid verification (if present)',
        () async {
      final file = File(
        '/home/antigravity/upload/1bb85d69-611f-489f-94fa-8293c297ecc2/image.png',
      );
      if (!file.existsSync()) return;

      final bytes = await file.readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final img = frame.image;
      final byteData = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      img.dispose();
      codec.dispose();

      final grid = StarluxGridParser.extractVisualGrid(
        rgbaBytes: byteData!.buffer.asUint8List(),
        width: img.width,
        height: img.height,
      );

      expect(grid, isNotNull);
      expect(grid!.weeks.length, 5);

      // Week 1: Tue..Fri (cols 2..5) are 4 separate 1-day blue bars (ICT)
      final w1BlueCols = grid.weeks[0].segments
          .where((s) => s.colorName == 'blue' && !s.isMultiDay)
          .map((s) => s.colStart)
          .toList();
      expect(w1BlueCols, [2, 3, 4, 5]);

      // Week 2: Wed..Thu (cols 3..4) is a SINGLE 2-day continuous RED bar (JX862|SDJ)
      final w2MultiRed = grid.weeks[1].segments
          .where((s) => s.colorName == 'red' && s.isMultiDay)
          .toList();
      expect(w2MultiRed.length, 1);
      expect(w2MultiRed.first.colStart, 3);
      expect(w2MultiRed.first.colEnd, 4);

      // Week 5: Mon..Thu (cols 1..4) is a SINGLE 4-day continuous RED bar (JX032|SEA)
      final w5MultiRed = grid.weeks[4].segments
          .where((s) => s.colorName == 'red' && s.isMultiDay)
          .toList();
      expect(w5MultiRed.length, 1);
      expect(w5MultiRed.first.colStart, 1);
      expect(w5MultiRed.first.colEnd, 4);
    });
  });
}

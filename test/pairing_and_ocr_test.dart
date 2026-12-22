import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:flight_roster_sync/data/local_database.dart';
import 'package:flight_roster_sync/models/calendar_event.dart';
import 'package:flight_roster_sync/models/flight_code.dart';
import 'package:flight_roster_sync/screens/calendar_screen.dart';
import 'package:flight_roster_sync/services/ai_analysis_service.dart';
import 'package:flight_roster_sync/services/ocr_service.dart';
import 'package:flight_roster_sync/services/roster_parser.dart';
import 'package:flight_roster_sync/state/roster_controller.dart';
import 'package:flight_roster_sync/theme/app_theme.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  const sampleLookup = <String, FlightCode>{
    'JX800': FlightCode(
      code: 'JX800',
      returnCode: 'JX801',
      airline: '星宇航空',
      title: '星宇航空 JX 800 (TPE → NRT)',
      origin: 'TPE',
      destination: 'NRT',
      startTime: '08:25',
      endTime: '12:35',
      duration: '3小時10分鐘',
    ),
    'JX801': FlightCode(
      code: 'JX801',
      airline: '星宇航空',
      title: '星宇航空 JX 801 (NRT → TPE)',
      origin: 'NRT',
      destination: 'TPE',
      startTime: '13:50',
      endTime: '16:55',
      duration: '4小時5分鐘',
    ),
    'JX032': FlightCode(
      code: 'JX032',
      returnCode: 'JX031',
      airline: '星宇航空',
      title: '星宇航空 JX 032 (TPE → SEA)',
      origin: 'TPE',
      destination: 'SEA',
      startTime: '20:00',
      endTime: '14:45',
      duration: '10小時45分鐘',
    ),
    'JX031': FlightCode(
      code: 'JX031',
      airline: '星宇航空',
      title: '星宇航空 JX 031 (SEA → TPE)',
      origin: 'SEA',
      destination: 'TPE',
      startTime: '00:10',
      endTime: '05:05',
      duration: '12小時55分鐘',
    ),
    'OFF': FlightCode(
      code: 'OFF',
      title: '休假 (OFF)',
      isAllDay: true,
    ),
  };

  group('RosterParser round-trip expansion & cross-boundary merge (P1/P3)', () {
    test('expands single-day flight with returnCode into same-day round trip',
        () {
      final entries = RosterParser.parse(
        rawText: '12/10 JX800',
        codeLookup: sampleLookup,
        fallbackYear: 2026,
        expandRoundTrips: true,
      );

      expect(entries.length, 2);
      expect(entries[0].rawCode, 'JX800');
      expect(entries[1].rawCode, 'JX801');
      expect(entries[0].displayDate, '12/10');
      expect(entries[1].displayDate, '12/10');
      expect(entries[0].pairingId, 'pair_2026-12-10_JX800');
      expect(entries[1].pairingId, 'pair_2026-12-10_JX800');
      expect(entries[0].legTag, '當日來回 · 去程');
      expect(entries[1].legTag, '當日來回 · 回程');
    });

    test('merges 2-day cross-week consecutive span into outbound + return', () {
      // 2026-12-05 is Saturday, 2026-12-06 is Sunday (cross-week boundary)
      const raw = '''
12/05 JX800
12/06 JX800
''';
      final entries = RosterParser.parse(
        rawText: raw,
        codeLookup: sampleLookup,
        fallbackYear: 2026,
        expandRoundTrips: true,
      );

      expect(entries.length, 2);
      expect(entries[0].rawCode, 'JX800');
      expect(entries[0].displayDate, '12/05');
      expect(entries[1].rawCode, 'JX801');
      expect(entries[1].displayDate, '12/06');
      expect(entries[0].pairingId, 'pair_2026-12-05_JX800');
      expect(entries[1].pairingId, 'pair_2026-12-05_JX800');
      expect(entries[0].pairingStartDate, '2026-12-05');
      expect(entries[0].pairingEndDate, '2026-12-06');
    });

    test('merges 3-day consecutive span into outbound + LAYOVER + return', () {
      const raw = '''
12/09 JX032
12/10 JX032
12/11 JX032
''';
      final entries = RosterParser.parse(
        rawText: raw,
        codeLookup: sampleLookup,
        fallbackYear: 2026,
        expandRoundTrips: true,
      );

      expect(entries.length, 3);
      expect(entries[0].rawCode, 'JX032');
      expect(entries[1].rawCode, 'LAYOVER');
      expect(entries[1].matchedCode?.title, '外站停留 (SEA)');
      expect(entries[2].rawCode, 'JX031');
      expect(entries.every((e) => e.pairingId == 'pair_2026-12-09_JX032'),
          isTrue);
      expect(entries[1].legTag, contains('外站停留'));

      // Verify stats calculation on expanded events
      final events = entries
          .map(
            (e) => CalendarEvent.fromFlightCode(
              date: e.date,
              flightCode: e.matchedCode!,
              pairingId: e.pairingId,
              pairingStartDate: e.pairingStartDate,
              pairingEndDate: e.pairingEndDate,
            ),
          )
          .toList();
      final stats = AiAnalysisService.computeStats(
        year: 2026,
        month: 12,
        monthEvents: events,
      );
      expect(stats.flightLegs, 2);
      expect(stats.totalFlightMinutes, 645 + 775);
      expect(stats.layoverDays, 2);
    });

    test('pairs explicit outbound + return without duplicating return leg', () {
      const raw = '''
12/01 JX800
12/02 JX801
12/03 OFF
''';
      final entries = RosterParser.parse(
        rawText: raw,
        codeLookup: sampleLookup,
        fallbackYear: 2026,
        expandRoundTrips: true,
      );

      expect(entries.length, 3);
      expect(entries[0].rawCode, 'JX800');
      expect(entries[1].rawCode, 'JX801');
      expect(entries[2].rawCode, 'OFF');
      expect(entries[0].pairingId, 'pair_2026-12-01_JX800');
      expect(entries[1].pairingId, 'pair_2026-12-01_JX800');
      expect(entries[2].pairingId, isEmpty);
    });

    test('merges cross-month and cross-year consecutive flights completely',
        () {
      const raw = '''
11/30 JX032
12/01 JX032
12/02 JX032
12/31 JX032
01/01 JX032
01/02 JX032
''';
      final entries = RosterParser.parse(
        rawText: raw,
        codeLookup: sampleLookup,
        fallbackYear: 2026,
        expandRoundTrips: true,
      );

      expect(entries.length, 6);

      // Cross-month: 2026-11-30 -> 2026-12-02
      expect(CalendarEvent.formatDateKey(entries[0].date), '2026-11-30');
      expect(entries[0].rawCode, 'JX032');
      expect(CalendarEvent.formatDateKey(entries[1].date), '2026-12-01');
      expect(entries[1].rawCode, 'LAYOVER');
      expect(CalendarEvent.formatDateKey(entries[2].date), '2026-12-02');
      expect(entries[2].rawCode, 'JX031');
      expect(entries[0].pairingId, 'pair_2026-11-30_JX032');
      expect(entries[2].pairingId, 'pair_2026-11-30_JX032');

      // Cross-year: 2026-12-31 -> 2027-01-02
      expect(CalendarEvent.formatDateKey(entries[3].date), '2026-12-31');
      expect(entries[3].rawCode, 'JX032');
      expect(CalendarEvent.formatDateKey(entries[4].date), '2027-01-01');
      expect(entries[4].rawCode, 'LAYOVER');
      expect(CalendarEvent.formatDateKey(entries[5].date), '2027-01-02');
      expect(entries[5].rawCode, 'JX031');
      expect(entries[3].pairingId, 'pair_2026-12-31_JX032');
      expect(entries[5].pairingId, 'pair_2026-12-31_JX032');
    });
  });

  group('OcrService no silent fallback sample (I2)', () {
    test('returns empty rawText with errorMessage on unsupported desktop platform',
        () async {
      final service = OcrService();
      final result = await service.recognizeImage('/tmp/nonexistent_roster.png');

      expect(result.rawText, isEmpty);
      expect(result.hasText, isFalse);
      expect(result.usedFallbackSample, isFalse);
      expect(result.errorMessage, isNotNull);
      expect(result.errorMessage, isNotEmpty);
    });
  });

  group('Import conflict modes (I6)', () {
    test('overwrite replaces existing date events while append preserves them',
        () async {
      final db = LocalDatabase(customDbPath: inMemoryDatabasePath);
      addTearDown(() async => db.close());

      final firstEvent = CalendarEvent.fromFlightCode(
        date: DateTime(2026, 12, 10),
        flightCode: sampleLookup['JX800']!,
      );
      await db.importCalendarEvents(
        [firstEvent],
        conflictMode: ImportConflictMode.overwrite,
      );

      final secondEvent = CalendarEvent.fromFlightCode(
        date: DateTime(2026, 12, 10),
        flightCode: sampleLookup['JX801']!,
      );

      // Append keeps both
      await db.importCalendarEvents(
        [secondEvent],
        conflictMode: ImportConflictMode.append,
      );
      var all = await db.getAllCalendarEvents();
      expect(all.length, 2);

      // Overwrite replaces existing events on that date
      final offEvent = CalendarEvent.fromFlightCode(
        date: DateTime(2026, 12, 10),
        flightCode: sampleLookup['OFF']!,
      );
      await db.importCalendarEvents(
        [offEvent],
        conflictMode: ImportConflictMode.overwrite,
      );
      all = await db.getAllCalendarEvents();
      expect(all.length, 1);
      expect(all.first.code, 'OFF');
    });
  });

  group('CalendarScreen two-line pairing display & full pairing details (P2)',
      () {
    testWidgets(
        'renders two-line outbound/return badge without overflow and displays full multi-day pairing details',
        (WidgetTester tester) async {
      final now = DateTime.now();
      final year = now.year;
      final month = now.month;
      final mStr = month.toString().padLeft(2, '0');

      final db = LocalDatabase(customDbPath: inMemoryDatabasePath);
      final controller = RosterController(database: db);
      addTearDown(() async {
        await tester.runAsync(() => db.close());
        controller.dispose();
      });

      await tester.runAsync(() async {
        await controller.initialize();
        await controller.enterCrewModeAnonymously();

        final rawText = '''
$mStr/10 JX800
$mStr/15 JX032
$mStr/16 JX032
$mStr/17 JX032
''';
        final expanded = RosterParser.parse(
          rawText: rawText,
          codeLookup: controller.flightCodeMap,
          fallbackYear: year,
          expandRoundTrips: true,
        );
        final events = expanded
            .map(
              (e) => CalendarEvent.fromFlightCode(
                date: e.date,
                flightCode: e.matchedCode!,
                pairingId: e.pairingId,
                pairingStartDate: e.pairingStartDate,
                pairingEndDate: e.pairingEndDate,
              ),
            )
            .toList();
        await controller.importEvents(
          events,
          conflictMode: ImportConflictMode.overwrite,
          autoSync: false,
        );
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(AppThemeStyle.starluxGold),
          home: CalendarScreen(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      // Same-day round-trip badge displays two lines: JX800\nJX801
      expect(find.text('JX800\nJX801'), findsOneWidget);
      // Multi-day layover cell displays 外站 SEA
      expect(find.text('外站 SEA'), findsOneWidget);

      // Tap day 16 (middle LAYOVER day) -> detail list shows entire 3-day pairing
      await tester.tap(find.text('16'));
      await tester.pumpAndSettle();

      expect(find.textContaining('整趟 $mStr/15 ➔ $mStr/17'), findsOneWidget);

      // Scroll down to bring lazily built SliverList detail cards into view
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -350));
      await tester.pumpAndSettle();

      expect(find.textContaining('外站停留 (SEA)'), findsOneWidget);
      expect(find.text('JX032'), findsWidgets);
      expect(find.text('JX031'), findsWidgets);
    });
  });
}

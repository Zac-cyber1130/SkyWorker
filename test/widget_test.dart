import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:flight_roster_sync/data/local_database.dart';
import 'package:flight_roster_sync/main.dart';
import 'package:flight_roster_sync/models/calendar_event.dart';
import 'package:flight_roster_sync/models/flight_code.dart';
import 'package:flight_roster_sync/services/ai_analysis_service.dart';
import 'package:flight_roster_sync/services/roster_parser.dart';
import 'package:flight_roster_sync/state/roster_controller.dart';
import 'package:flight_roster_sync/theme/app_theme.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('RosterParser', () {
    test('parses dates and matches known and unknown codes', () {
      const lookup = {
        'JX800': FlightCode(
          code: 'JX800',
          returnCode: 'JX801',
          airline: '星宇航空',
          title: '星宇航空 JX 800 (TPE → NRT)',
          origin: 'TPE',
          destination: 'NRT',
          startTime: '08:25',
          endTime: '12:35',
        ),
        'OFF': FlightCode(
          code: 'OFF',
          title: '休假 (OFF)',
          isAllDay: true,
        ),
      };

      const sample = '''
12/01 JX800|NRT
12/02 OFF
12/03 JX999
''';

      final entries = RosterParser.parse(
        rawText: sample,
        codeLookup: lookup,
        fallbackYear: 2026,
      );

      expect(entries.length, 3);
      expect(entries[0].displayDate, '12/01');
      expect(entries[0].rawCode, 'JX800');
      expect(entries[0].isMatched, isTrue);
      expect(entries[0].selected, isTrue);
      expect(entries[2].isMatched, isFalse);
    });
  });

  group('LocalDatabase & Round-Trip AI Stats', () {
    test('computes outbound+return hours, layover days, and aircraft duration formatting',
        () async {
      final db = LocalDatabase(customDbPath: inMemoryDatabasePath);
      final codes = await db.getAllFlightCodes();
      final jx032 = codes.firstWhere((c) => c.normalizedCode == 'JX032');
      final jx031 = codes.firstWhere((c) => c.normalizedCode == 'JX031');
      final jx800 = codes.firstWhere((c) => c.normalizedCode == 'JX800');
      final jx801 = codes.firstWhere((c) => c.normalizedCode == 'JX801');
      final off = codes.firstWhere((c) => c.normalizedCode == 'OFF');

      expect(jx032.normalizedReturnCode, 'JX031');
      expect(jx800.normalizedReturnCode, 'JX801');

      await db.importCalendarEvents(
        [
          CalendarEvent.fromFlightCode(date: DateTime(2026, 12, 9), flightCode: jx032),
          const CalendarEvent(
            dateKey: '2026-12-10',
            code: 'LAYOVER',
            title: '外站停留 (SEA)',
            destination: 'SEA',
            isAllDay: true,
          ),
          CalendarEvent.fromFlightCode(date: DateTime(2026, 12, 11), flightCode: jx031),
          CalendarEvent.fromFlightCode(date: DateTime(2026, 12, 20), flightCode: jx800),
          CalendarEvent.fromFlightCode(date: DateTime(2026, 12, 21), flightCode: jx801),
          CalendarEvent.fromFlightCode(date: DateTime(2026, 12, 22), flightCode: off),
        ],
        conflictMode: ImportConflictMode.overwrite,
      );

      final all = await db.getAllCalendarEvents();
      final stats = AiAnalysisService.computeStats(
        year: 2026,
        month: 12,
        monthEvents: all,
      );

      // Official STARLUX CSV durations:
      // JX032 (10h45m=645) + JX031 (12h55m=775) + JX800 (3h10m=190) + JX801 (4h05m=245) = 1855 min = 30h55m
      expect(stats.flightLegs, 4);
      expect(stats.totalFlightMinutes, 1855);
      expect(stats.layoverDays, 3);
      expect(stats.formattedLayoverHours, '72小時');
      expect(stats.offDays, 1);
      expect(
        MonthlyRosterStats.formatAircraftDuration(stats.aircraftMinutes['A350-900']!),
        '1天6小時55分',
      );
      expect(
        MonthlyRosterStats.formatAircraftDuration(190),
        '3小時10分',
      );

      await db.close();
    });
  });

  group('FlightRosterSyncApp widget flow', () {
    testWidgets(
        'starts on 飛行行事曆, views 飛行統計, and accesses 匯入當月班表 & 代碼資料庫 under 設定',
        (WidgetTester tester) async {
      final db = LocalDatabase(customDbPath: inMemoryDatabasePath);
      final controller = RosterController(database: db);
      await tester.runAsync(() => controller.initialize());

      await tester.pumpWidget(FlightRosterSyncApp(controller: controller));
      await tester.pumpAndSettle();

      // Default landing screen is 飛行行事曆
      expect(find.text('飛行行事曆'), findsWidgets);

      // Middle tab: 飛行統計 (with AI analysis)
      await tester.tap(find.text('飛行統計'));
      await tester.pumpAndSettle();
      expect(find.text('累積飛行時數'), findsOneWidget);
      await tester.drag(
        find.descendant(
          of: find.byType(ListView),
          matching: find.text('累積飛行時數'),
        ),
        const Offset(0, -300),
      );
      await tester.pumpAndSettle();
      expect(find.text('執飛機型時數統計'), findsOneWidget);
      expect(find.text('AI 分析當月班表'), findsOneWidget);

      // Right tab: 設定 (contains 6 items including 匯入當月班表)
      await tester.tap(find.text('設定'));
      await tester.pumpAndSettle();
      expect(find.text('匯入當月班表'), findsOneWidget);
      expect(find.text('代碼資料庫'), findsOneWidget);
      expect(find.text('介面風格'), findsOneWidget);
      expect(find.text('共享行事曆'), findsOneWidget);
      expect(find.text('連接 AI (API KEY)'), findsOneWidget);

      // Switch theme style via controller
      await tester.runAsync(
        () => controller.setThemeStyle(AppThemeStyle.chinaAirlinesBlue),
      );
      await tester.pumpAndSettle();
      expect(controller.themeStyle, AppThemeStyle.chinaAirlinesBlue);

      // Open 匯入當月班表 from Settings
      await tester.tap(find.text('匯入當月班表'));
      await tester.pumpAndSettle();
      expect(find.text('班表匯入與辨識'), findsOneWidget);

      await tester.tap(find.text('載入範例測試'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('存入內建行事曆'));
      await tester.pump();
      for (var i = 0;
          i < 40 &&
              (controller.events.isEmpty ||
                  find.byType(CircularProgressIndicator).evaluate().isNotEmpty);
          i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(controller.events.isNotEmpty, isTrue);

      await tester.runAsync(() => db.close());
      controller.dispose();
    });
  });
}

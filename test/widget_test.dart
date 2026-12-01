import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:flight_roster_sync/data/local_database.dart';
import 'package:flight_roster_sync/main.dart';
import 'package:flight_roster_sync/models/calendar_event.dart';
import 'package:flight_roster_sync/models/flight_code.dart';
import 'package:flight_roster_sync/services/roster_parser.dart';
import 'package:flight_roster_sync/state/roster_controller.dart';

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
12/01 JX800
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

      expect(entries[1].displayDate, '12/02');
      expect(entries[1].rawCode, 'OFF');
      expect(entries[1].isMatched, isTrue);

      expect(entries[2].displayDate, '12/03');
      expect(entries[2].rawCode, 'JX999');
      expect(entries[2].isMatched, isFalse);
      expect(entries[2].selected, isFalse);
    });
  });

  group('LocalDatabase', () {
    test('seeds default codes and handles overwrite vs append import', () async {
      final db = LocalDatabase(customDbPath: inMemoryDatabasePath);
      final codes = await db.getAllFlightCodes();
      expect(codes.any((c) => c.normalizedCode == 'JX800'), isTrue);
      expect(codes.any((c) => c.normalizedCode == 'OFF'), isTrue);

      final jx800 = codes.firstWhere((c) => c.normalizedCode == 'JX800');
      final off = codes.firstWhere((c) => c.normalizedCode == 'OFF');
      final day1 = DateTime(2026, 12, 1);

      await db.importCalendarEvents(
        [CalendarEvent.fromFlightCode(date: day1, flightCode: jx800)],
        conflictMode: ImportConflictMode.append,
      );

      final conflicts = await db.findConflictingDateKeys(['2026-12-01']);
      expect(conflicts, contains('2026-12-01'));

      // Append adds a second event on the same date
      await db.importCalendarEvents(
        [CalendarEvent.fromFlightCode(date: day1, flightCode: off)],
        conflictMode: ImportConflictMode.append,
      );
      expect((await db.getAllCalendarEvents()).length, 2);

      // Overwrite replaces existing events on that date
      await db.importCalendarEvents(
        [CalendarEvent.fromFlightCode(date: day1, flightCode: jx800)],
        conflictMode: ImportConflictMode.overwrite,
      );
      final afterOverwrite = await db.getAllCalendarEvents();
      expect(afterOverwrite.length, 1);
      expect(afterOverwrite.first.code, 'JX800');

      await db.close();
    });
  });

  group('FlightRosterSyncApp widget flow', () {
    testWidgets('loads sample roster, imports to calendar, and browses code DB',
        (WidgetTester tester) async {
      final db = LocalDatabase(customDbPath: inMemoryDatabasePath);
      final controller = RosterController(database: db);
      await tester.runAsync(() => controller.initialize());

      await tester.pumpWidget(FlightRosterSyncApp(controller: controller));
      await tester.pumpAndSettle();

      // Screen 1: Import Roster
      expect(find.text('班表匯入與辨識'), findsOneWidget);
      await tester.tap(find.text('載入範例測試'));
      await tester.pumpAndSettle();

      expect(find.text('JX800'), findsWidgets);
      await tester.scrollUntilVisible(
        find.text('未定義代碼（資料庫查無此項目）'),
        200,
      );
      expect(find.text('未定義代碼（資料庫查無此項目）'), findsOneWidget);

      // Save matched items to calendar
      await tester.tap(find.text('存入內建行事曆'));
      for (var i = 0; i < 30 && controller.events.isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(find.textContaining('已存入'), findsOneWidget);
      expect(controller.events.isNotEmpty, isTrue);

      // Screen 2: Built-in Calendar
      await tester.tap(find.text('內建行事曆'));
      await tester.pumpAndSettle();
      expect(find.text('飛行班表行事曆'), findsOneWidget);

      // Screen 3: Code Database
      await tester.tap(find.text('代碼資料庫'));
      await tester.pumpAndSettle();
      expect(find.text('代碼資料庫管理'), findsOneWidget);
      expect(find.text('AIC'), findsWidgets);
      await tester.enterText(find.byType(TextField), 'JX800');
      await tester.pumpAndSettle();
      expect(find.text('JX800'), findsWidgets);
      await tester.enterText(find.byType(TextField), 'OFF');
      await tester.pumpAndSettle();
      expect(find.text('休假 (OFF)'), findsOneWidget);

      await tester.runAsync(() => db.close());
      controller.dispose();
    });
  });
}

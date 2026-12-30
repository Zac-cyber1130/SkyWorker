import 'dart:convert';

import 'package:flight_roster_sync/data/local_database.dart';
import 'package:flight_roster_sync/models/calendar_event.dart';
import 'package:flight_roster_sync/models/flight_code.dart';
import 'package:flight_roster_sync/screens/calendar_screen.dart';
import 'package:flight_roster_sync/services/flight_code_ota_service.dart';
import 'package:flight_roster_sync/state/roster_controller.dart';
import 'package:flight_roster_sync/theme/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('FlightCodeOtaService & RosterController OTA merge', () {
    test('parses wrapped OTA manifest JSON and rejects undersized payloads',
        () {
      final payload = FlightCodeOtaService.parsePayload(
        {
          'version': 20270329,
          'season': '2027-S',
          'updatedAt': '2027-03-29T00:00:00Z',
          'notes': '2027 夏季班表',
          'codes': [
            {
              'code': 'JX800',
              'return_code': 'JX801',
              'airline': '星宇航空',
              'title': '星宇航空 JX 800 (TPE → NRT)',
              'origin': 'TPE',
              'destination': 'NRT',
              'start_time': '08:40',
              'end_time': '12:50',
              'duration': '3小時10分鐘',
            },
            {
              'code': 'JX999',
              'airline': '星宇航空',
              'title': '星宇航空 JX 999 (TPE → NEW)',
              'origin': 'TPE',
              'destination': 'NEW',
              'start_time': '10:00',
              'end_time': '14:00',
              'duration': '4小時00分鐘',
            },
          ],
        },
        minValidCodes: 2,
      );

      expect(payload.version, 20270329);
      expect(payload.season, '2027-S');
      expect(payload.codes, hasLength(2));
      expect(payload.codes.first.startTime, '08:40');

      expect(
        () => FlightCodeOtaService.parsePayload(
          {'version': 20270329, 'codes': []},
          minValidCodes: 10,
        ),
        throwsFormatException,
      );
    });

    test(
        'applies seasonal OTA update while preserving user-customized codes and skipping same version',
        () async {
      final db = LocalDatabase(
        customDbPath:
            '${inMemoryDatabasePath}_ota_test_${DateTime.now().microsecondsSinceEpoch}.db',
      );
      // Pre-seed a recent check timestamp so launch auto-check stays throttled
      // while we set up user edits, then test explicit forced seasonal update.
      await db.setSetting(
        'ota_flight_codes_checked_at',
        DateTime.now().toUtc().toIso8601String(),
      );
      var requestCount = 0;
      final mockClient = MockClient((request) async {
        requestCount++;
        return http.Response(
          jsonEncode({
            'version': 20270329,
            'season': '2027-S',
            'updatedAt': '2027-03-29T00:00:00Z',
            'codes': [
              {
                'code': 'JX800',
                'return_code': 'JX801',
                'airline': '星宇航空',
                'title': '星宇航空 JX 800 (TPE → NRT)',
                'origin': 'TPE',
                'destination': 'NRT',
                'start_time': '08:50',
                'end_time': '13:00',
                'duration': '3小時10分鐘',
              },
              {
                'code': 'JX802',
                'return_code': 'JX803',
                'airline': '星宇航空',
                'title': '星宇航空 JX 802 (TPE → NRT)',
                'origin': 'TPE',
                'destination': 'NRT',
                'start_time': '10:20',
                'end_time': '14:30',
                'duration': '3小時10分鐘',
              },
              {
                'code': 'JX950',
                'airline': '星宇航空',
                'title': '星宇航空 JX 950 (TPE → PRG)',
                'origin': 'TPE',
                'destination': 'PRG',
                'start_time': '23:10',
                'end_time': '06:30(+1)',
                'duration': '13小時20分鐘',
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final controller = RosterController(
        database: db,
        flightCodeOtaService: FlightCodeOtaService(
          remoteUrl: 'https://example.com/data/flight_codes.json',
          httpClient: mockClient,
          minValidCodes: 2,
        ),
      );
      await controller.initialize();

      // User customizes JX800 before OTA update.
      await controller.saveFlightCode(
        const FlightCode(
          code: 'JX800',
          airline: '星宇航空',
          title: '我的自訂 JX800',
          origin: 'TPE',
          destination: 'NRT',
          startTime: '07:00',
          endTime: '11:00',
          duration: '3小時00分鐘',
        ),
      );

      // Force OTA check (2027-S).
      final res1 = await controller.checkAndApplyFlightCodeOta(force: true);
      expect(res1.status, OtaSyncStatus.updated);
      expect(res1.version, 20270329);
      expect(res1.season, '2027-S');
      expect(res1.preservedCount, 1);
      expect(res1.updatedCount, 2);

      // JX800 kept user's custom time; JX802 updated; JX950 added.
      final byCode = {
        for (final fc in controller.flightCodes) fc.normalizedCode: fc,
      };
      expect(byCode['JX800']?.startTime, '07:00');
      expect(byCode['JX800']?.title, '我的自訂 JX800');
      expect(byCode['JX802']?.startTime, '10:20');
      expect(byCode['JX950']?.destination, 'PRG');

      // Second forced check on same version reports upToDate.
      final res2 = await controller.checkAndApplyFlightCodeOta(force: true);
      expect(res2.status, OtaSyncStatus.upToDate);

      // Non-forced check within 24h is skipped without extra network request.
      final countBeforeSkip = requestCount;
      final res3 = await controller.checkAndApplyFlightCodeOta(force: false);
      expect(res3.status, OtaSyncStatus.skipped);
      expect(requestCount, countBeforeSkip);

      controller.dispose();
    });

    test(
        'refreshMonthEventsFromRemote updates all flight events across the month from OTA + monthly flight_status',
        () async {
      final db = LocalDatabase(customDbPath: inMemoryDatabasePath);
      addTearDown(() async => db.close());

      final mockOtaClient = MockClient((req) async {
        return http.Response(
          jsonEncode({
            'version': 20261231,
            'season': '2026-W',
            'updatedAt': '2026-12-30T00:00:00Z',
            'codes': [
              {
                'code': 'JX870',
                'return_code': 'JX871',
                'airline': '星宇航空',
                'title': '星宇航空 JX 870 (TPE → OKA)',
                'origin': 'TPE',
                'origin_terminal': '1',
                'destination': 'OKA',
                'destination_terminal': 'I',
                'start_time': '11:45',
                'end_time': '14:20',
                'duration': '1小時35分鐘',
                'is_all_day': false,
                'notes': '機型：A321neo｜臺北市飛往沖繩（去程）',
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final mockStatusClient = MockClient((req) async {
        return http.Response(
          jsonEncode({
            'flights': {
              '2026-12-30|JX870': {
                'date': '2026-12-30',
                'code': 'JX870',
                'origin': 'TPE',
                'destination': 'OKA',
                'status': 'scheduled',
                'aircraft': 'A350-900',
              },
              '2026-12-31|JX870': {
                'date': '2026-12-31',
                'code': 'JX870',
                'origin': 'TPE',
                'destination': 'OKA',
                'status': 'scheduled',
                'aircraft': 'A330-900neo',
              },
            },
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final otaService = FlightCodeOtaService(
        httpClient: mockOtaClient,
        minValidCodes: 1,
      );
      final controller = RosterController(
        database: db,
        flightCodeOtaService: otaService,
      );
      await controller.initialize();
      for (final dateKey in ['2026-12-30', '2026-12-31']) {
        await controller.saveCalendarEvent(
          CalendarEvent(
            dateKey: dateKey,
            code: 'JX870',
            airline: '星宇航空',
            title: '星宇航空 JX 870 (TPE → OKA)',
            origin: 'TPE',
            originTerminal: '1',
            destination: 'OKA',
            destinationTerminal: 'I',
            startTime: '11:40',
            endTime: '14:15',
            duration: '1小時35分鐘',
            notes: '機型：A321neo｜臺北市飛往沖繩（去程）',
          ),
        );
      }

      final result = await controller.refreshMonthEventsFromRemote(
        DateTime(2026, 12, 1),
        statusHttpClient: mockStatusClient,
      );

      expect(result.success, isTrue);
      expect(result.updatedEvents, 2);
      expect(result.message, contains('已更新 12 月 2 筆行程資料'));

      final dec30 = controller.eventsForDate(DateTime(2026, 12, 30)).first;
      expect(dec30.startTime, '11:45');
      expect(dec30.endTime, '14:20');
      expect(dec30.notes, contains('機型：A350-900'));

      final dec31 = controller.eventsForDate(DateTime(2026, 12, 31)).first;
      expect(dec31.startTime, '11:45');
      expect(dec31.notes, contains('機型：A330-900neo'));

      controller.dispose();
    });

    testWidgets(
        'CalendarScreen renders 更新資料 button in crew mode and hides it in family mode',
        (WidgetTester tester) async {
      final db = LocalDatabase(customDbPath: inMemoryDatabasePath);
      final controller = RosterController(database: db);
      addTearDown(() async {
        await tester.runAsync(() => db.close());
        controller.dispose();
      });

      await tester.runAsync(() async {
        await db.setSetting('app_mode', 'crew');
        await controller.initialize();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(controller.themeStyle),
          home: CalendarScreen(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('更新資料'), findsOneWidget);

      await tester.runAsync(() async {
        await controller.switchAppMode(AppUserMode.family);
      });
      await tester.pumpAndSettle();

      expect(find.text('更新資料'), findsNothing);
    });
  });
}

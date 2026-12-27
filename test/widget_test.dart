import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:flight_roster_sync/data/local_database.dart';
import 'package:flight_roster_sync/main.dart';
import 'package:flight_roster_sync/models/calendar_event.dart';
import 'package:flight_roster_sync/models/flight_code.dart';
import 'package:flight_roster_sync/models/shared_subscription.dart';
import 'package:flight_roster_sync/services/ai_analysis_service.dart';
import 'package:flight_roster_sync/services/cloud_sync_service.dart';
import 'package:flight_roster_sync/services/roster_parser.dart';
import 'package:flight_roster_sync/services/secure_storage_service.dart';
import 'package:flight_roster_sync/state/roster_controller.dart';
import 'package:flight_roster_sync/theme/app_theme.dart';
import 'package:flight_roster_sync/utils/display_text.dart';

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

  group('CloudSyncService Invite Code & Verification', () {
    test('generates valid 6-char SKY-XXXXXX secure invite codes', () {
      final codes = List.generate(
        20,
        (_) => CloudSyncService.generateSecureInviteCode(),
      );
      for (final code in codes) {
        expect(CloudSyncService.isValidInviteCode(code), isTrue);
        expect(code.length, 10); // SKY- + 6 chars
      }
      expect(CloudSyncService.isValidInviteCode('SKY-ABCD'), isFalse);
      expect(CloudSyncService.isValidInviteCode('SKY-123456'), isFalse); // '1' excluded
    });

    test('publishAndVerifyRoster reports failure cleanly when remote backend is unconfigured', () async {
      final service = CloudSyncService();
      final result = await service.publishAndVerifyRoster(
        inviteCode: 'SKY-ABCDEF',
        ownerName: '測試組員',
        events: const [],
      );
      expect(result.success, isFalse);
      expect(result.verified, isFalse);
      expect(result.message, contains('手動補發佈'));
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

      // 2026-W STARLUX winter schedule durations:
      // JX032 (10h35m=635) + JX031 (13h10m=790) + JX800 (3h10m=190) + JX801 (4h05m=245) = 1860 min = 31h00m
      expect(stats.flightLegs, 4);
      expect(stats.totalFlightMinutes, 1860);
      expect(stats.layoverDays, 3);
      expect(stats.formattedLayoverHours, '72小時');
      expect(stats.offDays, 1);
      expect(
        MonthlyRosterStats.formatAircraftDuration(stats.aircraftMinutes['A350-900']!),
        '1天2小時55分',
      );
      expect(
        MonthlyRosterStats.formatAircraftDuration(190),
        '3小時10分',
      );

      await db.close();
    });
  });

  group('FlightRosterSyncApp widget flow', () {
    Future<void> waitForCondition(
      WidgetTester tester,
      bool Function() condition,
    ) async {
      await tester.pump();
      for (var i = 0; i < 40 && !condition(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    testWidgets(
        'onboarding chooses 組員模式, views 飛行統計, imports OCR roster with cloud upload prompt',
        (WidgetTester tester) async {
      final db = LocalDatabase(customDbPath: inMemoryDatabasePath);
      final controller = RosterController(database: db);
      addTearDown(() async {
        await tester.runAsync(() => db.close());
        controller.dispose();
      });

      await tester.runAsync(() => controller.initialize());

      expect(controller.needsOnboarding, isTrue);
      expect(
        CloudSyncService.isValidInviteCode(controller.ownerShareCode),
        isTrue,
      );

      await tester.pumpWidget(FlightRosterSyncApp(controller: controller));
      await tester.pumpAndSettle();

      // First launch shows onboarding with 組員模式 & 親友模式
      expect(find.text('SkyWorker'), findsOneWidget);
      expect(find.text('組員模式'), findsOneWidget);
      expect(find.text('親友模式'), findsOneWidget);

      // Choose 組員模式 -> Firebase Anonymous + direct Email register/login step
      await tester.tap(find.text('組員模式'));
      await tester.pumpAndSettle();
      expect(find.text('組員身分設定'), findsOneWidget);
      expect(find.text('匿名快速開始'), findsOneWidget);
      expect(find.text('註冊並綁定 Email'), findsOneWidget);

      // Start via Firebase Anonymous Auth (offline-safe)
      await tester.tap(find.text('匿名快速開始'));
      await waitForCondition(tester, () => controller.isCrewMode);

      expect(controller.isCrewMode, isTrue);

      // Test invite code reset/revocation
      final oldCode = controller.ownerShareCode;
      final newCode = await tester.runAsync(() => controller.resetOwnerInviteCode());
      expect(newCode, isNotNull);
      expect(CloudSyncService.isValidInviteCode(newCode!), isTrue);
      expect(newCode, isNot(equals(oldCode)));

      // Default landing screen is 飛行行事曆
      expect(find.text('飛行行事曆'), findsWidgets);

      // Middle tab: 飛行統計 (with AI analysis)
      await tester.tap(find.text('飛行統計'));
      await tester.pumpAndSettle();
      expect(find.text('累積飛時'), findsOneWidget);
      await tester.drag(
        find.descendant(
          of: find.byType(ListView),
          matching: find.text('累積飛時'),
        ),
        const Offset(0, -300),
      );
      await tester.pumpAndSettle();
      expect(find.text('執飛機型時數'), findsOneWidget);
      expect(find.text('AI 班表分析'), findsOneWidget);

      // Right tab: 設定
      await tester.tap(find.text('設定'));
      await tester.pumpAndSettle();
      expect(find.text('匯入當月班表'), findsOneWidget);
      expect(find.text('代碼資料庫'), findsOneWidget);
      expect(find.text('介面風格'), findsOneWidget);
      expect(find.text('使用模式'), findsOneWidget);
      expect(find.text('共享行事曆'), findsOneWidget);
      await tester.drag(find.byType(ListView).last, const Offset(0, -200));
      await tester.pumpAndSettle();
      expect(find.text('連接 AI (API KEY)'), findsOneWidget);
      await tester.drag(find.byType(ListView).last, const Offset(0, 200));
      await tester.pumpAndSettle();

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
      expect(find.text('選擇截圖'), findsOneWidget);
      expect(find.text('極速混合'), findsOneWidget);
      expect(find.text('純離線'), findsOneWidget);
      expect(find.text('AI 視覺'), findsOneWidget);
      expect(find.text('載入範例測試'), findsNothing);
      expect(find.text('貼上文字測試'), findsNothing);

      // Verify local import flow into calendar via RosterParser + controller
      final parsed = RosterParser.parse(
        rawText: '2026-12-01 JX800\n2026-12-02 DO',
        codeLookup: controller.flightCodeMap,
        expandRoundTrips: true,
      );
      await tester.runAsync(
        () => controller.importEvents(
          parsed
              .where((e) => e.isMatched)
              .map(
                (e) => CalendarEvent.fromFlightCode(
                  date: e.date,
                  flightCode: e.matchedCode!,
                ),
              )
              .toList(),
          conflictMode: ImportConflictMode.overwrite,
          autoSync: false,
        ),
      );
      await tester.pumpAndSettle();
      expect(controller.events.length, greaterThanOrEqualTo(3));
    });

    testWidgets(
        'onboarding chooses 親友模式 directly without login and shows manual sync controls',
        (WidgetTester tester) async {
      final db = LocalDatabase(customDbPath: inMemoryDatabasePath);
      final cloudSync = CloudSyncService();
      await cloudSync.publishRoster(
        inviteCode: 'SKY-ABCDEF',
        ownerName: '星宇機長',
        events: const [
          CalendarEvent(
            dateKey: '2026-12-05',
            code: 'JX800',
            title: '星宇航空 JX 800 (TPE → NRT)',
          ),
        ],
      );

      final controller = RosterController(
        database: db,
        cloudSync: cloudSync,
      );
      addTearDown(() async {
        await tester.runAsync(() => db.close());
        controller.dispose();
      });

      await tester.runAsync(() => controller.initialize());

      await tester.pumpWidget(FlightRosterSyncApp(controller: controller));
      await tester.pumpAndSettle();

      // Choose 親友模式 -> directly enters main calendar without login
      await tester.tap(find.text('親友模式'));
      await waitForCondition(tester, () => controller.isFamilyMode);
      expect(controller.isFamilyMode, isTrue);
      expect(find.text('尚未訂閱雲端班表'), findsOneWidget);

      // Subscribe to crew invite code
      await tester.runAsync(
        () => controller.subscribeByInviteCode('SKY-ABCDEF'),
      );
      await tester.pumpAndSettle();

      // Shows simplified title 飛行行事曆, subscribed owner chip, and manual sync button
      expect(find.text('飛行行事曆'), findsWidgets);
      expect(find.text('星宇機長'), findsOneWidget);
      expect(find.text('手動同步'), findsOneWidget);

      // Tap 手動同步 button
      await tester.tap(find.text('手動同步'));
      await waitForCondition(
        tester,
        () => !controller.isSyncingSubscriptions &&
            find.textContaining('已手動同步雲端班表').evaluate().isNotEmpty,
      );
      expect(find.textContaining('已手動同步雲端班表'), findsOneWidget);
    });

    testWidgets(
        'applies CJK golden-ratio typography scale and clamps extreme system text scaling to 1.12',
        (WidgetTester tester) async {
      final db = LocalDatabase(customDbPath: inMemoryDatabasePath);
      final controller = RosterController(database: db);
      addTearDown(() async {
        await tester.runAsync(() => db.close());
        controller.dispose();
      });

      await tester.runAsync(() => controller.initialize());

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(375, 812),
            textScaler: TextScaler.linear(1.6),
          ),
          child: FlightRosterSyncApp(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      final titleFinder = find.text('SkyWorker');
      expect(titleFinder, findsOneWidget);
      final ctx = tester.element(titleFinder);
      final theme = Theme.of(ctx);
      expect(theme.appBarTheme.titleTextStyle?.fontSize, 18);
      expect(theme.textTheme.titleLarge?.fontSize, 17.5);
      expect(theme.textTheme.titleMedium?.fontSize, 15);
      expect(theme.textTheme.titleSmall?.fontSize, 14);
      expect(theme.textTheme.bodyMedium?.fontSize, 13);
      expect(theme.textTheme.bodySmall?.fontSize, 12);

      // Extreme 1.6x OS accessibility font size is clamped cleanly to 1.12x
      final effectiveScale = MediaQuery.textScalerOf(ctx).scale(100);
      expect(effectiveScale, closeTo(112.0, 0.01));
    });

    test(
        'migrates legacy plaintext Gemini API key out of SQLite into flutter_secure_storage',
        () async {
      final db = LocalDatabase(customDbPath: inMemoryDatabasePath);
      final secure = SecureStorageService.inMemory();
      addTearDown(() async => db.close());

      // Simulate legacy plaintext key stored in SQLite app_settings
      await db.setSetting('gemini_api_key', 'AIzaLegacyPlaintextKey');

      final controller = RosterController(
        database: db,
        secureStorage: secure,
      );
      addTearDown(controller.dispose);

      await controller.initialize();

      // Key is migrated to encrypted secure storage and wiped from SQLite
      expect(controller.geminiApiKey, 'AIzaLegacyPlaintextKey');
      expect(await secure.readGeminiApiKey(), 'AIzaLegacyPlaintextKey');
      final rawSettings = await db.getAllSettings();
      expect(rawSettings.containsKey('gemini_api_key'), isFalse);

      // Saving a new key never writes plaintext back to SQLite
      await controller.setGeminiApiKey('AIzaNewSecureKey999');
      expect(controller.geminiApiKey, 'AIzaNewSecureKey999');
      expect(await secure.readGeminiApiKey(), 'AIzaNewSecureKey999');
      final updatedSettings = await db.getAllSettings();
      expect(updatedSettings.containsKey('gemini_api_key'), isFalse);
    });

    test(
        'family mode automatically syncs subscribed rosters once on app launch without realtime streams',
        () async {
      final db = LocalDatabase(customDbPath: inMemoryDatabasePath);
      final cloudSync = CloudSyncService();
      final secure = SecureStorageService.inMemory();
      addTearDown(() async => db.close());

      await db.setSetting('app_mode', 'family');
      await db.saveSubscription(
        const SharedSubscription(
          inviteCode: 'SKY-ABCDEF',
          ownerName: '舊資料',
          updatedAt: '2026-12-20T00:00:00Z',
          events: [
            CalendarEvent(
              dateKey: '2026-12-01',
              code: 'JX800',
              title: 'JX 800',
            ),
          ],
        ),
      );

      // Cloud has newer 2-event roster
      await cloudSync.publishRoster(
        inviteCode: 'SKY-ABCDEF',
        ownerName: '星宇機長',
        events: const [
          CalendarEvent(
            dateKey: '2026-12-01',
            code: 'JX800',
            title: 'JX 800',
          ),
          CalendarEvent(
            dateKey: '2026-12-02',
            code: 'JX801',
            title: 'JX 801',
          ),
        ],
      );

      final controller = RosterController(
        database: db,
        cloudSync: cloudSync,
        secureStorage: secure,
      );
      addTearDown(controller.dispose);

      await controller.initialize();
      // Wait briefly for unawaited one-time launch sync to complete
      for (var i = 0; i < 20 && controller.activeEvents.length < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }

      expect(controller.subscriptions.first.ownerName, '星宇機長');
      expect(controller.activeEvents.length, 2);
    });

    test(
        'CalendarEvent.fromMap handles Web double ids and replaceAllCalendarEvents avoids ID collisions',
        () async {
      final ev = CalendarEvent.fromMap({
        'id': 1.0,
        'date_key': '2027-01-05',
        'code': 'JX800',
        'title': '星宇航空 JX 800 (TPE → NRT)',
        'is_all_day': 0,
      });
      expect(ev.id, 1);
      expect(ev.isAllDay, isFalse);

      final db = LocalDatabase(customDbPath: inMemoryDatabasePath);
      addTearDown(() async => db.close());

      await db.saveCalendarEvent(
        const CalendarEvent(
          dateKey: '2026-12-01',
          code: 'OFF',
          title: '休假',
          isAllDay: true,
        ),
      );
      await db.replaceAllCalendarEvents([
        ev,
        const CalendarEvent(
          id: 1, // duplicate remote SQLite id must not cause UNIQUE error
          dateKey: '2027-01-06',
          code: 'JX801',
          title: '星宇航空 JX 801 (NRT → TPE)',
        ),
      ]);

      final stored = await db.getAllCalendarEvents();
      expect(stored.length, 2);
      expect(stored.first.dateKey, '2027-01-05');
      expect(stored.last.dateKey, '2027-01-06');
    });

    testWidgets(
        'About dialog displays AI API usage & model-training privacy notice',
        (WidgetTester tester) async {
      final db = LocalDatabase(customDbPath: inMemoryDatabasePath);
      final controller = RosterController(
        database: db,
        secureStorage: SecureStorageService.inMemory(),
      );
      addTearDown(() async {
        await tester.runAsync(() => db.close());
        controller.dispose();
      });

      await tester.runAsync(() async {
        await db.setSetting('app_mode', 'crew');
        await controller.initialize();
      });

      await tester.pumpWidget(FlightRosterSyncApp(controller: controller));
      await tester.pumpAndSettle();

      await tester.tap(find.text('設定'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).last, const Offset(0, -350));
      await tester.pumpAndSettle();

      await tester.tap(find.text('關於'));
      await tester.pumpAndSettle();

      expect(find.text('AI API 使用注意事項'), findsOneWidget);
      expect(find.textContaining('訓練 AI 模型'), findsOneWidget);
    });

    test('compactRosterTitle removes redundant airline and duplicated badge codes',
        () {
      expect(
        compactRosterTitle(
          title: '星宇航空 JX 800 (TPE → NRT)',
          code: 'JX800',
          airline: '星宇航空',
        ),
        'TPE → NRT',
      );
      expect(
        compactRosterTitle(
          title: '休假 (DO)',
          code: 'DO',
        ),
        '休假',
      );
      expect(
        compactRosterTitle(
          title: '外站停留 (SEA)',
          code: 'LAYOVER',
        ),
        '外站停留 (SEA)',
      );
    });

    testWidgets(
        'OnboardingScreen renders prominent inline error message when email/password fails',
        (WidgetTester tester) async {
      final db = LocalDatabase(customDbPath: inMemoryDatabasePath);
      final controller = RosterController(
        database: db,
        secureStorage: SecureStorageService.inMemory(),
      );
      addTearDown(() async {
        await tester.runAsync(() => db.close());
        controller.dispose();
      });

      await tester.runAsync(() => controller.initialize());
      await tester.pumpWidget(FlightRosterSyncApp(controller: controller));
      await tester.pumpAndSettle();

      await tester.tap(find.text('組員模式'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('登入帳號'));
      await tester.pumpAndSettle();

      // Enter valid email + short password -> inline validation error shown
      await tester.enterText(find.byType(TextField).at(0), 'pilot@test.com');
      await tester.enterText(find.byType(TextField).at(1), '123');
      await tester.tap(find.text('登入還原邀請碼'));
      await tester.pumpAndSettle();
      expect(find.text('密碼長度至少需 6 個字元'), findsOneWidget);

      // Valid length but unconfigured/failed auth -> inline error banner shown
      await tester.enterText(find.byType(TextField).at(1), 'wrongpass');
      await tester.tap(find.text('登入還原邀請碼'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.error_outline_rounded), findsOneWidget);
    });

    testWidgets(
        'Family Mode hides API Key settings & AI triggers, shows Option B notice, and syncs crew AI report from cloud',
        (WidgetTester tester) async {
      final sharedCloud = CloudSyncService();
      final now = DateTime.now();

      // 1. Crew publishes roster + monthly AI analysis to cloud
      final crewDb = LocalDatabase(customDbPath: inMemoryDatabasePath);
      final crewCtrl = RosterController(
        database: crewDb,
        cloudSync: sharedCloud,
        secureStorage: SecureStorageService.inMemory(),
      );
      addTearDown(() async {
        await tester.runAsync(() => crewDb.close());
        crewCtrl.dispose();
      });

      await tester.runAsync(() async {
        await crewDb.setSetting('app_mode', 'crew');
        await crewCtrl.initialize();
        await crewCtrl.updateShareProfile(displayName: '星宇機長', autoSync: false);
        await crewCtrl.publishMyRoster();
      });

      final inviteCode = crewCtrl.ownerShareCode;

      // 2. Family subscribes before crew has run AI analysis -> Option B notice shown
      final familyDb = LocalDatabase(customDbPath: inMemoryDatabasePath);
      final familyCtrl = RosterController(
        database: familyDb,
        cloudSync: sharedCloud,
        secureStorage: SecureStorageService.inMemory(),
      );
      addTearDown(() async {
        await tester.runAsync(() => familyDb.close());
        familyCtrl.dispose();
      });

      await tester.runAsync(() async {
        await familyDb.setSetting('app_mode', 'family');
        await familyCtrl.initialize();
        await familyCtrl.subscribeByInviteCode(inviteCode);
      });

      // Family controller rejects direct AI API calls
      await expectLater(
        () => familyCtrl.analyzeMonth(now.year, now.month),
        throwsA(isA<Exception>()),
      );

      await tester.pumpWidget(FlightRosterSyncApp(controller: familyCtrl));
      await tester.pumpAndSettle();

      // Calendar AppBar AI sparkle button is hidden in Family Mode
      expect(find.byTooltip('AI 當月班表分析'), findsNothing);

      // Settings hides 連接 AI (API KEY) in Family Mode
      await tester.tap(find.text('設定'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).last, const Offset(0, -350));
      await tester.pumpAndSettle();
      expect(find.text('連接 AI (API KEY)'), findsNothing);

      // FlightStats hides 開始分析 & API key prompt, shows Option B notice
      await tester.tap(find.text('飛行統計'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).first, const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(find.text('開始分析'), findsNothing);
      expect(find.text('重新分析本月班表'), findsNothing);
      expect(find.textContaining('組員尚未分享本月 AI 分析報告'), findsOneWidget);

      // 3. Crew saves AI analysis & publishes -> Family refreshes and sees synced report read-only
      final sampleStats = MonthlyRosterStats(
        year: now.year,
        month: now.month,
        flightDays: 5,
        flightLegs: 8,
        offDays: 4,
        dutyStandbyDays: 1,
        layoverDays: 2,
        totalFlightMinutes: 1200,
        aircraftMinutes: const {'A350-900': 1200},
        destinations: const ['NRT', 'SEA'],
      );
      final crewAi = AiAnalysisResult(
        usedGemini: true,
        usedGoogleSearch: true,
        stats: sampleStats,
        summaryText: '本月飛行準點穩定',
        delaySummary: '已執飛準點率 95%，飛行順暢',
        onTimeRateLabel: '95%',
        completedFlightMinutes: 600,
        completedAircraftMinutes: const {'A350-900': 600},
        upcomingFlights: const [
          UpcomingFlightAdvice(
            date: '12/28',
            flightCode: 'JX800',
            route: 'TPE → NRT',
            destinationCity: '東京成田',
            weather: '晴時多雲 4°C–11°C',
            clothingAdvice: '建議洋蔥式穿搭加防風大衣',
          ),
        ],
        analyzedAtIso: now.toIso8601String(),
      );

      await tester.runAsync(() async {
        await crewCtrl.saveCachedAiAnalysis(now.year, now.month, crewAi);
        await crewCtrl.publishMyRoster();
        await familyCtrl.refreshSubscriptions();
      });
      await tester.pumpAndSettle();

      // Family sees synced two-card report without any run button
      expect(find.text('開始分析'), findsNothing);
      expect(find.text('重新分析本月班表'), findsNothing);
      expect(find.text('本月已執飛航班'), findsOneWidget);
      expect(find.text('本月未執飛航班'), findsOneWidget);
      expect(find.textContaining('95%'), findsWidgets);
    });

    testWidgets(
        'syncSelfAiAnalysesToCloud merges safely when autoCloudSync is off, survives empty roster republish, and shows synced-month jump chips in Family Mode',
        (WidgetTester tester) async {
      final sharedCloud = CloudSyncService();
      final now = DateTime.now();
      final nextMonth = DateTime(now.year, now.month + 1, 1);
      final nextLabel =
          '${nextMonth.year}年${nextMonth.month.toString().padLeft(2, '0')}月';

      final crewDb = LocalDatabase(customDbPath: inMemoryDatabasePath);
      final crewCtrl = RosterController(
        database: crewDb,
        cloudSync: sharedCloud,
        secureStorage: SecureStorageService.inMemory(),
      );
      final familyDb = LocalDatabase(customDbPath: inMemoryDatabasePath);
      final familyCtrl = RosterController(
        database: familyDb,
        cloudSync: sharedCloud,
        secureStorage: SecureStorageService.inMemory(),
      );
      addTearDown(() async {
        await tester.runAsync(() => crewDb.close());
        await tester.runAsync(() => familyDb.close());
        crewCtrl.dispose();
        familyCtrl.dispose();
      });

      final nextMonthAi = AiAnalysisResult(
        usedGemini: true,
        usedGoogleSearch: true,
        stats: MonthlyRosterStats(
          year: nextMonth.year,
          month: nextMonth.month,
          flightDays: 4,
          flightLegs: 6,
          offDays: 5,
          dutyStandbyDays: 1,
          layoverDays: 1,
          totalFlightMinutes: 900,
          aircraftMinutes: const {'A330-900neo': 900},
          destinations: const ['KIX'],
        ),
        summaryText: '下月大阪班表已分析',
        delaySummary: '準點率 98%',
        onTimeRateLabel: '98%',
        completedFlightMinutes: 300,
        completedAircraftMinutes: const {'A330-900neo': 300},
        upcomingFlights: const [
          UpcomingFlightAdvice(
            date: '01/10',
            flightCode: 'JX820',
            route: 'TPE → KIX',
            destinationCity: '大阪關西',
            weather: '晴朗 6°C–12°C',
            clothingAdvice: '保暖大衣與圍巾',
          ),
        ],
        analyzedAtIso: now.toIso8601String(),
      );

      await tester.runAsync(() async {
        await crewDb.setSetting('app_mode', 'crew');
        await crewCtrl.initialize();
        // Turn autoCloudSync OFF to verify syncSelfAiAnalysesToCloud still uploads
        await crewCtrl.updateShareProfile(displayName: '星宇機長', autoSync: false);
        await crewCtrl.saveCachedAiAnalysis(
          nextMonth.year,
          nextMonth.month,
          nextMonthAi,
        );
        final uploaded = await crewCtrl.syncSelfAiAnalysesToCloud();
        expect(uploaded, isTrue);

        // Simulate a second device republishing roster with empty aiAnalyses
        await sharedCloud.publishRoster(
          inviteCode: crewCtrl.ownerShareCode,
          ownerName: '星宇機長',
          events: const [],
          aiAnalyses: const {},
        );

        await familyDb.setSetting('app_mode', 'family');
        await familyCtrl.initialize();
        await familyCtrl.subscribeByInviteCode(crewCtrl.ownerShareCode);
      });

      await tester.pumpWidget(FlightRosterSyncApp(controller: familyCtrl));
      await tester.pumpAndSettle();

      await tester.tap(find.text('飛行統計'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).first, const Offset(0, -450));
      await tester.pumpAndSettle();

      // Current month has no AI, so Option B notice + quick sync + nextMonth chip are visible
      expect(find.text('立即同步雲端'), findsOneWidget);
      expect(find.text(nextLabel), findsOneWidget);

      // Tapping the synced-month chip jumps to nextMonth and renders the synced AI report
      await tester.tap(find.text(nextLabel));
      await tester.pumpAndSettle();
      expect(find.text('本月已執飛航班'), findsOneWidget);
      expect(find.text('本月未執飛航班'), findsOneWidget);
      expect(find.textContaining('98%'), findsWidgets);
    });
  });
}

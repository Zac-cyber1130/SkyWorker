import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:flight_roster_sync/data/local_database.dart';
import 'package:flight_roster_sync/main.dart';
import 'package:flight_roster_sync/models/calendar_event.dart';
import 'package:flight_roster_sync/models/flight_code.dart';
import 'package:flight_roster_sync/services/ai_analysis_service.dart';
import 'package:flight_roster_sync/services/cloud_sync_service.dart';
import 'package:flight_roster_sync/services/gemini_vision_ocr_service.dart';
import 'package:flight_roster_sync/services/ocr_recognition_result.dart';
import 'package:flight_roster_sync/services/roster_parser.dart';
import 'package:flight_roster_sync/services/starlux_grid_parser.dart';
import 'package:flight_roster_sync/state/roster_controller.dart';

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
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('iOS feedback fix #1 & #2 & #3: Compact nav, direct Email auth & logout',
      () {
    test('formats FirebaseAuthException invalid-credential into clear Chinese',
        () {
      final err = FirebaseAuthException(code: 'invalid-credential');
      final msg = CloudSyncService.formatAuthError(err);
      expect(msg, contains('帳號或密碼錯誤'));
      expect(msg, contains('註冊 Email'));
      expect(msg, isNot(contains('malformed')));

      final webErr = FirebaseAuthException(
        code: 'unknown',
        message: 'INVALID_LOGIN_CREDENTIALS',
      );
      expect(
        CloudSyncService.formatAuthError(webErr),
        contains('帳號或密碼錯誤'),
      );

      final regWrongPwd = CloudSyncService.formatAuthError(
        FirebaseAuthException(code: 'wrong-password'),
        isRegistering: true,
      );
      expect(regWrongPwd, contains('密碼錯誤'));
    });

    testWidgets(
        'renders compact NavigationBar height and logout button next to 組員模式 inside 使用模式',
        (WidgetTester tester) async {
      final db = LocalDatabase(customDbPath: inMemoryDatabasePath);
      final controller = RosterController(database: db);
      addTearDown(() async {
        await tester.runAsync(() => db.close());
        controller.dispose();
      });

      await tester.runAsync(() async {
        await db.setSetting('app_mode', 'crew');
        await db.setSetting('owner_email', 'pilot@starlux.test');
        await db.importCalendarEvents(
          const [
            CalendarEvent(
              dateKey: '2027-01-07',
              code: 'JX804',
              title: '星宇航空 JX 804 (TPE → NRT)',
            ),
          ],
          conflictMode: ImportConflictMode.overwrite,
        );
        await controller.initialize();
      });

      expect(controller.isCrewMode, isTrue);
      expect(controller.isEmailVerified, isTrue);

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(393, 852),
            padding: EdgeInsets.only(top: 59, bottom: 34),
          ),
          child: FlightRosterSyncApp(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      // Fix #1: NavigationBar uses height 60 (with slim top padding) and NEVER
      // re-inserts the 59pt top status-bar safe area above the icons!
      expect(find.text('飛行行事曆'), findsWidgets);
      final navBarFinder = find.byType(NavigationBar);
      final navBar = tester.widget<NavigationBar>(navBarFinder);
      expect(navBar.height, 60);
      expect(tester.getSize(navBarFinder).height, 60);

      // Fix #3: Open 設定 -> 使用模式 -> Logout button right beside 組員模式
      await tester.tap(find.text('設定'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('使用模式'));
      await tester.pumpAndSettle();

      expect(find.text('組員模式'), findsOneWidget);
      expect(find.text('登出'), findsOneWidget);

      await tester.tap(find.text('登出'));
      await tester.pumpAndSettle();
      expect(find.text('登出 Email 帳號'), findsOneWidget);

      await tester.tap(find.text('確定登出'));
      await tester.pump();
      for (var i = 0; i < 40 && !controller.needsOnboarding; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();

      // Signed out cleanly back to onboarding while preserving local events
      expect(controller.needsOnboarding, isTrue);
      expect(controller.isEmailVerified, isFalse);
      expect(controller.ownerEmail, isEmpty);
      expect(controller.events.length, 1);
      expect(find.text('SkyWorker'), findsOneWidget);

      // Fix #2: Direct Email register/login toggle available on OnboardingScreen
      await tester.tap(find.text('組員模式'));
      await tester.pumpAndSettle();
      expect(find.text('註冊 Email'), findsOneWidget);
      expect(find.text('登入帳號'), findsOneWidget);
      expect(find.text('註冊並綁定 Email'), findsOneWidget);

      await tester.tap(find.text('登入帳號'));
      await tester.pumpAndSettle();
      expect(find.text('登入還原邀請碼'), findsOneWidget);
    });
  });

  group('iOS feedback fix #4: On-device STARLUX grid OCR & HDO/CCD/MTM codes',
      () {
    test('bundled flight codes include HDO, CCD, and MTM', () async {
      final db = LocalDatabase(customDbPath: inMemoryDatabasePath);
      addTearDown(() async => db.close());

      final codes = await db.getAllFlightCodes();
      final byCode = {for (final c in codes) c.normalizedCode: c};
      expect(byCode.containsKey('HDO'), isTrue);
      expect(byCode.containsKey('CCD'), isTrue);
      expect(byCode.containsKey('MTM'), isTrue);

      final hdoEv = CalendarEvent.fromFlightCode(
        date: DateTime(2027, 1, 1),
        flightCode: byCode['HDO']!,
      );
      final ccdEv = CalendarEvent.fromFlightCode(
        date: DateTime(2027, 1, 4),
        flightCode: byCode['CCD']!,
      );
      expect(hdoEv.isOffDay, isTrue);
      expect(ccdEv.isOffDay, isFalse);
    });

    test(
        'parses 6-week 2027.JAN STARLUX calendar grid including cross-week JX032|SEA, 2-day JX804|NRT, HDO/CCD/MTM, and partial Week 6',
        () async {
      // Synthetic 700x1000 image matching real 2027.JAN STARLUX screenshot layout
      const w = 700;
      const h = 1000;
      const colW = 100;
      final rgba = Uint8List(w * h * 4);
      // White background
      for (var i = 0; i < rgba.length; i += 4) {
        rgba[i] = 255;
        rgba[i + 1] = 255;
        rgba[i + 2] = 255;
        rgba[i + 3] = 255;
      }

      // 6 week row Y positions (pitch = 128px, bar height = 22px)
      const weekYs = [250, 378, 506, 634, 762, 890];
      const barH = 22;

      final boxes = <OcrTextBox>[
        const OcrTextBox(text: '2027.JAN', boundingBox: Rect.fromLTWH(300, 70, 100, 24)),
      ];

      void drawBar(
        int weekIdx,
        int cStart,
        int cEnd,
        int r,
        int g,
        int b,
        String label,
      ) {
        final y0 = weekYs[weekIdx];
        final x0 = cStart * colW + 4;
        final x1 = (cEnd + 1) * colW - 5;
        _fillRect(rgba, w, h, x0, y0, x1, y0 + barH, r, g, b);
        boxes.add(
          OcrTextBox(
            text: label,
            boundingBox: Rect.fromLTWH(
              (x0 + x1) / 2 - 20,
              y0 + 3,
              40,
              16,
            ),
          ),
        );
      }

      // Colors matching actual STARLUX screenshot S__37584900_0.jpg
      // lightGray=(168,168,168), darkGray=(101,101,101), blue=(12,90,152), red=(146,12,13)
      // Week 1 (2026-12-27 .. 2027-01-02)
      drawBar(0, 0, 0, 168, 168, 168, 'DO');
      drawBar(0, 1, 1, 12, 90, 152, 'AIC');
      drawBar(0, 2, 2, 12, 90, 152, 'AIC');
      drawBar(0, 3, 3, 146, 12, 13, 'JX870|OKA');
      drawBar(0, 4, 4, 12, 90, 152, 'AIC');
      drawBar(0, 5, 5, 168, 168, 168, 'HDO');
      drawBar(0, 6, 6, 168, 168, 168, 'DO');

      // Week 2 (2027-01-03 .. 2027-01-09)
      drawBar(1, 0, 0, 168, 168, 168, 'DO');
      drawBar(1, 1, 1, 101, 101, 101, 'CCD');
      drawBar(1, 2, 2, 101, 101, 101, 'CCD');
      drawBar(1, 3, 3, 168, 168, 168, 'DO');
      drawBar(1, 4, 5, 146, 12, 13, 'JX804|NRT'); // 2-day bar: Jan 07-08
      drawBar(1, 6, 6, 168, 168, 168, 'DO');

      // Week 3 (2027-01-10 .. 2027-01-16)
      drawBar(2, 0, 0, 168, 168, 168, 'DO');
      for (var c = 1; c <= 6; c++) {
        drawBar(2, c, c, 101, 101, 101, 'CCD');
      }

      // Week 4 (2027-01-17 .. 2027-01-23)
      drawBar(3, 0, 0, 168, 168, 168, 'DO');
      drawBar(3, 1, 1, 101, 101, 101, 'CCD');
      drawBar(3, 2, 2, 101, 101, 101, 'MTM');
      drawBar(3, 3, 3, 101, 101, 101, 'CCD');
      drawBar(3, 4, 4, 168, 168, 168, 'DO');
      drawBar(3, 5, 6, 146, 12, 13, 'JX032|SEA'); // Fri 22 - Sat 23

      // Week 5 (2027-01-24 .. 2027-01-30)
      drawBar(4, 0, 1, 146, 12, 13, 'JX032|SEA'); // Sun 24 - Mon 25 (cross-week!)
      drawBar(4, 2, 2, 168, 168, 168, 'DO');
      drawBar(4, 3, 3, 146, 12, 13, 'JX703|DAD');
      drawBar(4, 4, 4, 101, 101, 101, 'CCD');
      drawBar(4, 5, 5, 101, 101, 101, 'CCD');
      drawBar(4, 6, 6, 168, 168, 168, 'DO');

      // Week 6 (2027-01-31 partial week: only 1/7 col has DO!)
      drawBar(5, 0, 0, 168, 168, 168, 'DO');

      final rosterText = StarluxGridParser.tryParseToRosterText(
        rgbaBytes: rgba,
        width: w,
        height: h,
        rawText: '2027.JAN',
        textBoxes: boxes,
      );

      expect(rosterText, isNotNull);
      expect(rosterText, contains('2026-12-30 JX870'));
      expect(rosterText, contains('2027-01-01 HDO'));
      expect(rosterText, contains('2027-01-07 JX804'));
      expect(rosterText, contains('2027-01-08 JX804'));
      expect(rosterText, contains('2027-01-19 MTM'));
      expect(rosterText, contains('2027-01-22 JX032'));
      expect(rosterText, contains('2027-01-23 JX032'));
      expect(rosterText, contains('2027-01-24 JX032'));
      expect(rosterText, contains('2027-01-25 JX032'));
      expect(rosterText, contains('2027-01-27 JX703'));
      expect(rosterText, contains('2027-01-31 DO'));

      // Feed into RosterParser.parse with bundled DB codes & round-trip expansion
      final db = LocalDatabase(customDbPath: inMemoryDatabasePath);
      addTearDown(() async => db.close());
      final allCodes = await db.getAllFlightCodes();
      final lookup = {for (final c in allCodes) c.normalizedCode: c};

      final expanded = RosterParser.parse(
        rawText: rosterText!,
        codeLookup: lookup,
        expandRoundTrips: true,
      );

      // Every single entry is matched against bundled DB!
      expect(expanded.every((e) => e.isMatched), isTrue);

      // Verify 2-day JX804 expanded to 01/07 JX804 + 01/08 JX805
      final jan07 = expanded.where((e) => CalendarEvent.formatDateKey(e.date) == '2027-01-07').toList();
      final jan08 = expanded.where((e) => CalendarEvent.formatDateKey(e.date) == '2027-01-08').toList();
      expect(jan07.single.rawCode, 'JX804');
      expect(jan08.single.rawCode, 'JX805');
      expect(jan07.single.pairingId, 'pair_2027-01-07_JX804');
      expect(jan08.single.pairingId, 'pair_2027-01-07_JX804');

      // Verify cross-week 4-day JX032 merged into 01/22 JX032 + 01/23..24 LAYOVER + 01/25 JX031
      final seaEntries = expanded
          .where((e) => e.pairingId == 'pair_2027-01-22_JX032')
          .toList();
      expect(seaEntries.length, 4);
      expect(seaEntries.map((e) => e.rawCode).toList(), [
        'JX032',
        'LAYOVER',
        'LAYOVER',
        'JX031',
      ]);

      // Verify same-day round trips (12/30 JX870+JX871, 01/27 JX703+JX704)
      final dec30 = expanded
          .where((e) => CalendarEvent.formatDateKey(e.date) == '2026-12-30')
          .toList();
      expect(dec30.map((e) => e.rawCode).toList(), ['JX870', 'JX871']);
      final jan27 = expanded
          .where((e) => CalendarEvent.formatDateKey(e.date) == '2027-01-27')
          .toList();
      expect(jan27.map((e) => e.rawCode).toList(), ['JX703', 'JX704']);
    });

    testWidgets(
        'real uploaded STARLUX screenshot decodes cleanly when present locally',
        (WidgetTester tester) async {
      final realFile = File(
        '/home/antigravity/upload/a72601c3-dc47-4e5f-aae2-6a7de1fd757d/S__37584900_0.jpg',
      );
      if (!realFile.existsSync()) return;

      final decoded = await tester.runAsync(() async {
        final bytes = await realFile.readAsBytes();
        final codec = await ui.instantiateImageCodec(bytes);
        final frame = await codec.getNextFrame();
        final image = frame.image;
        final byteData =
            await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        final w = image.width;
        final h = image.height;
        image.dispose();
        codec.dispose();
        return (byteData!.buffer.asUint8List(), w, h);
      });

      expect(decoded, isNotNull);
      final (rgbaBytes, w, h) = decoded!;
      final colW = w / 7.0;
      // Simulated ML Kit element boxes at the exact centers of each week's bars
      final ys = [400.0, 596.0, 792.0, 988.0, 1184.0, 1380.0];
      final boxes = <OcrTextBox>[
        OcrTextBox(text: '2027.JAN', boundingBox: Rect.fromLTWH(w * 0.42, h * 0.09, 120, 30)),
        OcrTextBox(text: 'DO', boundingBox: Rect.fromLTWH(colW * 0.4, ys[0] - 8, 40, 16)),
        OcrTextBox(text: 'AIC', boundingBox: Rect.fromLTWH(colW * 1.4, ys[0] - 8, 40, 16)),
        OcrTextBox(text: 'AIC', boundingBox: Rect.fromLTWH(colW * 2.4, ys[0] - 8, 40, 16)),
        OcrTextBox(text: 'JX870|OKA', boundingBox: Rect.fromLTWH(colW * 3.3, ys[0] - 8, 90, 16)),
        OcrTextBox(text: 'AIC', boundingBox: Rect.fromLTWH(colW * 4.4, ys[0] - 8, 40, 16)),
        OcrTextBox(text: 'HDO', boundingBox: Rect.fromLTWH(colW * 5.4, ys[0] - 8, 40, 16)),
        OcrTextBox(text: 'DO', boundingBox: Rect.fromLTWH(colW * 6.4, ys[0] - 8, 40, 16)),
        OcrTextBox(text: 'DO', boundingBox: Rect.fromLTWH(colW * 0.4, ys[1] - 8, 40, 16)),
        OcrTextBox(text: 'CCD', boundingBox: Rect.fromLTWH(colW * 1.4, ys[1] - 8, 40, 16)),
        OcrTextBox(text: 'CCD', boundingBox: Rect.fromLTWH(colW * 2.4, ys[1] - 8, 40, 16)),
        OcrTextBox(text: 'DO', boundingBox: Rect.fromLTWH(colW * 3.4, ys[1] - 8, 40, 16)),
        OcrTextBox(text: 'JX804|NRT', boundingBox: Rect.fromLTWH(colW * 4.7, ys[1] - 8, 100, 16)),
        OcrTextBox(text: 'DO', boundingBox: Rect.fromLTWH(colW * 6.4, ys[1] - 8, 40, 16)),
        OcrTextBox(text: 'DO', boundingBox: Rect.fromLTWH(colW * 0.4, ys[2] - 8, 40, 16)),
        for (var c = 1; c <= 6; c++)
          OcrTextBox(text: 'CCD', boundingBox: Rect.fromLTWH(colW * (c + 0.4), ys[2] - 8, 40, 16)),
        OcrTextBox(text: 'DO', boundingBox: Rect.fromLTWH(colW * 0.4, ys[3] - 8, 40, 16)),
        OcrTextBox(text: 'CCD', boundingBox: Rect.fromLTWH(colW * 1.4, ys[3] - 8, 40, 16)),
        OcrTextBox(text: 'MTM', boundingBox: Rect.fromLTWH(colW * 2.4, ys[3] - 8, 40, 16)),
        OcrTextBox(text: 'CCD', boundingBox: Rect.fromLTWH(colW * 3.4, ys[3] - 8, 40, 16)),
        OcrTextBox(text: 'DO', boundingBox: Rect.fromLTWH(colW * 4.4, ys[3] - 8, 40, 16)),
        OcrTextBox(text: 'JX032|SEA', boundingBox: Rect.fromLTWH(colW * 5.7, ys[3] - 8, 100, 16)),
        OcrTextBox(text: 'JX032|SEA', boundingBox: Rect.fromLTWH(colW * 0.7, ys[4] - 8, 100, 16)),
        OcrTextBox(text: 'DO', boundingBox: Rect.fromLTWH(colW * 2.4, ys[4] - 8, 40, 16)),
        OcrTextBox(text: 'JX703|DAD', boundingBox: Rect.fromLTWH(colW * 3.3, ys[4] - 8, 90, 16)),
        OcrTextBox(text: 'CCD', boundingBox: Rect.fromLTWH(colW * 4.4, ys[4] - 8, 40, 16)),
        OcrTextBox(text: 'CCD', boundingBox: Rect.fromLTWH(colW * 5.4, ys[4] - 8, 40, 16)),
        OcrTextBox(text: 'DO', boundingBox: Rect.fromLTWH(colW * 6.4, ys[4] - 8, 40, 16)),
        OcrTextBox(text: 'DO', boundingBox: Rect.fromLTWH(colW * 0.4, ys[5] - 8, 40, 16)),
      ];

      final parsedText = StarluxGridParser.tryParseToRosterText(
        rgbaBytes: rgbaBytes,
        width: w,
        height: h,
        rawText: '2027.JAN',
        textBoxes: boxes,
      );

      expect(parsedText, isNotNull);
      // Verify all 36 active days from 2026-12-27 through 2027-01-31 on real JPEG pixels!
      expect(parsedText!.split('\n').length, 36);
      expect(parsedText, contains('2026-12-30 JX870'));
      expect(parsedText, contains('2027-01-01 HDO'));
      expect(parsedText, contains('2027-01-07 JX804'));
      expect(parsedText, contains('2027-01-08 JX804'));
      expect(parsedText, contains('2027-01-19 MTM'));
      expect(parsedText, contains('2027-01-22 JX032'));
      expect(parsedText, contains('2027-01-23 JX032'));
      expect(parsedText, contains('2027-01-24 JX032'));
      expect(parsedText, contains('2027-01-25 JX032'));
      expect(parsedText, contains('2027-01-27 JX703'));
      expect(parsedText, contains('2027-01-31 DO'));
    });

    test(
        'excludes day numbers above DO bars and strips glued day digits (prevents DO02 / DO03)',
        () {
      const w = 700;
      const h = 450;
      const colW = 100;
      final rgba = Uint8List(w * h * 4);
      for (var i = 0; i < rgba.length; i += 4) {
        rgba[i] = 255;
        rgba[i + 1] = 255;
        rgba[i + 2] = 255;
        rgba[i + 3] = 255;
      }

      // Draw Week 1 (2026-12-27 .. 2027-01-02) and Week 2 (2027-01-03 .. 2027-01-09)
      // with bar height 30px (y=185..215 and y=335..365) and day numbers 18px above band.y0
      // (the exact geometry that previously caused DO + 02 -> DO02!).
      final boxes = <OcrTextBox>[
        const OcrTextBox(
            text: '2027.JAN', boundingBox: Rect.fromLTWH(300, 40, 100, 24)),
      ];

      void drawCell(int rowY, int col, int r, int g, int b, String dayNum,
          String barLabel) {
        final x0 = col * colW + 4;
        final x1 = (col + 1) * colW - 5;
        _fillRect(rgba, w, h, x0, rowY, x1, rowY + 30, r, g, b);
        // Day number sits just above the bar (center at rowY - 16)
        boxes.add(OcrTextBox(
          text: dayNum,
          boundingBox: Rect.fromLTWH(x0 + 35, rowY - 24, 24, 16),
        ));
        // Duty label inside the bar
        boxes.add(OcrTextBox(
          text: barLabel,
          boundingBox: Rect.fromLTWH(x0 + 20, rowY + 7, 50, 16),
        ));
      }

      // Week 1: Sat 01/02 has day number "02" directly above "DO"
      drawCell(185, 0, 168, 168, 168, '27', 'DO');
      drawCell(185, 1, 12, 90, 152, '28', 'AIC');
      drawCell(185, 2, 12, 90, 152, '29', 'AIC');
      drawCell(185, 3, 146, 12, 13, '30', 'JX870|OKA');
      drawCell(185, 4, 12, 90, 152, '31', 'AIC');
      drawCell(185, 5, 168, 168, 168, '01', 'HDO01'); // even if ML Kit glues it!
      drawCell(185, 6, 168, 168, 168, '02', 'DO');

      // Week 2: Sun 01/03 has glued "DO03" & Wed 01/06 has separate "06" + "DO"
      drawCell(335, 0, 168, 168, 168, '03', 'DO03');
      drawCell(335, 1, 101, 101, 101, '04', 'CCD');
      drawCell(335, 2, 101, 101, 101, '05', 'CCD');
      drawCell(335, 3, 168, 168, 168, '06', 'DO');
      drawCell(335, 4, 146, 12, 13, '07', 'JX804|NRT');
      drawCell(335, 5, 146, 12, 13, '08', 'JX805|TPE');
      drawCell(335, 6, 168, 168, 168, '09', 'DO');

      final rosterText = StarluxGridParser.tryParseToRosterText(
        rgbaBytes: rgba,
        width: w,
        height: h,
        rawText: '2027.JAN',
        textBoxes: boxes,
      );

      expect(rosterText, isNotNull);
      expect(rosterText, contains('2027-01-01 HDO'));
      expect(rosterText, contains('2027-01-02 DO'));
      expect(rosterText, contains('2027-01-03 DO'));
      expect(rosterText, contains('2027-01-06 DO'));
      expect(rosterText, isNot(contains('DO02')));
      expect(rosterText, isNot(contains('DO03')));
      expect(rosterText, isNot(contains('HDO01')));
    });

    test(
        'recognizes OCR-confused headers like 2026.0CT / 2026OCT and infers month from grid day numbers even when header is missing',
        () {
      const w = 700;
      const h = 900;
      const colW = 100;
      final rgba = Uint8List(w * h * 4);
      for (var i = 0; i < rgba.length; i += 4) {
        rgba[i] = 255;
        rgba[i + 1] = 255;
        rgba[i + 2] = 255;
        rgba[i + 3] = 255;
      }

      // 5-week 2026.OCT grid (2026-09-27 .. 2026-10-31)
      const weekYs = [220, 360, 500, 640, 780];
      final octWeeks = StarluxGridParser.buildMonthWeekDates(2026, 10);
      expect(octWeeks.length, 5);

      final gridBoxes = <OcrTextBox>[];
      for (var wi = 0; wi < 5; wi++) {
        final y = weekYs[wi];
        for (var c = 0; c < 7; c++) {
          final x0 = c * colW + 4;
          final x1 = (c + 1) * colW - 5;
          _fillRect(rgba, w, h, x0, y, x1, y + 26, 168, 168, 168);
          gridBoxes.add(OcrTextBox(
            text: octWeeks[wi][c].day.toString().padLeft(2, '0'),
            boundingBox: Rect.fromLTWH(x0 + 40, y - 22, 24, 15),
          ));
          gridBoxes.add(OcrTextBox(
            text: 'DO',
            boundingBox: Rect.fromLTWH(x0 + 25, y + 5, 40, 16),
          ));
        }
      }

      // Case A: ML Kit misreads "2026.OCT" as "2026.0CT" + iPad Dec 23 status bar
      final typoBoxes = <OcrTextBox>[
        const OcrTextBox(
          text: '22:58 12月23日週三',
          boundingBox: Rect.fromLTWH(10, 4, 150, 14),
        ),
        const OcrTextBox(
          text: '2026.0CT',
          boundingBox: Rect.fromLTWH(300, 65, 90, 22),
        ),
        ...gridBoxes,
      ];
      final parsedTypo = StarluxGridParser.tryParseToRosterText(
        rgbaBytes: rgba,
        width: w,
        height: h,
        rawText: '22:58 12月23日週三\n2026.0CT',
        textBoxes: typoBoxes,
        fallbackDate: DateTime(2026, 12, 23),
      );
      expect(parsedTypo, isNotNull);
      expect(parsedTypo, contains('2026-10-06 DO'));
      expect(parsedTypo, contains('2026-10-31 DO'));
      expect(parsedTypo, isNot(contains('2026-12-')));

      // Case B: Header completely missing/cropped -> grid day numbers infer 2026-10!
      final parsedNoHeader = StarluxGridParser.tryParseToRosterText(
        rgbaBytes: rgba,
        width: w,
        height: h,
        rawText: 'DO',
        textBoxes: gridBoxes,
        fallbackDate: DateTime(2026, 12, 23),
      );
      expect(parsedNoHeader, isNotNull);
      expect(parsedNoHeader, contains('2026-10-01 DO'));
      expect(parsedNoHeader, contains('2026-10-06 DO'));
      expect(parsedNoHeader, contains('2026-10-31 DO'));
      expect(parsedNoHeader, isNot(contains('2026-12-')));
    });

    testWidgets(
        'real uploaded 2026.OCT STARLUX screenshot decodes as October (never December) even with 2026.0CT typo',
        (WidgetTester tester) async {
      final realFile = File(
        '/home/antigravity/upload/03ffe105-5e04-4c80-9888-fcada658badd/S__37658642_0.jpg',
      );
      if (!realFile.existsSync()) return;

      final decoded = await tester.runAsync(() async {
        final bytes = await realFile.readAsBytes();
        final codec = await ui.instantiateImageCodec(bytes);
        final frame = await codec.getNextFrame();
        final image = frame.image;
        final byteData =
            await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        final w = image.width;
        final h = image.height;
        image.dispose();
        codec.dispose();
        return (byteData!.buffer.asUint8List(), w, h);
      });

      expect(decoded, isNotNull);
      final (rgbaBytes, w, h) = decoded!;
      final colW = w / 7.0;
      final ys = [400.0, 635.0, 870.0, 1106.0, 1340.0];
      final octWeeks = StarluxGridParser.buildMonthWeekDates(2026, 10);

      final boxes = <OcrTextBox>[
        // Simulate real iPad status bar + ML Kit zero/O confusion "2026.0CT"
        const OcrTextBox(
            text: '22:58 12月23日週三', boundingBox: Rect.fromLTWH(20, 8, 180, 18)),
        OcrTextBox(
            text: '2026.0CT',
            boundingBox: Rect.fromLTWH(w * 0.43, h * 0.10, 110, 26)),
        // Day numbers above every cell
        for (var wi = 0; wi < 5; wi++)
          for (var c = 0; c < 7; c++)
            OcrTextBox(
              text: octWeeks[wi][c].day.toString().padLeft(2, '0'),
              boundingBox:
                  Rect.fromLTWH(colW * (c + 0.72), ys[wi] - 35, 28, 18),
            ),
        // Week 1 bars
        OcrTextBox(text: 'JX101|PRG', boundingBox: Rect.fromLTWH(colW * 0.2, ys[0] - 8, 90, 16)),
        OcrTextBox(text: 'DO', boundingBox: Rect.fromLTWH(colW * 1.4, ys[0] - 8, 36, 16)),
        OcrTextBox(text: 'DO', boundingBox: Rect.fromLTWH(colW * 2.4, ys[0] - 8, 36, 16)),
        OcrTextBox(text: 'JX850|CTS', boundingBox: Rect.fromLTWH(colW * 3.7, ys[0] - 8, 95, 16)),
        OcrTextBox(text: 'DO', boundingBox: Rect.fromLTWH(colW * 5.4, ys[0] - 8, 36, 16)),
        OcrTextBox(text: 'JX840|FUK', boundingBox: Rect.fromLTWH(colW * 6.2, ys[0] - 8, 95, 16)),
        // Week 2 bars
        OcrTextBox(text: 'JX725|KUL', boundingBox: Rect.fromLTWH(colW * 0.7, ys[1] - 8, 95, 16)),
        OcrTextBox(text: 'DO', boundingBox: Rect.fromLTWH(colW * 2.4, ys[1] - 8, 36, 16)),
        OcrTextBox(text: 'JX032|SEA', boundingBox: Rect.fromLTWH(colW * 4.7, ys[1] - 8, 100, 16)),
        // Week 3 bars
        OcrTextBox(text: 'DO', boundingBox: Rect.fromLTWH(colW * 0.4, ys[2] - 8, 36, 16)),
        OcrTextBox(text: 'DO', boundingBox: Rect.fromLTWH(colW * 1.4, ys[2] - 8, 36, 16)),
        OcrTextBox(text: 'AIC', boundingBox: Rect.fromLTWH(colW * 2.4, ys[2] - 8, 40, 16)),
        OcrTextBox(text: 'AIC', boundingBox: Rect.fromLTWH(colW * 3.4, ys[2] - 8, 40, 16)),
        OcrTextBox(text: 'JX741|BKK', boundingBox: Rect.fromLTWH(colW * 4.7, ys[2] - 8, 95, 16)),
        OcrTextBox(text: 'HDO', boundingBox: Rect.fromLTWH(colW * 6.4, ys[2] - 8, 42, 16)),
        // Week 4 bars
        OcrTextBox(text: 'JX771|SIN', boundingBox: Rect.fromLTWH(colW * 0.7, ys[3] - 8, 95, 16)),
        OcrTextBox(text: 'JX802|NRT', boundingBox: Rect.fromLTWH(colW * 2.2, ys[3] - 8, 95, 16)),
        OcrTextBox(text: 'DO', boundingBox: Rect.fromLTWH(colW * 3.4, ys[3] - 8, 36, 16)),
        OcrTextBox(text: 'AIC', boundingBox: Rect.fromLTWH(colW * 4.4, ys[3] - 8, 40, 16)),
        OcrTextBox(text: 'SH06', boundingBox: Rect.fromLTWH(colW * 5.4, ys[3] - 8, 45, 16)),
        OcrTextBox(text: 'JX751|CNX', boundingBox: Rect.fromLTWH(colW * 6.2, ys[3] - 8, 95, 16)),
        // Week 5 bars
        OcrTextBox(text: 'DO', boundingBox: Rect.fromLTWH(colW * 0.4, ys[4] - 8, 36, 16)),
        OcrTextBox(text: 'DO', boundingBox: Rect.fromLTWH(colW * 1.4, ys[4] - 8, 36, 16)),
        for (var c = 2; c <= 5; c++)
          OcrTextBox(text: 'AIC', boundingBox: Rect.fromLTWH(colW * (c + 0.4), ys[4] - 8, 40, 16)),
        OcrTextBox(text: 'HDO', boundingBox: Rect.fromLTWH(colW * 6.4, ys[4] - 8, 42, 16)),
      ];

      final parsedText = StarluxGridParser.tryParseToRosterText(
        rgbaBytes: rgbaBytes,
        width: w,
        height: h,
        rawText: '22:58 12月23日週三\n2026.0CT',
        textBoxes: boxes,
        fallbackDate: DateTime(2026, 12, 23),
      );

      expect(parsedText, isNotNull);
      expect(parsedText!.split('\n').length, 35);
      expect(parsedText, contains('2026-09-30 JX850'));
      expect(parsedText, contains('2026-10-01 JX850'));
      expect(parsedText, contains('2026-10-06 DO'));
      expect(parsedText, contains('2026-10-07 JX032'));
      expect(parsedText, contains('2026-10-10 JX032'));
      expect(parsedText, contains('2026-10-15 JX741'));
      expect(parsedText, contains('2026-10-16 JX741'));
      expect(parsedText, contains('2026-10-20 JX802'));
      expect(parsedText, contains('2026-10-23 SH06'));
      expect(parsedText, contains('2026-10-31 HDO'));
      expect(parsedText, isNot(contains('2026-12-')));
    });
  });

  group('iOS feedback round 2: Gemini AI 404 model fallback & duty stats', () {
    test('computeStats classifies HDO as offDay and CCD/MTM as dutyStandbyDays',
        () {
      final stats = AiAnalysisService.computeStats(
        year: 2027,
        month: 1,
        monthEvents: const [
          CalendarEvent(dateKey: '2027-01-01', code: 'HDO', title: '國定假日休假'),
          CalendarEvent(dateKey: '2027-01-02', code: 'DO', title: '休假'),
          CalendarEvent(dateKey: '2027-01-04', code: 'CCD', title: '地面值勤'),
          CalendarEvent(dateKey: '2027-01-19', code: 'MTM', title: '會議'),
          CalendarEvent(
            dateKey: '2027-01-07',
            code: 'JX804',
            title: '星宇航空 JX 804',
            origin: 'TPE',
            destination: 'NRT',
            duration: '3 小時 15 分鐘',
            notes: 'A350-900',
          ),
        ],
      );

      expect(stats.offDays, 2);
      expect(stats.dutyStandbyDays, 2);
      expect(stats.flightLegs, 1);
      expect(stats.flightDays, 1);
    });

    test(
        'enables Google Search grounding, splits completed vs upcoming flights, parses weather/clothing advice, and falls back via /v1beta/models on HTTP 404',
        () async {
      final requestedPaths = <String>[];
      var sawGoogleSearchTool = false;
      var sawSplitPromptSections = false;

      final mockClient = MockClient((request) async {
        requestedPaths.add('${request.method} ${request.url.path}');
        expect(request.headers['x-goog-api-key'], 'test-api-key');

        if (request.method == 'POST') {
          final bodyMap = jsonDecode(request.body) as Map<String, dynamic>;
          final tools = bodyMap['tools'] as List<dynamic>?;
          if (tools != null &&
              tools.any((t) => t is Map && t.containsKey('google_search'))) {
            sawGoogleSearchTool = true;
          }
          final promptText = (((bodyMap['contents'] as List).first
                  as Map)['parts'] as List)
              .first['text'] as String;
          if (promptText.contains('【已執飛航班明細') &&
              promptText.contains('【尚未執飛航班明細') &&
              promptText.contains('天氣') &&
              promptText.contains('穿著')) {
            sawSplitPromptSections = true;
          }
        }

        if (request.method == 'GET' && request.url.path == '/v1beta/models') {
          return http.Response(
            jsonEncode({
              'models': [
                {
                  'name': 'models/gemini-embedding-2',
                  'supportedGenerationMethods': ['embedContent'],
                },
                {
                  'name': 'models/gemini-future-flash-lite',
                  'supportedGenerationMethods': ['generateContent'],
                },
              ],
            }),
            200,
          );
        }

        if (request.url.path.contains('gemini-future-flash-lite')) {
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {
                        'text': '```json\n${jsonEncode({
                          'totalFlightMinutes': 420,
                          'completedFlightMinutes': 195,
                          'delaySummary': '已執飛 1 班，準點率 100%，累計已飛 3 小時 15 分鐘',
                          'weatherClothingAdvice': '東京 (NRT)：約 5°C–11°C 晴時多雲，建議攜帶保暖防風外套與發熱衣。',
                          'aircraftMinutes': {'A350-900': 420},
                          'summaryText': '1. 已執飛準點率 100%（3 小時 15 分）\n2. 東京偏冷建議洋蔥式穿搭',
                        })}\n```',
                      }
                    ],
                  },
                }
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }

        return http.Response(
          jsonEncode({
            'error': {'message': 'Model not found'},
          }),
          404,
        );
      });

      final result = await AiAnalysisService.analyzeMonth(
        year: 2027,
        month: 1,
        referenceDate: DateTime(2027, 1, 10),
        monthEvents: const [
          CalendarEvent(
            dateKey: '2027-01-07',
            code: 'JX804',
            title: '星宇航空 JX 804',
            origin: 'TPE',
            destination: 'NRT',
            duration: '3 小時 15 分鐘',
          ),
          CalendarEvent(
            dateKey: '2027-01-22',
            code: 'JX032',
            title: '星宇航空 JX 032',
            origin: 'TPE',
            destination: 'SEA',
            duration: '10 小時 45 分鐘',
          ),
        ],
        apiKey: 'test-api-key',
        httpClient: mockClient,
        enableGoogleSearch: true,
        fetchExternalData: false,
      );

      expect(sawGoogleSearchTool, isTrue);
      expect(sawSplitPromptSections, isTrue);
      expect(result.usedGemini, isTrue);
      expect(result.usedGoogleSearch, isTrue);
      // Deterministic Dart sum: JX804 (3h15m=195) + JX032 (10h45m=645) = 840 min
      expect(result.stats.totalFlightMinutes, 840);
      expect(result.completedFlightMinutes, 195);
      expect(result.formattedCompletedFlightHours, '3 小時 15 分鐘');
      expect(result.delaySummary, contains('準點率'));
      expect(result.weatherClothingAdvice, contains('東京'));
      expect(
        requestedPaths,
        contains('GET /v1beta/models'),
      );
      expect(
        requestedPaths,
        contains('POST /v1beta/models/gemini-future-flash-lite:generateContent'),
      );
    });

    test('formatApiError translates 403 and 429 into clear Chinese messages',
        () {
      expect(
        AiAnalysisService.formatApiError(403, '{"error":{"message":"Forbidden"}}'),
        contains('金鑰無效或權限不足'),
      );
      expect(
        AiAnalysisService.formatApiError(429, '{"error":{"message":"Quota exceeded"}}'),
        contains('免費額度'),
      );
    });

    test(
        'falls back to standard non-Search analysis when Google Search grounding returns HTTP 429',
        () async {
      final mockClient = MockClient((request) async {
        if (request.method == 'GET' && request.url.path == '/v1beta/models') {
          return http.Response(jsonEncode({'models': []}), 200);
        }
        final bodyMap = jsonDecode(request.body) as Map<String, dynamic>;
        final hasSearchTool = bodyMap.containsKey('tools');
        if (hasSearchTool) {
          return http.Response(
            jsonEncode({
              'error': {'message': 'Google Search grounding quota exceeded'},
            }),
            429,
          );
        }
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {
                      'text': jsonEncode({
                        'totalFlightMinutes': 360,
                        'completedFlightMinutes': 180,
                        'delaySummary': '標準模式估算完成',
                        'weatherClothingAdvice': '建議依季節攜帶保暖外套',
                        'aircraftMinutes': {'A330-900neo': 360},
                        'summaryText': '標準 AI 分析報告',
                      }),
                    }
                  ],
                },
              }
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final result = await AiAnalysisService.analyzeMonth(
        year: 2026,
        month: 12,
        referenceDate: DateTime(2026, 12, 25),
        monthEvents: const [
          CalendarEvent(
            dateKey: '2026-12-23',
            code: 'JX822',
            title: '星宇航空 JX 822 (TPE → KIX)',
            origin: 'TPE',
            destination: 'KIX',
            duration: '2小時30分鐘',
          ),
        ],
        apiKey: 'test-api-key',
        httpClient: mockClient,
        enableGoogleSearch: true,
        fetchExternalData: false,
      );

      expect(result.usedGemini, isTrue);
      expect(result.usedGoogleSearch, isFalse);
      // Deterministic Dart duration for JX822 (2h30m = 150 min)
      expect(result.stats.totalFlightMinutes, 150);
      expect(result.summaryText, contains('標準 AI 分析報告'));
    });

    testWidgets(
        'renders uniform boarding passes with mascots, split aircraft/route notes, and two-line crew email',
        (WidgetTester tester) async {
      final db = LocalDatabase(customDbPath: inMemoryDatabasePath);
      final controller = RosterController(database: db);
      addTearDown(() async {
        await tester.runAsync(() => db.close());
        controller.dispose();
      });

      final todayKey = CalendarEvent.formatDateKey(DateTime.now());
      await tester.runAsync(() async {
        await db.setSetting('app_mode', 'crew');
        await db.setSetting('owner_email', 'bazooka0109@gmail.com');
        await db.importCalendarEvents(
          [
            CalendarEvent(
              dateKey: todayKey,
              code: 'JX822',
              title: '星宇航空 JX 822 (TPE → KIX)',
              origin: 'TPE',
              destination: 'KIX',
              startTime: '09:20',
              endTime: '12:50',
              duration: '2小時30分鐘',
              notes: '機型：A330-900neo｜臺北市飛往大阪市（去程）',
            ),
            CalendarEvent(
              dateKey: todayKey,
              code: 'JX823',
              title: '星宇航空 JX 823 (KIX → TPE)',
              origin: 'KIX',
              destination: 'TPE',
              startTime: '14:00',
              endTime: '16:20',
              duration: '3小時20分鐘',
              notes: '機型：A330-900neo｜大阪市飛往臺北市（回程）',
            ),
          ],
          conflictMode: ImportConflictMode.overwrite,
        );
        await controller.initialize();
      });

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(390, 844)),
          child: FlightRosterSyncApp(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      // Scroll down to view both boarding passes
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -360));
      await tester.pumpAndSettle();

      // Split aircraft and route notes onto separate Text widgets
      expect(find.text('機型：A330-900neo'), findsNWidgets(2));
      expect(find.text('臺北市飛往大阪市（去程）'), findsOneWidget);
      expect(find.text('大阪市飛往臺北市（回程）'), findsOneWidget);

      // Navigate to Settings tab -> check two-line split crew email
      await tester.tap(find.text('設定'));
      await tester.pumpAndSettle();
      expect(find.text('bazooka0109'), findsOneWidget);
      expect(find.text('@gmail.com'), findsOneWidget);
    });

    testWidgets(
        'preserves last AI analysis across month switches and renders two structured AI cards below aircraft hours',
        (WidgetTester tester) async {
      final db = LocalDatabase(customDbPath: inMemoryDatabasePath);
      final controller = RosterController(database: db);
      addTearDown(() async {
        await tester.runAsync(() => db.close());
        controller.dispose();
      });

      final now = DateTime.now();
      await tester.runAsync(() async {
        await db.setSetting('app_mode', 'crew');
        await controller.initialize();
        await controller.saveCachedAiAnalysis(
          now.year,
          now.month,
          AiAnalysisResult(
            stats: MonthlyRosterStats(
              year: now.year,
              month: now.month,
              flightDays: 4,
              flightLegs: 6,
              offDays: 10,
              dutyStandbyDays: 2,
              layoverDays: 2,
              totalFlightMinutes: 720,
              aircraftMinutes: const {'A350-900': 720},
              destinations: const ['NRT'],
            ),
            delaySummary: '本月已執飛 2 班皆準點起降，無延誤紀錄。',
            onTimeRateLabel: '100%',
            completedAircraftMinutes: const {'A350-900': 360},
            completedFlightMinutes: 360,
            upcomingFlights: const [
              UpcomingFlightAdvice(
                date: '12/28',
                flightCode: 'JX804',
                route: 'TPE → NRT',
                destinationCity: '東京',
                weather: '2°C–9°C · 晴時多雲偏乾冷',
                clothingAdvice: '洋蔥式穿搭，內搭發熱衣外備防風外套',
              ),
            ],
            summaryText: '本月總結',
            usedGemini: true,
            usedGoogleSearch: true,
            analyzedAtIso: DateTime.now().toUtc().toIso8601String(),
          ),
        );
      });

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(390, 844)),
          child: FlightRosterSyncApp(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      // Open 飛行統計 tab
      await tester.tap(find.text('飛行統計'));
      await tester.pumpAndSettle();

      // Switch to next month (no cached AI), then switch back -> cached AI MUST persist!
      await tester.tap(find.byTooltip('下個月'));
      await tester.pumpAndSettle();
      expect(find.text('本月已執飛航班'), findsNothing);

      await tester.tap(find.byTooltip('上個月'));
      await tester.pumpAndSettle();

      // Scroll down below 執飛機型時數 to inspect both AI cards
      await tester.drag(find.byType(ListView).first, const Offset(0, -520));
      await tester.pumpAndSettle();

      expect(find.text('本月已執飛航班'), findsOneWidget);
      expect(find.text('準點率 100%'), findsOneWidget);
      expect(find.text('已飛行各機型時數'), findsOneWidget);

      await tester.drag(find.byType(ListView).first, const Offset(0, -350));
      await tester.pumpAndSettle();

      expect(find.text('本月未執飛航班'), findsOneWidget);
      expect(find.text('JX804'), findsOneWidget);
      expect(find.text('2°C–9°C · 晴時多雲偏乾冷'), findsOneWidget);
    });
  });

  group('Plan C: High-Speed Hybrid OCR (Offline Two-Pass + Gemini Vision)', () {
    test(
        'repairs OCR flight typos using airport hints & DB fuzzy matching (JK8O4|NRT -> JX804)',
        () async {
      final db = LocalDatabase(customDbPath: inMemoryDatabasePath);
      addTearDown(() async => db.close());
      final allCodes = await db.getAllFlightCodes();
      final lookup = {for (final c in allCodes) c.normalizedCode: c};

      expect(lookup.containsKey('PT5'), isTrue);

      // Direct OCR typo + airport hint disambiguation
      expect(
        StarluxGridParser.parseSingleCropText(
          rawText: 'JK8O4|NRT',
          colorName: 'red',
          codeLookup: lookup,
        ),
        'JX804',
      );
      expect(
        StarluxGridParser.parseSingleCropText(
          rawText: 'JX894|NRT',
          colorName: 'red',
          codeLookup: lookup,
        ),
        'JX804',
      );
      expect(
        StarluxGridParser.parseSingleCropText(
          rawText: 'HD0',
          colorName: 'lightGray',
          codeLookup: lookup,
        ),
        'HDO',
      );
      expect(
        StarluxGridParser.parseSingleCropText(
          rawText: 'SH0G',
          colorName: 'green',
          codeLookup: lookup,
        ),
        'SH06',
      );
    });

    test(
        'emits UNKNOWN + uncertainCells for missed red bars, auto-detects side margins, and generates crisp inverted Pass-2 crop',
        () {
      // 800x450 image with 50px white side borders (grid occupies x=50..750)
      const w = 800;
      const h = 450;
      const gridLeft = 50;
      const colW = 100;
      final rgba = Uint8List(w * h * 4);
      rgba.fillRange(0, rgba.length, 255);

      final boxes = <OcrTextBox>[
        const OcrTextBox(
            text: '2027.JAN', boundingBox: Rect.fromLTWH(350, 40, 100, 24)),
      ];

      // Draw 3 week bands inside x=50..750
      const ys = [170, 270, 370];
      for (var wi = 0; wi < 3; wi++) {
        final y = ys[wi];
        for (var c = 0; c < 7; c++) {
          final x0 = gridLeft + c * colW + 4;
          final x1 = gridLeft + (c + 1) * colW - 5;
          final isRed = wi == 0 && c == 3;
          _fillRect(
            rgba,
            w,
            h,
            x0,
            y,
            x1,
            y + 26,
            isRed ? 146 : 168,
            isRed ? 12 : 168,
            isRed ? 13 : 168,
          );
          if (isRed) {
            // Draw white text stroke pixels inside the red bar for Pass-2 crop test
            _fillRect(rgba, w, h, x0 + 25, y + 9, x0 + 60, y + 17, 250, 250, 250);
          } else {
            boxes.add(OcrTextBox(
              text: 'DO',
              boundingBox: Rect.fromLTWH(x0 + 30, y + 5, 34, 16),
            ));
          }
        }
      }

      final detailed = StarluxGridParser.tryParseDetailed(
        rgbaBytes: rgba,
        width: w,
        height: h,
        rawText: '2027.JAN',
        textBoxes: boxes,
      );

      expect(detailed, isNotNull);
      // Auto-detected side margins (~50..750, not 0..800)
      expect(detailed!.gridLeft, greaterThan(30));
      expect(detailed.gridRight, lessThan(770));
      // Red bar without text is NOT silently dropped: emitted as UNKNOWN + recorded in uncertainCells
      expect(detailed.rosterText, contains('2026-12-30 UNKNOWN'));
      expect(detailed.uncertainCells.length, 1);
      expect(detailed.uncertainCells.first.colorName, 'red');

      // High-contrast Pass-2 crop inverts white glyph pixels into dark pixels (< 80) on white background (255)
      final crop = StarluxGridParser.buildHighContrastCropRgba(
        rgbaBytes: rgba,
        imageWidth: w,
        imageHeight: h,
        cropRect: detailed.uncertainCells.first.cropRect,
      );
      expect(crop.width, greaterThan(200));
      var darkPixels = 0;
      var whitePixels = 0;
      for (var i = 0; i < crop.rgba.length; i += 4) {
        if (crop.rgba[i] < 80) darkPixels++;
        if (crop.rgba[i] == 255) whitePixels++;
      }
      expect(darkPixels, greaterThan(200));
      expect(whitePixels, greaterThan(darkPixels));
    });

    test(
        'GeminiVisionOcrService parses compact JSON, repairs codes via DB, and falls back on HTTP 404',
        () async {
      final lookup = <String, FlightCode>{
        'JX804': const FlightCode(
          code: 'JX804',
          returnCode: 'JX805',
          title: '星宇航空 JX 804 (TPE → NRT)',
          origin: 'TPE',
          destination: 'NRT',
        ),
        'PT5': const FlightCode(
          code: 'PT5',
          title: '地面／航後任務 (PT5)',
          isAllDay: true,
        ),
        'HDO': const FlightCode(
          code: 'HDO',
          title: '國定／指定休假 (HDO)',
          isAllDay: true,
        ),
      };

      var calls = 0;
      final mockClient = MockClient((request) async {
        calls++;
        expect(request.headers['x-goog-api-key'], 'vision-key');
        if (calls == 1) {
          return http.Response('{"error":{"message":"Model not found"}}', 404);
        }
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {
                      'text': jsonEncode({
                        'items': [
                          {'d': '2026-10-15', 'c': 'JX894|NRT'},
                          {'d': '2026-10-16', 'c': 'PT5'},
                          {'d': '2026-10-17', 'c': 'HDO'},
                        ],
                      }),
                    }
                  ],
                },
              }
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final res = await GeminiVisionOcrService.recognizeRosterImage(
        imageBytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]),
        apiKey: 'vision-key',
        codeLookup: lookup,
        httpClient: mockClient,
        skipImageResize: true,
      );

      expect(res.usedGeminiVision, isTrue);
      expect(res.hasText, isTrue);
      expect(res.rawText, contains('2026-10-15 JX804'));
      expect(res.rawText, contains('2026-10-16 PT5'));
      expect(res.rawText, contains('2026-10-17 HDO'));
      expect(calls, 2);
    });
  });
}

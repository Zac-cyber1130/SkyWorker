import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:flight_roster_sync/data/local_database.dart';
import 'package:flight_roster_sync/main.dart';
import 'package:flight_roster_sync/models/calendar_event.dart';
import 'package:flight_roster_sync/services/cloud_sync_service.dart';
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
      expect(msg, contains('註冊新 Email'));
      expect(msg, isNot(contains('malformed')));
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

      await tester.pumpWidget(FlightRosterSyncApp(controller: controller));
      await tester.pumpAndSettle();

      // Fix #1: NavigationBar uses compact height 58 & simplified Calendar title
      expect(find.text('飛行行事曆'), findsWidgets);
      final navBar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      expect(navBar.height, 58);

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
      expect(find.text('歡迎使用飛行班表小幫手'), findsOneWidget);

      // Fix #2: Direct Email register/login toggle available on OnboardingScreen
      await tester.tap(find.text('組員模式'));
      await tester.pumpAndSettle();
      expect(find.text('註冊新 Email'), findsOneWidget);
      expect(find.text('登入既有帳號'), findsOneWidget);
      expect(find.text('直接註冊並綁定 Email'), findsOneWidget);

      await tester.tap(find.text('登入既有帳號'));
      await tester.pumpAndSettle();
      expect(find.text('登入 Email 還原原邀請碼'), findsOneWidget);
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
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:flight_roster_sync/data/local_database.dart';
import 'package:flight_roster_sync/screens/home_shell.dart';
import 'package:flight_roster_sync/screens/web_access_gate_screen.dart';
import 'package:flight_roster_sync/services/cloud_sync_service.dart';
import 'package:flight_roster_sync/services/secure_storage_service.dart';
import 'package:flight_roster_sync/services/web_access_gate.dart';
import 'package:flight_roster_sync/state/roster_controller.dart';
import 'package:flight_roster_sync/theme/app_theme.dart';

class _MemorySecureStorage extends SecureStorageService {
  String _key = '';

  @override
  Future<String> readGeminiApiKey() async => _key;

  @override
  Future<void> writeGeminiApiKey(String value) async {
    _key = value.trim();
  }
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('WebAccessGate logic (Option B)', () {
    test('hashPasscode computes standard SHA-256 and trims whitespace', () {
      // SHA-256("sky2026") verified with Python hashlib.sha256
      final h1 = WebAccessGate.hashPasscode('sky2026');
      final h2 = WebAccessGate.hashPasscode('  sky2026 \n');
      expect(h1, hasLength(64));
      expect(h1, equals(h2));
      expect(
        WebAccessGate.verifyPasscode('sky2026', expectedHash: h1),
        isTrue,
      );
      expect(
        WebAccessGate.verifyPasscode('wrong', expectedHash: h1),
        isFalse,
      );
      expect(
        WebAccessGate.verifyPasscode('   ', expectedHash: h1),
        isFalse,
      );
    });

    test('isGateRequired only activates on Web when hash is set and not yet unlocked', () {
      final hashA = WebAccessGate.hashPasscode('pass-v1');
      final hashB = WebAccessGate.hashPasscode('pass-v2');

      // Native platforms never show the Web gate.
      expect(
        WebAccessGate.isGateRequired(
          isAlreadyUnlocked: false,
          isWeb: false,
          expectedHash: hashA,
        ),
        isFalse,
      );

      // Web with empty hash disables gate automatically.
      expect(
        WebAccessGate.isGateRequired(
          isAlreadyUnlocked: false,
          isWeb: true,
          expectedHash: '',
        ),
        isFalse,
      );

      // New Web visitor must unlock.
      expect(
        WebAccessGate.isGateRequired(
          isAlreadyUnlocked: false,
          isWeb: true,
          expectedHash: hashA,
        ),
        isTrue,
      );

      // Option B: already unlocked visitor stays unlocked even after passcode rotation.
      expect(
        WebAccessGate.isGateRequired(
          isAlreadyUnlocked: true,
          isWeb: true,
          expectedHash: hashB,
        ),
        isFalse,
      );
    });
  });

  group('WebAccessGateScreen & HomeShell integration', () {
    testWidgets(
      'shows inline error on wrong passcode, unlocks and persists on valid passcode',
      (tester) async {
        final db = LocalDatabase(customDbPath: inMemoryDatabasePath);
        final controller = RosterController(
          database: db,
          cloudSync: CloudSyncService(),
          secureStorage: _MemorySecureStorage(),
        );
        addTearDown(() async {
          await tester.runAsync(() => db.close());
          controller.dispose();
        });

        await tester.runAsync(() async {
          await controller.initialize();
        });

        final expectedHash = WebAccessGate.hashPasscode('Starlux#2026');

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.build(AppThemeStyle.starluxGold),
            home: HomeShell(
              controller: controller,
              webAccessHashOverride: expectedHash,
              forceWebAccessGateForTest: true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(WebAccessGateScreen), findsOneWidget);
        expect(find.text('登機前驗證'), findsOneWidget);

        // Wrong passcode displays inline error and stays locked.
        await tester.enterText(
          find.byKey(const Key('web_access_passcode_field')),
          'wrong-pass',
        );
        await tester.tap(find.byKey(const Key('web_access_submit_button')));
        await tester.pumpAndSettle();

        expect(find.text('密碼不正確，請確認後再試一次'), findsOneWidget);
        expect(controller.isWebAccessUnlocked, isFalse);

        // Correct passcode unlocks and persists to LocalDatabase.
        await tester.enterText(
          find.byKey(const Key('web_access_passcode_field')),
          ' Starlux#2026 ',
        );
        await tester.tap(find.byKey(const Key('web_access_submit_button')));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 120)),
        );
        await tester.pumpAndSettle();

        expect(controller.isWebAccessUnlocked, isTrue);
        expect(find.byType(WebAccessGateScreen), findsNothing);
        final settings = await tester.runAsync(() => db.getAllSettings());
        expect(settings?['web_access_unlocked'], equals('1'));
      },
    );

    testWidgets(
      'Option B: unlocked browser stays unlocked after passcode hash rotates',
      (tester) async {
        final db = LocalDatabase(customDbPath: inMemoryDatabasePath);
        final controller = RosterController(
          database: db,
          cloudSync: CloudSyncService(),
          secureStorage: _MemorySecureStorage(),
        );
        addTearDown(() async {
          await tester.runAsync(() => db.close());
          controller.dispose();
        });

        await tester.runAsync(() async {
          await db.setSetting('web_access_unlocked', '1');
          await controller.initialize();
        });

        final rotatedHash = WebAccessGate.hashPasscode('BrandNewPass#2027');

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.build(AppThemeStyle.starluxGold),
            home: HomeShell(
              controller: controller,
              webAccessHashOverride: rotatedHash,
              forceWebAccessGateForTest: true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(controller.isWebAccessUnlocked, isTrue);
        expect(find.byType(WebAccessGateScreen), findsNothing);
      },
    );
  });
}

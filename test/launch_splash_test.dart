import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:flight_roster_sync/widgets/sky/sky_launch_splash_overlay.dart';

void main() {
  group('SkyLaunchSplashOverlay (Native iOS/Android 3.6s Welcome aboard)', () {
    testWidgets(
      'stays visible for at least 3.6s then fades out automatically when ready',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: SkyLaunchSplashOverlay(
              isAppLoading: false,
              child: Scaffold(body: Center(child: Text('MainAppHome'))),
            ),
          ),
        );

        expect(find.byKey(const Key('sky_native_launch_splash')), findsOneWidget);
        expect(find.text('輕觸畫面提前進入'), findsOneWidget);

        // Still visible at 3.0s (before 3.6s minimum) with razor-sharp vector Welcome aboard text.
        await tester.pump(const Duration(milliseconds: 3000));
        expect(find.byKey(const Key('sky_native_launch_splash')), findsOneWidget);
        final welcomeText = tester.widget<Text>(
          find.byKey(const Key('sky_welcome_aboard_text')),
        );
        expect(welcomeText.data, equals('Welcome aboard'));
        expect(welcomeText.style?.color, equals(const Color(0xFF080A0D)));

        // Reaches 3.6s -> starts fade out -> unmounts cleanly after 350ms fade.
        await tester.pump(const Duration(milliseconds: 650));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byKey(const Key('sky_native_launch_splash')), findsNothing);
        expect(find.text('MainAppHome'), findsOneWidget);
      },
    );

    testWidgets(
      'allows tapping anywhere on splash to skip early once ready',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: SkyLaunchSplashOverlay(
              isAppLoading: false,
              child: Scaffold(body: Center(child: Text('MainAppHome'))),
            ),
          ),
        );

        expect(find.byKey(const Key('sky_native_launch_splash')), findsOneWidget);

        // Tap at 0.5s -> immediately fades out & unmounts.
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(find.byKey(const Key('sky_native_launch_splash')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.byKey(const Key('sky_native_launch_splash')), findsNothing);
        expect(find.text('MainAppHome'), findsOneWidget);
      },
    );

    testWidgets(
      'queues early tap while still loading and dismisses as soon as loading completes',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: SkyLaunchSplashOverlay(
              isAppLoading: true,
              child: Scaffold(body: Center(child: Text('MainAppHome'))),
            ),
          ),
        );

        expect(find.text('登機準備中...'), findsOneWidget);
        await tester.tap(find.byKey(const Key('sky_native_launch_splash')));
        await tester.pump(const Duration(milliseconds: 400));
        // Still loading -> splash remains visible.
        expect(find.byKey(const Key('sky_native_launch_splash')), findsOneWidget);

        // Loading finishes -> queued skip fires immediately.
        await tester.pumpWidget(
          const MaterialApp(
            home: SkyLaunchSplashOverlay(
              isAppLoading: false,
              child: Scaffold(body: Center(child: Text('MainAppHome'))),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byKey(const Key('sky_native_launch_splash')), findsNothing);
      },
    );
  });
}

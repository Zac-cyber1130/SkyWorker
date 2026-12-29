import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import 'firebase_options.dart';
import 'screens/home_shell.dart';
import 'services/cloud_sync_service.dart';
import 'state/roster_controller.dart';
import 'theme/app_theme.dart';
import 'widgets/sky/sky_launch_splash_overlay.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  FirebaseFirestore? firestore;
  FirebaseAuth? auth;
  try {
    final options = DefaultFirebaseOptions.currentPlatform;
    if (options != null) {
      await Firebase.initializeApp(options: options);
    } else {
      await Firebase.initializeApp();
    }
    firestore = FirebaseFirestore.instance;
    try {
      // SkyWorker already persists data locally in localStorage on Web;
      // disabling Firestore IndexedDB persistence on Web prevents 30s+
      // primary-tab lease locks and WebChannel stalls on mobile Safari/PWA.
      firestore.settings = const Settings(persistenceEnabled: !kIsWeb);
    } catch (_) {
      // Ignore persistence errors on restricted browser modes (e.g. Safari Private).
    }
    auth = FirebaseAuth.instance;
  } catch (_) {
    // Offline-safe fallback when Firebase platform config files are not yet added.
  }

  runApp(
    FlightRosterSyncApp(
      cloudSyncService: CloudSyncService(
        firestore: firestore,
        auth: auth,
      ),
      enableNativeLaunchSplash: !kIsWeb,
    ),
  );
}

class FlightRosterSyncApp extends StatefulWidget {
  final RosterController? controller;
  final CloudSyncService? cloudSyncService;
  final bool enableNativeLaunchSplash;

  const FlightRosterSyncApp({
    super.key,
    this.controller,
    this.cloudSyncService,
    this.enableNativeLaunchSplash = false,
  });

  @override
  State<FlightRosterSyncApp> createState() => _FlightRosterSyncAppState();
}

class _FlightRosterSyncAppState extends State<FlightRosterSyncApp> {
  late final RosterController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ??
        RosterController(cloudSync: widget.cloudSyncService);
    if (_controller.isLoading) {
      _controller.initialize();
    }
  }

  @override
  void dispose() {
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final homeWidget = HomeShell(controller: _controller);
        return MaterialApp(
          title: 'SkyWorker',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.build(_controller.themeStyle),
          builder: (context, child) {
            return MediaQuery.withClampedTextScaling(
              minScaleFactor: 0.90,
              maxScaleFactor: 1.12,
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: widget.enableNativeLaunchSplash
              ? SkyLaunchSplashOverlay(
                  isAppLoading: _controller.isLoading,
                  child: homeWidget,
                )
              : homeWidget,
        );
      },
    );
  }
}

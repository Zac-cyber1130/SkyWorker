import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;

/// Firebase platform configuration for SkyWorker (`skyworker-953f6`).
///
/// Configured for Web (GitHub Pages / Safari), iOS (native iPhone app),
/// and Android (native Android app).
class DefaultFirebaseOptions {
  static FirebaseOptions? get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      default:
        return null;
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyCI9gvJoyDEFOLNKu9nUQUpZmuK30HnbOE',
    authDomain: 'skyworker-953f6.firebaseapp.com',
    projectId: 'skyworker-953f6',
    storageBucket: 'skyworker-953f6.firebasestorage.app',
    messagingSenderId: '269503645595',
    appId: '1:269503645595:web:a44db5402376bb079e033e',
    measurementId: 'G-KPXRRRY40H',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyB_BkhgrygwQcqtAoI4YjtRGQ7Gp7cNlvc',
    appId: '1:269503645595:android:324b741bc0527e489e033e',
    messagingSenderId: '269503645595',
    projectId: 'skyworker-953f6',
    storageBucket: 'skyworker-953f6.firebasestorage.app',
  );

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyCn5EtJLEDOfxlTN2AyYDKKxyGHf6alqK0',
    appId: '1:269503645595:ios:56f4682b6f5122219e033e',
    messagingSenderId: '269503645595',
    projectId: 'skyworker-953f6',
    storageBucket: 'skyworker-953f6.firebasestorage.app',
    iosBundleId: 'com.skyworker.flightRosterSync',
  );
}

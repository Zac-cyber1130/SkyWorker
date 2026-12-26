import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

import '../models/calendar_event.dart';
import '../models/shared_subscription.dart';

/// Exception thrown when cloud auth operations are attempted before Firebase is configured.
class CloudSyncNotConfiguredException implements Exception {
  final String message;
  const CloudSyncNotConfiguredException(this.message);

  @override
  String toString() => message;
}

/// Result of publishing and verifying a roster against the cloud backend.
class CloudPublishResult {
  final bool success;
  final bool verified;
  final String message;
  final SharedSubscription? subscription;

  const CloudPublishResult({
    required this.success,
    required this.verified,
    required this.message,
    this.subscription,
  });
}

/// Cloud-registered crew owner identity and roster snapshot.
class CloudOwnerProfile {
  final String inviteCode;
  final String ownerName;
  final String ownerEmail;
  final String updatedAt;
  final List<CalendarEvent> events;
  final Map<String, Map<String, dynamic>> aiAnalyses;
  final bool restoredFromCloud;

  const CloudOwnerProfile({
    required this.inviteCode,
    required this.ownerName,
    required this.ownerEmail,
    required this.updatedAt,
    required this.events,
    this.aiAnalyses = const {},
    required this.restoredFromCloud,
  });
}

/// Cloud real-time subscription sync service backed by Firebase
/// (Cloud Firestore + Firebase Auth), with optional REST / local loopback
/// fallback for offline MVP testing.
class CloudSyncService {
  static const String _inviteChars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  static final RegExp _inviteCodeRegex = RegExp(r'^SKY-[A-Z2-9]{6}$');
  static const String collectionSharedRosters = 'shared_rosters';
  static const Duration _restReadTimeout = Duration(seconds: 6);
  static const Duration _serverReadTimeout = Duration(seconds: 8);

  final FirebaseFirestore? firestore;
  final FirebaseAuth? auth;
  final String? syncBaseUrl;
  final http.Client? httpClient;
  final String? _firestoreProjectIdOverride;

  /// Local loopback store when no remote Firebase / REST endpoint is configured.
  final Map<String, SharedSubscription> _loopbackStore = {};

  /// Active Firestore realtime listeners keyed by normalized invite code.
  final Map<String, StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>>
      _realtimeListeners = {};

  CloudSyncService({
    this.firestore,
    this.auth,
    this.syncBaseUrl,
    this.httpClient,
    String? firestoreProjectId,
  }) : _firestoreProjectIdOverride = firestoreProjectId;

  /// Generates a cryptographically secure 6-char invite code in format `SKY-XXXXXX`.
  static String generateSecureInviteCode() {
    final rand = Random.secure();
    final suffix = List.generate(
      6,
      (_) => _inviteChars[rand.nextInt(_inviteChars.length)],
    ).join();
    return 'SKY-$suffix';
  }

  static bool isValidInviteCode(String code) {
    return _inviteCodeRegex.hasMatch(code.trim().toUpperCase());
  }

  bool get isFirebaseReady => firestore != null && auth != null;
  bool get hasRemoteBackend =>
      isFirebaseReady ||
      (syncBaseUrl != null && syncBaseUrl!.trim().isNotEmpty);

  String? get currentUserId => auth?.currentUser?.uid;
  String? get currentUserEmail => auth?.currentUser?.email;
  bool get isAnonymousUser => auth?.currentUser?.isAnonymous ?? false;
  bool get isEmailVerifiedUser =>
      currentUserEmail != null && currentUserEmail!.trim().isNotEmpty;

  /// Resolves the currently persisted Firebase Auth user, waiting briefly for
  /// async Web IndexedDB session restoration when `auth.currentUser` is not
  /// yet populated right after page load.
  Future<User?> resolveCurrentUser() async {
    final auth = this.auth;
    if (auth == null) return null;
    if (auth.currentUser != null) return auth.currentUser;
    try {
      return await auth.authStateChanges().first.timeout(
            const Duration(seconds: 3),
            onTimeout: () => auth.currentUser,
          );
    } catch (_) {
      return auth.currentUser;
    }
  }

  /// Ensures an active Firebase Auth session (waits for persisted Web session
  /// first so it never overwrites a signed-in Email user with an anonymous UID).
  Future<User?> ensureAnonymousSession() async {
    final auth = this.auth;
    if (auth == null) return null;
    final existing = await resolveCurrentUser();
    if (existing != null) return existing;
    final cred = await auth.signInAnonymously();
    return cred.user;
  }

  /// Translates FirebaseAuthException (iOS / Android / Web) into a clear,
  /// actionable Chinese message, ensuring wrong email/password always reports
  /// an explicit password/credential error.
  static String formatAuthError(Object error, {bool isRegistering = false}) {
    if (error is FormatException) return error.message;
    if (error is CloudSyncNotConfiguredException) return error.message;
    if (error is FirebaseAuthException) {
      final code = error.code.trim().toLowerCase();
      final msgUpper = (error.message ?? '').toUpperCase();

      if (code == 'wrong-password' ||
          code == 'invalid-credential' ||
          code == 'invalid_login_credentials' ||
          code == 'invalid-login-credentials' ||
          code == 'user-not-found' ||
          msgUpper.contains('INVALID_LOGIN_CREDENTIALS') ||
          msgUpper.contains('INVALID_PASSWORD') ||
          msgUpper.contains('WRONG_PASSWORD') ||
          msgUpper.contains('CREDENTIAL IS INCORRECT') ||
          msgUpper.contains('EMAIL_NOT_FOUND')) {
        if (isRegistering) {
          return '此 Email 已註冊，但密碼錯誤，請確認密碼後重試';
        }
        return '帳號或密碼錯誤，請重新確認；若尚未註冊請先切換至「註冊 Email」';
      }

      return switch (code) {
        'email-already-in-use' || 'credential-already-in-use' =>
          '此 Email 已註冊，請切換至「登入帳號」並輸入正確密碼',
        'invalid-email' => 'Email 格式不正確，請重新確認',
        'weak-password' => '密碼強度不足，請輸入至少 6 碼密碼',
        'network-request-failed' => '網路連線失敗，請確認網路後重試',
        'too-many-requests' => '密碼錯誤次數過多，請稍後再試',
        'user-disabled' => '此帳號已被停用，請聯絡管理員',
        _ => error.message ?? 'Firebase 驗證失敗（${error.code}）',
      };
    }

    final raw = error.toString();
    final upper = raw.toUpperCase();
    if (upper.contains('INVALID_LOGIN_CREDENTIALS') ||
        upper.contains('INVALID_PASSWORD') ||
        upper.contains('WRONG_PASSWORD') ||
        upper.contains('INVALID-CREDENTIAL')) {
      return isRegistering
          ? '此 Email 已註冊，但密碼錯誤，請確認密碼後重試'
          : '帳號或密碼錯誤，請重新確認；若尚未註冊請先切換至「註冊 Email」';
    }
    return raw;
  }

  Future<void> _refreshAuthToken(User? user) async {
    if (user == null) return;
    try {
      await user.getIdToken(true);
    } catch (_) {
      // Offline-safe: continue with existing token.
    }
  }

  /// Binds an anonymous Firebase user to Email/Password (preserving `ownerUid`
  /// and `inviteCode`), directly registers a new Email account on first launch,
  /// or signs into an existing Email account to restore the user's original
  /// `SKY-XXXXXX` invite code and cloud roster on a new device.
  Future<void> bindOrSignInWithEmail({
    required String email,
    required String password,
    bool isRegistering = true,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    if (normalizedEmail.isEmpty || !normalizedEmail.contains('@')) {
      throw const FormatException('請輸入有效的 Email 信箱');
    }
    if (password.length < 6) {
      throw const FormatException('密碼長度至少需 6 個字元');
    }

    final auth = this.auth;
    if (auth == null) {
      throw const CloudSyncNotConfiguredException(
        '尚未設定 Firebase 平台設定檔（google-services.json / GoogleService-Info.plist），請先完成設定或先以離線匿名模式使用。',
      );
    }

    final current = await resolveCurrentUser();
    final credential = EmailAuthProvider.credential(
      email: normalizedEmail,
      password: password,
    );

    if (isRegistering) {
      if (current != null && current.isAnonymous) {
        try {
          final linked = await current.linkWithCredential(credential);
          await _refreshAuthToken(linked.user ?? auth.currentUser);
          return;
        } on FirebaseAuthException catch (e) {
          if (e.code == 'email-already-in-use' ||
              e.code == 'credential-already-in-use') {
            final signedIn = await auth.signInWithEmailAndPassword(
              email: normalizedEmail,
              password: password,
            );
            await _refreshAuthToken(signedIn.user ?? auth.currentUser);
            return;
          }
          rethrow;
        }
      }

      try {
        final created = await auth.createUserWithEmailAndPassword(
          email: normalizedEmail,
          password: password,
        );
        await _refreshAuthToken(created.user ?? auth.currentUser);
        return;
      } on FirebaseAuthException catch (e) {
        if (e.code == 'email-already-in-use') {
          final signedIn = await auth.signInWithEmailAndPassword(
            email: normalizedEmail,
            password: password,
          );
          await _refreshAuthToken(signedIn.user ?? auth.currentUser);
          return;
        }
        rethrow;
      }
    }

    // Explicit sign-in mode: always sign in directly (Firebase Email Enumeration
    // Protection returns `invalid-credential` instead of `user-not-found`).
    final signedIn = await auth.signInWithEmailAndPassword(
      email: normalizedEmail,
      password: password,
    );
    await _refreshAuthToken(signedIn.user ?? auth.currentUser);
  }

  /// Signs out of the current Firebase Auth session (if any).
  Future<void> signOut() async {
    final auth = this.auth;
    if (auth == null) return;
    await auth.signOut();
  }

  /// Fetches the signed-in crew user's cloud roster profile from Firestore
  /// (preferring fresh server data on Web/mobile to avoid stale IndexedDB cache,
  /// and selecting the richest / most recently updated document when multiple
  /// invite codes exist for the same `ownerUid`).
  Future<CloudOwnerProfile?> fetchCloudOwnerProfile({
    String? preferredCode,
    bool preferServer = true,
  }) async {
    final firestore = this.firestore;
    final auth = this.auth;
    if (firestore == null || auth == null) return null;

    final user = await resolveCurrentUser();
    if (user == null) return null;
    final uid = user.uid;
    final email = user.email ?? '';

    QuerySnapshot<Map<String, dynamic>>? query;
    final ownerQuery = firestore
        .collection(collectionSharedRosters)
        .where('ownerUid', isEqualTo: uid);
    Future<QuerySnapshot<Map<String, dynamic>>?> runOwnerQuery() async {
      if (preferServer) {
        try {
          return await ownerQuery
              .get(const GetOptions(source: Source.server))
              .timeout(_serverReadTimeout);
        } on FirebaseException catch (e) {
          if (e.code == 'permission-denied') rethrow;
          return await ownerQuery.get();
        } catch (_) {
          return await ownerQuery.get();
        }
      }
      return await ownerQuery.get();
    }

    try {
      query = await runOwnerQuery();
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') {
        await _refreshAuthToken(user);
        await Future<void>.delayed(const Duration(milliseconds: 250));
        try {
          query = await runOwnerQuery();
        } catch (_) {
          query = null;
        }
      } else {
        query = null;
      }
    } catch (_) {
      query = null;
    }

    final candidates = <CloudOwnerProfile>[];
    if (query != null) {
      for (final doc in query.docs) {
        final data = doc.data();
        final sub = _parseFirestoreDoc(doc.id, data);
        candidates.add(
          CloudOwnerProfile(
            inviteCode: sub.inviteCode,
            ownerName: sub.ownerName,
            ownerEmail: (data['ownerEmail'] as String?)?.trim().isNotEmpty == true
                ? (data['ownerEmail'] as String).trim()
                : email,
            updatedAt: sub.updatedAt,
            events: sub.events,
            aiAnalyses: sub.aiAnalyses,
            restoredFromCloud: true,
          ),
        );
      }
    }

    // Direct document fallback by preferredCode (uses `allow get: if true`
    // in case list query hits a transient Web auth-token propagation delay).
    final normalizedPreferred = (preferredCode ?? '').trim().toUpperCase();
    if (candidates.isEmpty && isValidInviteCode(normalizedPreferred)) {
      try {
        final docRef = firestore
            .collection(collectionSharedRosters)
            .doc(normalizedPreferred);
        DocumentSnapshot<Map<String, dynamic>> snap;
        if (preferServer) {
          try {
            snap = await docRef
                .get(const GetOptions(source: Source.server))
                .timeout(_serverReadTimeout);
          } catch (_) {
            snap = await docRef.get();
          }
        } else {
          snap = await docRef.get();
        }
        final data = snap.data();
        if (snap.exists && data != null && data['ownerUid'] == uid) {
          final sub = _parseFirestoreDoc(snap.id, data);
          candidates.add(
            CloudOwnerProfile(
              inviteCode: sub.inviteCode,
              ownerName: sub.ownerName,
              ownerEmail:
                  (data['ownerEmail'] as String?)?.trim().isNotEmpty == true
                      ? (data['ownerEmail'] as String).trim()
                      : email,
              updatedAt: sub.updatedAt,
              events: sub.events,
              aiAnalyses: sub.aiAnalyses,
              restoredFromCloud: true,
            ),
          );
        }
      } catch (_) {
        // Ignore fallback error and return null below.
      }
    }

    if (candidates.isEmpty) return null;
    candidates.sort((a, b) {
      // Prefer documents that actually contain roster events over empty shells,
      // then newest updatedAt timestamp.
      final aHasEvents = a.events.isNotEmpty ? 1 : 0;
      final bHasEvents = b.events.isNotEmpty ? 1 : 0;
      if (aHasEvents != bHasEvents) return bHasEvents.compareTo(aHasEvents);
      return b.updatedAt.compareTo(a.updatedAt);
    });
    return candidates.first;
  }

  /// Ensures the authenticated crew user has a globally unique `SKY-XXXXXX`
  /// invite code document in Firestore `shared_rosters/{inviteCode}` bound to
  /// `ownerUid`. Uses a Firestore transaction to prevent invite code collisions.
  ///
  /// If this `ownerUid` already owns a cloud document (e.g., reinstalled App /
  /// switched device / opened Web and signed in with the same Email), restores
  /// their original invite code and cloud roster events.
  Future<CloudOwnerProfile> ensureCloudOwnerInviteCode({
    required String preferredCode,
    required String ownerName,
    required List<CalendarEvent> localEvents,
    Map<String, Map<String, dynamic>> aiAnalyses = const {},
  }) async {
    final trimmedAi = _trimRecentAiAnalyses(aiAnalyses);
    final firestore = this.firestore;
    final auth = this.auth;
    if (firestore == null || auth == null) {
      final code = isValidInviteCode(preferredCode)
          ? preferredCode.trim().toUpperCase()
          : generateSecureInviteCode();
      return CloudOwnerProfile(
        inviteCode: code,
        ownerName: ownerName.trim().isEmpty ? '我的飛行班表' : ownerName.trim(),
        ownerEmail: '',
        updatedAt: DateTime.now().toIso8601String(),
        events: localEvents,
        aiAnalyses: trimmedAi,
        restoredFromCloud: false,
      );
    }

    final user = await ensureAnonymousSession();
    final uid = user!.uid;
    final email = user.email ?? '';

    // 1. Check server first for any existing cloud roster owned by this uid.
    final existing = await fetchCloudOwnerProfile(
      preferredCode: preferredCode,
      preferServer: true,
    );
    if (existing != null) {
      return existing;
    }

    // 2. Register a new globally unique SKY-XXXXXX invite code via Transaction.
    var candidate = isValidInviteCode(preferredCode)
        ? preferredCode.trim().toUpperCase()
        : generateSecureInviteCode();
    final safeOwnerName =
        ownerName.trim().isEmpty ? '我的飛行班表' : ownerName.trim();
    final nowIso = DateTime.now().toUtc().toIso8601String();

    for (var attempt = 0; attempt < 6; attempt++) {
      final docRef =
          firestore.collection(collectionSharedRosters).doc(candidate);
      final created = await firestore.runTransaction<bool>((tx) async {
        final snap = await tx.get(docRef);
        if (snap.exists) {
          final existingOwner = snap.data()?['ownerUid'] as String?;
          if (existingOwner == uid) {
            return true;
          }
          return false;
        }
        tx.set(docRef, {
          'inviteCode': candidate,
          'ownerUid': uid,
          'ownerEmail': email,
          'ownerName': safeOwnerName,
          'events': localEvents.map((e) => e.toInsertMap()).toList(),
          'aiAnalyses': trimmedAi,
          'updatedAt': nowIso,
          'updatedAtServer': FieldValue.serverTimestamp(),
        });
        return true;
      });

      if (created) {
        return CloudOwnerProfile(
          inviteCode: candidate,
          ownerName: safeOwnerName,
          ownerEmail: email,
          updatedAt: nowIso,
          events: localEvents,
          aiAnalyses: trimmedAi,
          restoredFromCloud: false,
        );
      }
      candidate = generateSecureInviteCode();
    }

    throw Exception('無法產生唯一雲端邀請碼，請稍後再試');
  }

  /// Revokes the old invite code document and issues a new unique `SKY-XXXXXX`
  /// invite code bound to the same `ownerUid`.
  Future<String> resetInviteCode({
    required String currentInviteCode,
    required String ownerName,
    required List<CalendarEvent> events,
    Map<String, Map<String, dynamic>> aiAnalyses = const {},
  }) async {
    final oldCode = currentInviteCode.trim().toUpperCase();
    final newCode = generateSecureInviteCode();
    final safeOwnerName =
        ownerName.trim().isEmpty ? '我的飛行班表' : ownerName.trim();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final trimmedAi = _trimRecentAiAnalyses(aiAnalyses);

    final firestore = this.firestore;
    final auth = this.auth;
    if (firestore == null || auth == null) {
      _loopbackStore.remove(oldCode);
      _loopbackStore[newCode] = SharedSubscription(
        inviteCode: newCode,
        ownerName: safeOwnerName,
        updatedAt: nowIso,
        events: events,
        aiAnalyses: trimmedAi,
      );
      return newCode;
    }

    final user = await ensureAnonymousSession();
    final uid = user!.uid;
    final email = user.email ?? '';

    var candidate = newCode;
    for (var attempt = 0; attempt < 6; attempt++) {
      final newRef =
          firestore.collection(collectionSharedRosters).doc(candidate);
      final oldRef = oldCode.isNotEmpty
          ? firestore.collection(collectionSharedRosters).doc(oldCode)
          : null;

      final ok = await firestore.runTransaction<bool>((tx) async {
        final newSnap = await tx.get(newRef);
        if (newSnap.exists) return false;

        if (oldRef != null && oldCode != candidate) {
          final oldSnap = await tx.get(oldRef);
          if (oldSnap.exists && oldSnap.data()?['ownerUid'] == uid) {
            tx.delete(oldRef);
          }
        }

        tx.set(newRef, {
          'inviteCode': candidate,
          'ownerUid': uid,
          'ownerEmail': email,
          'ownerName': safeOwnerName,
          'events': events.map((e) => e.toInsertMap()).toList(),
          'aiAnalyses': trimmedAi,
          'updatedAt': nowIso,
          'updatedAtServer': FieldValue.serverTimestamp(),
        });
        return true;
      });

      if (ok) {
        _loopbackStore.remove(oldCode);
        return candidate;
      }
      candidate = generateSecureInviteCode();
    }

    throw Exception('重設邀請碼失敗，請稍後再試');
  }

  /// Publishes the crew member's roster snapshot to Cloud Firestore (or fallback).
  /// Uses `SetOptions(merge: true)` and omits `aiAnalyses` when empty so another
  /// device without local AI cache never wipes existing cloud AI reports.
  Future<SharedSubscription> publishRoster({
    required String inviteCode,
    required String ownerName,
    required List<CalendarEvent> events,
    Map<String, Map<String, dynamic>> aiAnalyses = const {},
  }) async {
    final normalizedCode = inviteCode.trim().toUpperCase();
    final safeOwnerName =
        ownerName.trim().isEmpty ? '主要上傳者' : ownerName.trim();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final trimmedAi = _trimRecentAiAnalyses(aiAnalyses);
    final existingLoopback = _loopbackStore[normalizedCode];
    final mergedLoopbackAi = <String, Map<String, dynamic>>{
      if (existingLoopback != null) ...existingLoopback.aiAnalyses,
      ...trimmedAi,
    };
    final snapshot = SharedSubscription(
      inviteCode: normalizedCode,
      ownerName: safeOwnerName,
      updatedAt: nowIso,
      events: events,
      aiAnalyses: _trimRecentAiAnalyses(mergedLoopbackAi),
    );

    final firestore = this.firestore;
    final auth = this.auth;
    if (firestore != null && auth != null) {
      final user = await ensureAnonymousSession();
      final docRef =
          firestore.collection(collectionSharedRosters).doc(normalizedCode);

      final payload = <String, dynamic>{
        'inviteCode': snapshot.inviteCode,
        'ownerUid': user!.uid,
        'ownerEmail': user.email ?? '',
        'ownerName': snapshot.ownerName,
        'events': events.map((e) => e.toInsertMap()).toList(),
        if (trimmedAi.isNotEmpty) 'aiAnalyses': trimmedAi,
        'updatedAt': nowIso,
        'updatedAtServer': FieldValue.serverTimestamp(),
      };

      try {
        await docRef.set(payload, SetOptions(merge: true));
      } on FirebaseException catch (e) {
        if (e.code == 'permission-denied') {
          await _refreshAuthToken(user);
          await docRef.set(payload, SetOptions(merge: true));
        } else {
          rethrow;
        }
      }

      _loopbackStore[normalizedCode] = snapshot;
      return snapshot;
    }

    if (syncBaseUrl != null && syncBaseUrl!.trim().isNotEmpty) {
      final uri = Uri.parse('${syncBaseUrl!.trim()}/api/share/publish');
      final resp = await http.post(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'inviteCode': snapshot.inviteCode,
          'ownerName': snapshot.ownerName,
          'events': events.map((e) => e.toInsertMap()).toList(),
          if (trimmedAi.isNotEmpty) 'aiAnalyses': trimmedAi,
        }),
      );
      if (resp.statusCode != 200) {
        throw Exception('雲端同步發佈失敗 (HTTP ${resp.statusCode})');
      }
      _loopbackStore[normalizedCode] = snapshot;
      return snapshot;
    }

    _loopbackStore[normalizedCode] = snapshot;
    return snapshot;
  }

  /// Merges the crew member's monthly AI analysis reports into Firestore
  /// `shared_rosters/{inviteCode}.aiAnalyses` without overwriting `events` or
  /// other months' AI reports.
  Future<bool> publishAiAnalyses({
    required String inviteCode,
    required String ownerName,
    required Map<String, Map<String, dynamic>> aiAnalyses,
  }) async {
    final normalizedCode = inviteCode.trim().toUpperCase();
    final trimmedAi = _trimRecentAiAnalyses(aiAnalyses);
    if (normalizedCode.isEmpty || trimmedAi.isEmpty) return false;

    final safeOwnerName =
        ownerName.trim().isEmpty ? '我的飛行班表' : ownerName.trim();
    final nowIso = DateTime.now().toUtc().toIso8601String();

    final firestore = this.firestore;
    final auth = this.auth;
    if (firestore != null && auth != null) {
      final user = await ensureAnonymousSession();
      final docRef =
          firestore.collection(collectionSharedRosters).doc(normalizedCode);
      final payload = <String, dynamic>{
        'inviteCode': normalizedCode,
        'ownerUid': user!.uid,
        'ownerEmail': user.email ?? '',
        'ownerName': safeOwnerName,
        'aiAnalyses': trimmedAi,
        'updatedAt': nowIso,
        'updatedAtServer': FieldValue.serverTimestamp(),
      };

      try {
        await docRef.set(payload, SetOptions(merge: true));
      } on FirebaseException catch (e) {
        if (e.code == 'permission-denied') {
          await _refreshAuthToken(user);
          await docRef.set(payload, SetOptions(merge: true));
        } else {
          rethrow;
        }
      }
    }

    final existing = _loopbackStore[normalizedCode];
    final mergedAi = <String, Map<String, dynamic>>{
      if (existing != null) ...existing.aiAnalyses,
      ...trimmedAi,
    };
    _loopbackStore[normalizedCode] = SharedSubscription(
      inviteCode: normalizedCode,
      ownerName: existing?.ownerName ?? safeOwnerName,
      updatedAt: nowIso,
      events: existing?.events ?? const [],
      aiAnalyses: _trimRecentAiAnalyses(mergedAi),
    );
    return true;
  }

  /// Publishes the roster to Firebase Firestore and immediately queries the
  /// cloud server back to verify that the uploaded record and events match.
  Future<CloudPublishResult> publishAndVerifyRoster({
    required String inviteCode,
    required String ownerName,
    required List<CalendarEvent> events,
    Map<String, Map<String, dynamic>> aiAnalyses = const {},
  }) async {
    if (!hasRemoteBackend) {
      return const CloudPublishResult(
        success: false,
        verified: false,
        message:
            '尚未設定 Firebase 雲端連線，本機資料已完整保留。請確認網路與設定後，再到「設定 → 共享行事曆」手動補發佈。',
      );
    }

    try {
      final published = await publishRoster(
        inviteCode: inviteCode,
        ownerName: ownerName,
        events: events,
        aiAnalyses: aiAnalyses,
      );

      final verifiedRemote = await fetchSubscribedRoster(
        published.inviteCode,
        forceServer: true,
      );
      if (verifiedRemote == null) {
        return const CloudPublishResult(
          success: false,
          verified: false,
          message:
              '雲端回查找不到剛上傳的班表資料，本機資料已保留。請確認網路通暢後再到「設定 → 共享行事曆」手動補發佈。',
        );
      }

      final matches = _verifySnapshotMatch(
        expectedCode: published.inviteCode,
        expectedEvents: events,
        remote: verifiedRemote,
      );

      if (!matches) {
        return const CloudPublishResult(
          success: false,
          verified: false,
          message:
              '雲端回查比對資料不一致，本機資料已保留。請確認網路通暢後再到「設定 → 共享行事曆」手動補發佈。',
        );
      }

      final aiNote = verifiedRemote.aiAnalyses.isNotEmpty
          ? '、${verifiedRemote.aiAnalyses.length} 個月 AI 報告'
          : '';
      return CloudPublishResult(
        success: true,
        verified: true,
        message:
            '上傳成功！已與 Firebase 雲端比對確認（共 ${verifiedRemote.events.length} 筆行程$aiNote），親友端開啟或手動同步時將自動更新。',
        subscription: verifiedRemote,
      );
    } catch (e) {
      return CloudPublishResult(
        success: false,
        verified: false,
        message:
            '上傳失敗（$e），本機資料已保留。請確認網路通暢後再到「設定 → 共享行事曆」手動補發佈。',
      );
    }
  }

  bool _verifySnapshotMatch({
    required String expectedCode,
    required List<CalendarEvent> expectedEvents,
    required SharedSubscription remote,
  }) {
    if (remote.inviteCode.trim().toUpperCase() !=
        expectedCode.trim().toUpperCase()) {
      return false;
    }
    if (remote.events.length != expectedEvents.length) {
      return false;
    }
    return _eventsFingerprint(expectedEvents) ==
        _eventsFingerprint(remote.events);
  }

  String _eventsFingerprint(List<CalendarEvent> events) {
    final normalized = events
        .map(
          (e) =>
              '${e.dateKey}|${e.code}|${e.title}|${e.startTime}|${e.endTime}|${e.pairingId}',
        )
        .toList()
      ..sort();
    return normalized.join(';;');
  }

  String? _resolveFirestoreProjectId() {
    final override = _firestoreProjectIdOverride?.trim();
    if (override != null && override.isNotEmpty) return override;
    final firestore = this.firestore;
    if (firestore == null) return null;
    try {
      final projectId = firestore.app.options.projectId.trim();
      return projectId.isEmpty ? null : projectId;
    } catch (_) {
      return null;
    }
  }

  /// Fast single-document read via Firestore REST API (`allow get: if true`).
  /// Completely bypasses Firestore WebChannel streaming handshakes, IndexedDB
  /// tab-lease waits, and mobile gRPC cold reconnects.
  Future<({bool handled, SharedSubscription? subscription})>
      _fetchSubscribedRosterViaRest(
    String projectId,
    String normalizedCode,
  ) async {
    final uri = Uri.https(
      'firestore.googleapis.com',
      '/v1/projects/$projectId/databases/(default)/documents/$collectionSharedRosters/$normalizedCode',
    );
    try {
      final client = httpClient;
      final resp = client != null
          ? await client.get(uri).timeout(_restReadTimeout)
          : await http.get(uri).timeout(_restReadTimeout);
      if (resp.statusCode == 200) {
        final body = jsonDecode(resp.body);
        if (body is Map<String, dynamic>) {
          final rawFields = body['fields'];
          if (rawFields is Map) {
            final decoded = decodeFirestoreRestFields(
              Map<String, dynamic>.from(rawFields),
            );
            return (
              handled: true,
              subscription: _parseFirestoreDoc(normalizedCode, decoded),
            );
          }
        }
        return (handled: false, subscription: null);
      }
      if (resp.statusCode == 404) {
        return (handled: true, subscription: null);
      }
      return (handled: false, subscription: null);
    } catch (_) {
      return (handled: false, subscription: null);
    }
  }

  /// Decodes a Firestore REST v1 document `fields` object into a plain Dart
  /// `Map<String, dynamic>` compatible with [_parseFirestoreDoc].
  static Map<String, dynamic> decodeFirestoreRestFields(
    Map<String, dynamic> fields,
  ) {
    final out = <String, dynamic>{};
    fields.forEach((key, value) {
      out[key] = _decodeFirestoreRestValue(value);
    });
    return out;
  }

  static dynamic _decodeFirestoreRestValue(Object? raw) {
    if (raw is! Map) return raw;
    if (raw.containsKey('stringValue')) {
      return raw['stringValue'] as String?;
    }
    if (raw.containsKey('booleanValue')) {
      return raw['booleanValue'] as bool?;
    }
    if (raw.containsKey('integerValue')) {
      final v = raw['integerValue'];
      if (v is int) return v;
      if (v is String) return int.tryParse(v) ?? 0;
      if (v is num) return v.toInt();
      return 0;
    }
    if (raw.containsKey('doubleValue')) {
      final v = raw['doubleValue'];
      if (v is num) return v.toDouble();
      if (v is String) return double.tryParse(v) ?? 0.0;
      return 0.0;
    }
    if (raw.containsKey('timestampValue')) {
      return raw['timestampValue'] as String?;
    }
    if (raw.containsKey('nullValue')) {
      return null;
    }
    if (raw.containsKey('arrayValue')) {
      final arr = raw['arrayValue'];
      if (arr is Map && arr['values'] is List) {
        return (arr['values'] as List)
            .map(_decodeFirestoreRestValue)
            .toList();
      }
      return <dynamic>[];
    }
    if (raw.containsKey('mapValue')) {
      final map = raw['mapValue'];
      if (map is Map && map['fields'] is Map) {
        return decodeFirestoreRestFields(
          Map<String, dynamic>.from(map['fields'] as Map),
        );
      }
      return <String, dynamic>{};
    }
    return null;
  }

  /// Fetches the latest subscribed roster snapshot by exact invite code.
  /// Works without login for Family Mode.
  ///
  /// When [forceServer] or [preferServer] is true (default), tries the
  /// Firestore REST API first (single HTTPS GET, ~0.3-1s) so Web/mobile never
  /// stall on WebChannel handshakes or stale cache, then falls back to the
  /// Firestore SDK with an 8s server timeout and local cache if offline.
  Future<SharedSubscription?> fetchSubscribedRoster(
    String inviteCode, {
    bool forceServer = false,
    bool preferServer = true,
  }) async {
    final normalizedCode = inviteCode.trim().toUpperCase();
    if (normalizedCode.isEmpty) return null;

    final projectId = _resolveFirestoreProjectId();
    if ((forceServer || preferServer) &&
        projectId != null &&
        projectId.isNotEmpty) {
      final restResult =
          await _fetchSubscribedRosterViaRest(projectId, normalizedCode);
      if (restResult.handled) {
        return restResult.subscription;
      }
    }

    final firestore = this.firestore;
    if (firestore != null) {
      final docRef =
          firestore.collection(collectionSharedRosters).doc(normalizedCode);
      DocumentSnapshot<Map<String, dynamic>> snap;
      if (forceServer) {
        snap = await docRef
            .get(const GetOptions(source: Source.server))
            .timeout(_serverReadTimeout);
      } else if (preferServer) {
        try {
          snap = await docRef
              .get(const GetOptions(source: Source.server))
              .timeout(_serverReadTimeout);
        } catch (_) {
          snap = await docRef.get();
        }
      } else {
        snap = await docRef.get();
      }
      if (!snap.exists || snap.data() == null) return null;
      return _parseFirestoreDoc(snap.id, snap.data()!);
    }

    if (syncBaseUrl != null && syncBaseUrl!.trim().isNotEmpty) {
      final uri = Uri.parse(
        '${syncBaseUrl!.trim()}/api/share/subscribe/${Uri.encodeComponent(normalizedCode)}',
      );
      final client = httpClient;
      final resp = client != null
          ? await client.get(uri).timeout(_restReadTimeout)
          : await http.get(uri).timeout(_restReadTimeout);
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final rawEvents = (data['events'] as List<dynamic>? ?? [])
            .whereType<Map<String, dynamic>>()
            .map(CalendarEvent.fromMap)
            .toList();
        return SharedSubscription(
          inviteCode: normalizedCode,
          ownerName: data['ownerName'] as String? ?? '親友班表',
          updatedAt:
              data['updatedAt'] as String? ?? DateTime.now().toIso8601String(),
          events: rawEvents,
          aiAnalyses: _parseAiAnalysesMap(data['aiAnalyses']),
        );
      }
      if (resp.statusCode == 404) return null;
      throw Exception('雲端訂閱拉取失敗 (HTTP ${resp.statusCode})');
    }

    return _loopbackStore[normalizedCode];
  }

  /// Subscribes to live Firestore `snapshots()` updates for [inviteCode].
  /// Firestore's built-in offline persistence automatically syncs updates
  /// when the device reconnects.
  void subscribeRealtimeRoster(
    String inviteCode,
    void Function(SharedSubscription updated) onUpdate,
  ) {
    final firestore = this.firestore;
    if (firestore == null) return;

    final normalizedCode = inviteCode.trim().toUpperCase();
    if (normalizedCode.isEmpty ||
        _realtimeListeners.containsKey(normalizedCode)) {
      return;
    }

    final sub = firestore
        .collection(collectionSharedRosters)
        .doc(normalizedCode)
        .snapshots()
        .listen(
      (snap) {
        final data = snap.data();
        if (!snap.exists || data == null) return;
        try {
          onUpdate(_parseFirestoreDoc(snap.id, data));
        } catch (_) {
          // Ignore malformed snapshot payloads.
        }
      },
      onError: (_) {
        // Offline-safe: manual sync button and Firestore reconnect handle recovery.
      },
    );

    _realtimeListeners[normalizedCode] = sub;
  }

  Future<void> unsubscribeRealtimeRoster(String inviteCode) async {
    final normalizedCode = inviteCode.trim().toUpperCase();
    final sub = _realtimeListeners.remove(normalizedCode);
    await sub?.cancel();
  }

  Future<void> disposeRealtimeListeners() async {
    final subs = List<StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>>
        .from(_realtimeListeners.values);
    _realtimeListeners.clear();
    for (final sub in subs) {
      await sub.cancel();
    }
  }

  static Map<String, Map<String, dynamic>> _trimRecentAiAnalyses(
    Map<String, Map<String, dynamic>> input, {
    int maxMonths = 12,
  }) {
    if (input.isEmpty) return const {};
    final entries = input.entries
        .where((e) => RegExp(r'^\d{4}-\d{2}$').hasMatch(e.key.trim()))
        .toList()
      ..sort((a, b) => b.key.compareTo(a.key));
    return {
      for (final e in entries.take(maxMonths))
        e.key.trim(): _deepCastMap(e.value),
    };
  }

  static Map<String, dynamic> _deepCastMap(Map raw) {
    final out = <String, dynamic>{};
    raw.forEach((key, value) {
      final k = key.toString();
      if (value is Map) {
        out[k] = _deepCastMap(value);
      } else if (value is List) {
        out[k] = value
            .map((item) => item is Map ? _deepCastMap(item) : item)
            .toList();
      } else {
        out[k] = value;
      }
    });
    return out;
  }

  static Map<String, Map<String, dynamic>> _parseAiAnalysesMap(Object? raw) {
    if (raw == null) return const {};
    Object? decoded = raw;
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        decoded = jsonDecode(raw);
      } catch (_) {
        return const {};
      }
    }
    if (decoded is! Map) return const {};
    final out = <String, Map<String, dynamic>>{};
    decoded.forEach((key, value) {
      final ym = key.toString().trim();
      if (RegExp(r'^\d{4}-\d{2}$').hasMatch(ym) && value is Map) {
        out[ym] = _deepCastMap(value);
      }
    });
    return out;
  }

  SharedSubscription _parseFirestoreDoc(
    String docId,
    Map<String, dynamic> data,
  ) {
    final rawEventsField = data['events'];
    List<dynamic> decodedList;
    if (rawEventsField is List) {
      decodedList = rawEventsField;
    } else if (rawEventsField is String && rawEventsField.isNotEmpty) {
      decodedList = jsonDecode(rawEventsField) as List<dynamic>;
    } else {
      decodedList = const [];
    }

    final events = decodedList
        .whereType<Map>()
        .map((e) => CalendarEvent.fromMap(Map<String, dynamic>.from(e)))
        .toList();

    final rawUpdatedAt = data['updatedAt'];
    String updatedAtIso;
    if (rawUpdatedAt is Timestamp) {
      updatedAtIso = rawUpdatedAt.toDate().toUtc().toIso8601String();
    } else if (rawUpdatedAt is String && rawUpdatedAt.isNotEmpty) {
      updatedAtIso = rawUpdatedAt;
    } else {
      updatedAtIso = DateTime.now().toUtc().toIso8601String();
    }

    return SharedSubscription(
      inviteCode:
          (data['inviteCode'] as String? ?? docId).trim().toUpperCase(),
      ownerName: (data['ownerName'] as String?)?.trim().isNotEmpty == true
          ? (data['ownerName'] as String).trim()
          : '親友班表',
      updatedAt: updatedAtIso,
      events: events,
      aiAnalyses: _parseAiAnalysesMap(data['aiAnalyses']),
    );
  }
}

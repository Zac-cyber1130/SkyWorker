import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../data/local_database.dart';
import '../models/calendar_event.dart';
import '../models/flight_code.dart';
import '../models/shared_subscription.dart';
import '../services/ai_analysis_service.dart';
import '../services/cloud_sync_service.dart';
import '../services/flight_code_ota_service.dart';
import '../services/flight_status_service.dart';
import '../services/secure_storage_service.dart';
import '../theme/app_theme.dart';

enum AppUserMode {
  unset,
  crew,
  family,
}

extension AppUserModeX on AppUserMode {
  String get key => switch (this) {
        AppUserMode.unset => '',
        AppUserMode.crew => 'crew',
        AppUserMode.family => 'family',
      };

  String get displayName => switch (this) {
        AppUserMode.unset => '尚未選擇',
        AppUserMode.crew => '組員模式',
        AppUserMode.family => '親友模式',
      };

  static AppUserMode fromKey(String? raw) {
    return switch (raw) {
      'crew' => AppUserMode.crew,
      'family' => AppUserMode.family,
      _ => AppUserMode.unset,
    };
  }
}

class SubscriptionSyncSummary {
  final int totalCount;
  final int syncedCount;
  final int failedCount;
  final String? errorMessage;

  const SubscriptionSyncSummary({
    required this.totalCount,
    required this.syncedCount,
    required this.failedCount,
    this.errorMessage,
  });

  bool get allSucceeded => failedCount == 0 && errorMessage == null;
}

class RosterController extends ChangeNotifier {
  final LocalDatabase _db;
  final CloudSyncService _cloudSync;
  final SecureStorageService _secureStorage;
  final FlightCodeOtaService _flightCodeOta;

  bool _disposed = false;

  RosterController({
    LocalDatabase? database,
    CloudSyncService? cloudSync,
    SecureStorageService? secureStorage,
    FlightCodeOtaService? flightCodeOtaService,
  })  : _db = database ?? LocalDatabase(),
        _cloudSync = cloudSync ?? CloudSyncService(),
        _secureStorage = secureStorage ?? SecureStorageService(),
        _flightCodeOta = flightCodeOtaService ?? const FlightCodeOtaService();

  bool _isLoading = true;
  bool get isLoading => _isLoading;

  AppUserMode _appMode = AppUserMode.unset;
  AppUserMode get appMode => _appMode;
  bool get needsOnboarding => _appMode == AppUserMode.unset;
  bool get isCrewMode => _appMode == AppUserMode.crew;
  bool get isFamilyMode => _appMode == AppUserMode.family;

  AppThemeStyle _themeStyle = AppThemeStyle.starluxGold;
  AppThemeStyle get themeStyle => _themeStyle;

  String _geminiApiKey = '';
  String get geminiApiKey => _geminiApiKey;

  String _ownerShareCode = '';
  String get ownerShareCode => _ownerShareCode;

  String _ownerDisplayName = '我的飛行班表';
  String get ownerDisplayName => _ownerDisplayName;

  String _ownerEmail = '';
  String get ownerEmail => _ownerEmail;

  bool _autoCloudSync = true;
  bool get autoCloudSync => _autoCloudSync;

  String _lastPublishedAt = '';
  String get lastPublishedAt => _lastPublishedAt;

  bool _isSyncingSubscriptions = false;
  bool get isSyncingSubscriptions => _isSyncingSubscriptions;

  bool _isSyncingAiToCloud = false;
  bool get isSyncingAiToCloud => _isSyncingAiToCloud;

  String? _lastAiCloudSyncError;
  String? get lastAiCloudSyncError => _lastAiCloudSyncError;

  String _lastAiCloudSyncedAt = '';
  String get lastAiCloudSyncedAt => _lastAiCloudSyncedAt;

  String? _verifiedCloudOwnerCode;
  String? _verifiedCloudOwnerUid;

  int _otaFlightCodesVersion = 0;
  int get otaFlightCodesVersion => _otaFlightCodesVersion;

  String _otaFlightCodesSeason = '';
  String get otaFlightCodesSeason => _otaFlightCodesSeason;

  String _otaFlightCodesUpdatedAt = '';
  String get otaFlightCodesUpdatedAt => _otaFlightCodesUpdatedAt;

  String _otaFlightCodesCheckedAt = '';
  String get otaFlightCodesCheckedAt => _otaFlightCodesCheckedAt;

  bool _isCheckingFlightCodeOta = false;
  bool get isCheckingFlightCodeOta => _isCheckingFlightCodeOta;

  Set<String> _userEditedFlightCodes = <String>{};
  Set<String> get userEditedFlightCodes =>
      Set.unmodifiable(_userEditedFlightCodes);

  bool _isWebAccessUnlocked = false;
  bool get isWebAccessUnlocked => _isWebAccessUnlocked;

  bool get isFirebaseReady => _cloudSync.isFirebaseReady;
  bool get hasRemoteBackend => _cloudSync.hasRemoteBackend;
  bool get isEmailVerified =>
      _ownerEmail.trim().isNotEmpty || _cloudSync.isEmailVerifiedUser;

  List<FlightCode> _flightCodes = [];
  List<FlightCode> get flightCodes => List.unmodifiable(_flightCodes);

  Map<String, FlightCode> get flightCodeMap => {
        for (final item in _flightCodes) item.normalizedCode: item,
      };

  List<CalendarEvent> _events = [];
  List<CalendarEvent> get events => List.unmodifiable(_events);

  List<SharedSubscription> _subscriptions = [];
  List<SharedSubscription> get subscriptions =>
      List.unmodifiable(_subscriptions);

  /// When null, calendar shows the user's own roster.
  /// When non-null, calendar shows that subscribed family member's roster (read-only).
  String? _activeSubscriptionCode;
  String? get activeSubscriptionCode => _activeSubscriptionCode;

  SharedSubscription? get activeSubscription {
    if (_activeSubscriptionCode == null) return null;
    for (final s in _subscriptions) {
      if (s.inviteCode == _activeSubscriptionCode) return s;
    }
    return null;
  }

  bool get isViewingSharedRoster => activeSubscription != null;

  List<CalendarEvent> get activeEvents =>
      activeSubscription?.events ?? _events;

  Map<String, List<CalendarEvent>> _activeEventsByDate = {};

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  Future<void> initialize() async {
    _isLoading = true;
    _safeNotify();
    try {
      await _reloadAll();
    } finally {
      _isLoading = false;
      _safeNotify();
    }
    // Perform one-time cloud sync per app launch without blocking local UI load.
    unawaited(_syncCloudOnceOnLaunch());
  }

  Future<void> _reloadAll() async {
    final settings = await _db.getAllSettings();
    _appMode = AppUserModeX.fromKey(settings['app_mode']);
    _themeStyle = AppThemeStyleX.fromKey(settings['theme_style']);
    _ownerDisplayName = settings['owner_display_name'] ?? '我的飛行班表';
    _ownerEmail = settings['owner_email'] ?? _cloudSync.currentUserEmail ?? '';
    _autoCloudSync = (settings['auto_cloud_sync'] ?? '1') == '1';
    _lastPublishedAt = settings['last_published_at'] ?? '';
    _isWebAccessUnlocked = (settings['web_access_unlocked'] ?? '0') == '1';
    _otaFlightCodesVersion =
        int.tryParse((settings['ota_flight_codes_version'] ?? '').trim()) ?? 0;
    _otaFlightCodesSeason = settings['ota_flight_codes_season'] ?? '';
    _otaFlightCodesUpdatedAt = settings['ota_flight_codes_updated_at'] ?? '';
    _otaFlightCodesCheckedAt = settings['ota_flight_codes_checked_at'] ?? '';
    _userEditedFlightCodes =
        _parseUserEditedFlightCodes(settings['user_edited_flight_codes']);

    // Load Gemini API key from encrypted flutter_secure_storage and migrate/wipe
    // any legacy plaintext copy from SQLite / localStorage.
    var secureKey = await _secureStorage.readGeminiApiKey();
    final legacyPlaintextKey = (settings['gemini_api_key'] ?? '').trim();
    if (legacyPlaintextKey.isNotEmpty) {
      if (secureKey.isEmpty) {
        await _secureStorage.writeGeminiApiKey(legacyPlaintextKey);
        secureKey = legacyPlaintextKey;
      }
      await _db.deleteSetting('gemini_api_key');
    } else if (settings.containsKey('gemini_api_key')) {
      await _db.deleteSetting('gemini_api_key');
    }
    _geminiApiKey = secureKey;

    var code = settings['owner_share_code'] ?? '';
    if (!CloudSyncService.isValidInviteCode(code)) {
      code = CloudSyncService.generateSecureInviteCode();
      await _db.setSetting('owner_share_code', code);
    }
    _ownerShareCode = code;

    _flightCodes = await _db.getAllFlightCodes();
    _events = await _db.getAllCalendarEvents();
    _subscriptions = await _db.getAllSubscriptions();

    _loadAiAnalysisCache(settings['ai_analysis_cache_v1']);

    if (_appMode == AppUserMode.family &&
        _activeSubscriptionCode == null &&
        _subscriptions.isNotEmpty) {
      _activeSubscriptionCode = _subscriptions.first.inviteCode;
    }

    _rebuildEventIndex();
  }

  /// One-time cloud sync executed once on each app launch (replaces continuous
  /// Firestore `snapshots()` listeners to avoid excessive cloud reads, and
  /// ensures Web / multi-device crew accounts pull their latest cloud roster).
  Future<void> _syncCloudOnceOnLaunch() async {
    if (_disposed) return;

    if (_appMode == AppUserMode.crew && _cloudSync.isFirebaseReady) {
      try {
        final profile = await syncMyRosterFromCloud(onlyIfNewerOrEmpty: true);
        if (!_disposed && _hasLocalAiAheadOfCloud(profile?.aiAnalyses)) {
          await syncSelfAiAnalysesToCloud();
        }
      } catch (_) {
        // Offline-safe: keep local cached events.
      }
    }

    if (_disposed) return;

    if (_subscriptions.isNotEmpty) {
      try {
        await refreshSubscriptions();
      } catch (_) {
        // Offline-safe: keep local cached subscriptions.
      }
    }

    if (_disposed) return;

    // Silently check for seasonal OTA flight-code updates at most once per 24h.
    try {
      await checkAndApplyFlightCodeOta(force: false);
    } catch (_) {
      // Offline-safe: keep bundled or previously synced flight codes.
    }
  }

  bool _hasLocalAiAheadOfCloud(Map<String, Map<String, dynamic>>? cloudAi) {
    final localSelf = _exportSelfAiAnalysesForCloud();
    if (localSelf.isEmpty) return false;
    if (cloudAi == null || cloudAi.isEmpty) return true;
    for (final entry in localSelf.entries) {
      final remoteEntry = cloudAi[entry.key];
      if (remoteEntry == null) return true;
      final localIso = (entry.value['analyzedAtIso'] as String? ?? '').trim();
      final remoteIso = (remoteEntry['analyzedAtIso'] as String? ?? '').trim();
      if (_isCloudTimestampNewer(localIso, remoteIso)) {
        return true;
      }
    }
    return false;
  }

  bool _isCloudTimestampNewer(String cloudIso, String localIso) {
    final c = cloudIso.trim();
    final l = localIso.trim();
    if (c.isEmpty) return false;
    if (l.isEmpty) return true;
    final cDt = DateTime.tryParse(c);
    final lDt = DateTime.tryParse(l);
    if (cDt != null && lDt != null) {
      return cDt.isAfter(lDt);
    }
    return c.compareTo(l) > 0;
  }

  /// Pulls the authenticated crew user's cloud roster from Firebase Firestore.
  /// Useful on Web/multi-device launch or when manually tapping "從雲端同步".
  Future<CloudOwnerProfile?> syncMyRosterFromCloud({
    bool onlyIfNewerOrEmpty = false,
  }) async {
    if (!_cloudSync.isFirebaseReady) return null;

    final profile = await _cloudSync.fetchCloudOwnerProfile(
      preferredCode: _ownerShareCode,
      preferServer: true,
    );
    if (profile == null || _disposed) return null;

    var changed = false;

    if (profile.inviteCode.isNotEmpty &&
        profile.inviteCode != _ownerShareCode) {
      _ownerShareCode = profile.inviteCode;
      await _db.setSetting('owner_share_code', _ownerShareCode);
      changed = true;
    }
    if (profile.ownerName.isNotEmpty &&
        profile.ownerName != _ownerDisplayName) {
      _ownerDisplayName = profile.ownerName;
      await _db.setSetting('owner_display_name', _ownerDisplayName);
      changed = true;
    }
    if (profile.ownerEmail.isNotEmpty && profile.ownerEmail != _ownerEmail) {
      _ownerEmail = profile.ownerEmail;
      await _db.setSetting('owner_email', _ownerEmail);
      changed = true;
    }

    final shouldReplaceEvents = !onlyIfNewerOrEmpty
        ? (profile.events.isNotEmpty ||
            _isCloudTimestampNewer(profile.updatedAt, _lastPublishedAt))
        : (profile.events.isNotEmpty &&
            (_events.isEmpty ||
                _isCloudTimestampNewer(profile.updatedAt, _lastPublishedAt)));

    if (shouldReplaceEvents) {
      await _db.replaceAllCalendarEvents(profile.events);
      _events = await _db.getAllCalendarEvents();
      _lastPublishedAt = profile.updatedAt;
      await _db.setSetting('last_published_at', _lastPublishedAt);
      _rebuildEventIndex();
      changed = true;
    }

    if (profile.aiAnalyses.isNotEmpty) {
      final aiChanged = await _importAiAnalysesFromCloud(
        ownerPrefix: 'self',
        aiAnalyses: profile.aiAnalyses,
      );
      if (aiChanged) changed = true;
    }

    _verifiedCloudOwnerCode = _ownerShareCode;
    _verifiedCloudOwnerUid = _cloudSync.currentUserId;

    if (changed) {
      _safeNotify();
    }
    return profile;
  }

  // -------------------- Onboarding & Auth --------------------

  Future<void> enterFamilyMode() async {
    await _db.setSetting('app_mode', AppUserMode.family.key);
    _appMode = AppUserMode.family;
    if (_activeSubscriptionCode == null && _subscriptions.isNotEmpty) {
      _activeSubscriptionCode = _subscriptions.first.inviteCode;
    }
    _rebuildEventIndex();
    _safeNotify();
    if (_subscriptions.isNotEmpty) {
      unawaited(refreshSubscriptions());
    }
  }

  Future<void> enterCrewModeAnonymously() async {
    await _db.setSetting('app_mode', AppUserMode.crew.key);

    if (_cloudSync.isFirebaseReady) {
      try {
        await _cloudSync.ensureAnonymousSession();
        final profile = await _cloudSync.ensureCloudOwnerInviteCode(
          preferredCode: _ownerShareCode,
          ownerName: _ownerDisplayName,
          localEvents: _events,
          aiAnalyses: _exportSelfAiAnalysesForCloud(),
        );
        _ownerShareCode = profile.inviteCode;
        _verifiedCloudOwnerCode = _ownerShareCode;
        _verifiedCloudOwnerUid = _cloudSync.currentUserId;
        await _db.setSetting('owner_share_code', _ownerShareCode);
        if (profile.aiAnalyses.isNotEmpty) {
          await _importAiAnalysesFromCloud(
            ownerPrefix: 'self',
            aiAnalyses: profile.aiAnalyses,
          );
        }
      } catch (_) {
        // Offline-safe: keep locally generated secure SKY-XXXXXX invite code.
      }
    }

    _appMode = AppUserMode.crew;
    _activeSubscriptionCode = null;
    _rebuildEventIndex();
    _safeNotify();
  }

  Future<void> switchAppMode(AppUserMode mode) async {
    if (mode == AppUserMode.family) {
      await enterFamilyMode();
    } else if (mode == AppUserMode.crew) {
      await enterCrewModeAnonymously();
    }
  }

  /// Binds the current anonymous Firebase user to Email/Password, directly
  /// registers a new Email account, or signs into an existing Email account on
  /// a new device / Web to restore the original `SKY-XXXXXX` invite code and
  /// cloud roster.
  Future<CloudOwnerProfile> bindOrSignInCrewEmail({
    required String email,
    required String password,
    bool isRegistering = true,
  }) async {
    await _cloudSync.bindOrSignInWithEmail(
      email: email,
      password: password,
      isRegistering: isRegistering,
    );
    final profile = await _cloudSync.ensureCloudOwnerInviteCode(
      preferredCode: _ownerShareCode,
      ownerName: _ownerDisplayName,
      localEvents: _events,
      aiAnalyses: _exportSelfAiAnalysesForCloud(),
    );

    _appMode = AppUserMode.crew;
    _activeSubscriptionCode = null;
    _ownerShareCode = profile.inviteCode;
    _verifiedCloudOwnerCode = _ownerShareCode;
    _verifiedCloudOwnerUid = _cloudSync.currentUserId;
    _ownerDisplayName = profile.ownerName;
    _ownerEmail = profile.ownerEmail.isNotEmpty
        ? profile.ownerEmail
        : email.trim().toLowerCase();
    _lastPublishedAt = profile.updatedAt;

    await _db.setSetting('app_mode', _appMode.key);
    await _db.setSetting('owner_share_code', _ownerShareCode);
    await _db.setSetting('owner_display_name', _ownerDisplayName);
    await _db.setSetting('owner_email', _ownerEmail);
    await _db.setSetting('last_published_at', _lastPublishedAt);

    if (profile.restoredFromCloud && profile.events.isNotEmpty) {
      await _db.replaceAllCalendarEvents(profile.events);
      _events = await _db.getAllCalendarEvents();
    }
    if (profile.aiAnalyses.isNotEmpty) {
      await _importAiAnalysesFromCloud(
        ownerPrefix: 'self',
        aiAnalyses: profile.aiAnalyses,
      );
    }

    _rebuildEventIndex();
    _safeNotify();
    return profile;
  }

  /// Signs out of the currently bound crew Email account, clears stored auth
  /// metadata, and returns the user to onboarding so they can switch accounts
  /// or use anonymous/family mode without deleting local calendar events.
  Future<void> signOutCrewAccount() async {
    try {
      await _cloudSync.signOut();
    } catch (_) {
      // Proceed with local sign-out even when offline.
    }

    final freshCode = CloudSyncService.generateSecureInviteCode();
    await _db.setSetting('owner_email', '');
    await _db.setSetting('last_published_at', '');
    await _db.setSetting('owner_share_code', freshCode);
    await _db.setSetting('app_mode', '');

    _ownerEmail = '';
    _lastPublishedAt = '';
    _ownerShareCode = freshCode;
    _verifiedCloudOwnerCode = null;
    _verifiedCloudOwnerUid = null;
    _appMode = AppUserMode.unset;
    _activeSubscriptionCode = null;

    _rebuildEventIndex();
    notifyListeners();
  }

  /// Revokes the old invite code and issues a new unique `SKY-XXXXXX` code.
  Future<String> resetOwnerInviteCode() async {
    final newCode = await _cloudSync.resetInviteCode(
      currentInviteCode: _ownerShareCode,
      ownerName: _ownerDisplayName,
      events: _events,
      aiAnalyses: _exportSelfAiAnalysesForCloud(),
    );
    _ownerShareCode = newCode;
    _verifiedCloudOwnerCode = newCode;
    _verifiedCloudOwnerUid = _cloudSync.currentUserId;
    await _db.setSetting('owner_share_code', _ownerShareCode);
    notifyListeners();
    return newCode;
  }

  // -------------------- Event Indexing & Queries --------------------

  void _rebuildEventIndex() {
    final map = <String, List<CalendarEvent>>{};
    for (final event in activeEvents) {
      map.putIfAbsent(event.dateKey, () => []).add(event);
    }
    _activeEventsByDate = map;
  }

  List<CalendarEvent> eventsForDate(DateTime date) {
    final key = CalendarEvent.formatDateKey(date);
    return List.unmodifiable(_activeEventsByDate[key] ?? const []);
  }

  /// Returns events to display in the day detail section.
  /// If any event on [date] belongs to a multi-day round-trip [pairingId],
  /// includes the entire pairing (outbound + layover + return) sorted chronologically.
  List<CalendarEvent> detailEventsForDate(DateTime date) {
    final dayEvents = eventsForDate(date);
    final pairingIds = dayEvents
        .map((e) => e.pairingId)
        .where((id) => id.isNotEmpty)
        .toSet();
    if (pairingIds.isEmpty) return dayEvents;

    final combined = <CalendarEvent>[];
    final seenIds = <String>{};

    for (final ev in activeEvents) {
      final matchesDay = ev.dateKey == CalendarEvent.formatDateKey(date);
      final matchesPairing =
          ev.pairingId.isNotEmpty && pairingIds.contains(ev.pairingId);
      if (matchesDay || matchesPairing) {
        final dedupKey = '${ev.id ?? ''}_${ev.dateKey}_${ev.code}';
        if (seenIds.add(dedupKey)) {
          combined.add(ev);
        }
      }
    }
    combined.sort((a, b) => a.dateKey.compareTo(b.dateKey));
    return List.unmodifiable(combined);
  }

  List<CalendarEvent> eventsForMonth(int year, int month) {
    final prefix =
        '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-';
    return activeEvents.where((e) => e.dateKey.startsWith(prefix)).toList();
  }

  int countEventsInMonth(int year, int month) {
    return eventsForMonth(year, month).length;
  }

  // -------------------- Settings & Theme --------------------

  Future<void> setThemeStyle(AppThemeStyle style) async {
    _themeStyle = style;
    await _db.setSetting('theme_style', style.key);
    notifyListeners();
  }

  Future<void> setGeminiApiKey(String key) async {
    _geminiApiKey = key.trim();
    if (_geminiApiKey.isEmpty) {
      await _secureStorage.deleteGeminiApiKey();
    } else {
      await _secureStorage.writeGeminiApiKey(_geminiApiKey);
    }
    // Never store Gemini API key in plaintext SQLite / localStorage.
    await _db.deleteSetting('gemini_api_key');
    _safeNotify();
  }

  Future<int> syncBundledDefaultCodes() async {
    final count = await _db.syncBundledDefaultCodes(overwriteExisting: true);
    _flightCodes = await _db.getAllFlightCodes();
    _safeNotify();
    return count;
  }

  // -------------------- AI Monthly Roster Analysis --------------------

  final Map<String, AiAnalysisResult> _aiAnalysisCache = {};

  String _aiCacheKey(int year, int month) {
    final owner = _activeSubscriptionCode ?? 'self';
    final ym =
        '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}';
    return '${owner}_$ym';
  }

  AiAnalysisResult? cachedAiAnalysis(int year, int month) {
    return _aiAnalysisCache[_aiCacheKey(year, month)];
  }

  /// Returns `YYYY-MM` months that have a synced/cached Gemini AI report for
  /// the currently viewed owner (`self` or active subscribed invite code),
  /// sorted newest first.
  List<String> syncedAiMonthsForActiveOwner() {
    final owner = _activeSubscriptionCode ?? 'self';
    final prefix = '${owner}_';
    final months = <String>[];
    for (final entry in _aiAnalysisCache.entries) {
      if (!entry.key.startsWith(prefix) || !entry.value.usedGemini) continue;
      final ym = entry.key.substring(prefix.length);
      if (RegExp(r'^\d{4}-\d{2}$').hasMatch(ym)) {
        months.add(ym);
      }
    }
    months.sort((a, b) => b.compareTo(a));
    return months;
  }

  void _loadAiAnalysisCache(String? rawJson) {
    _aiAnalysisCache.clear();
    if (rawJson == null || rawJson.trim().isEmpty) return;
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map<String, dynamic>) return;
      for (final entry in decoded.entries) {
        if (entry.value is Map<String, dynamic>) {
          final parsed = AiAnalysisResult.fromJson(
            entry.value as Map<String, dynamic>,
          );
          if (parsed.usedGemini) {
            _aiAnalysisCache[entry.key] = parsed;
          }
        }
      }
    } catch (_) {
      // Ignore corrupt cache entries gracefully.
    }
  }

  Future<void> _persistAiAnalysisCache() async {
    try {
      final payload = <String, dynamic>{
        for (final entry in _aiAnalysisCache.entries)
          entry.key: entry.value.toJson(),
      };
      await _db.setSetting('ai_analysis_cache_v1', jsonEncode(payload));
    } catch (_) {
      // Non-fatal: in-memory cache remains active for the current session.
    }
  }

  static const int _maxSyncedAiMonths = 12;

  Map<String, Map<String, dynamic>> _exportSelfAiAnalysesForCloud() {
    final entries = <MapEntry<String, Map<String, dynamic>>>[];
    for (final entry in _aiAnalysisCache.entries) {
      if (!entry.key.startsWith('self_') || !entry.value.usedGemini) continue;
      final ym = entry.key.substring('self_'.length);
      if (RegExp(r'^\d{4}-\d{2}$').hasMatch(ym)) {
        entries.add(MapEntry(ym, entry.value.toJson()));
      }
    }
    entries.sort((a, b) => b.key.compareTo(a.key));
    final trimmed = entries.take(_maxSyncedAiMonths);
    return {for (final e in trimmed) e.key: e.value};
  }

  Future<bool> _importAiAnalysesFromCloud({
    required String ownerPrefix,
    required Map<String, Map<String, dynamic>> aiAnalyses,
    bool replaceExistingForOwner = false,
  }) async {
    var changed = false;
    final prefix = '${ownerPrefix}_';

    if (replaceExistingForOwner && aiAnalyses.isNotEmpty) {
      final staleKeys = _aiAnalysisCache.keys
          .where((k) => k.startsWith(prefix))
          .toList();
      for (final k in staleKeys) {
        final ym = k.substring(prefix.length);
        if (!aiAnalyses.containsKey(ym)) {
          _aiAnalysisCache.remove(k);
          changed = true;
        }
      }
    }

    for (final entry in aiAnalyses.entries) {
      final ym = entry.key.trim();
      if (!RegExp(r'^\d{4}-\d{2}$').hasMatch(ym)) continue;
      try {
        final parsed = AiAnalysisResult.fromJson(entry.value);
        if (!parsed.usedGemini) continue;
        final cacheKey = '$prefix$ym';
        final existing = _aiAnalysisCache[cacheKey];
        if (replaceExistingForOwner ||
            existing == null ||
            _isCloudTimestampNewer(
              parsed.analyzedAtIso,
              existing.analyzedAtIso,
            )) {
          _aiAnalysisCache[cacheKey] = parsed;
          changed = true;
        }
      } catch (_) {
        // Ignore malformed cloud AI entries gracefully.
      }
    }

    if (changed) {
      await _persistAiAnalysisCache();
    }
    return changed;
  }

  Future<void> saveCachedAiAnalysis(
    int year,
    int month,
    AiAnalysisResult result,
  ) async {
    if (!result.usedGemini) return;
    _aiAnalysisCache[_aiCacheKey(year, month)] = result;
    await _persistAiAnalysisCache();
    _safeNotify();
  }

  /// Ensures the crew member's cloud invite code is registered once per
  /// session/UID, avoiding redundant `where('ownerUid')` collection queries on
  /// every subsequent roster or AI upload.
  Future<void> _ensureOwnerInviteCodeIfNeeded(
    Map<String, Map<String, dynamic>> aiAnalyses,
  ) async {
    if (!_cloudSync.isFirebaseReady) return;
    final currentUid = _cloudSync.currentUserId;
    if (currentUid != null &&
        _verifiedCloudOwnerUid == currentUid &&
        _verifiedCloudOwnerCode == _ownerShareCode &&
        CloudSyncService.isValidInviteCode(_ownerShareCode)) {
      return;
    }

    final profile = await _cloudSync.ensureCloudOwnerInviteCode(
      preferredCode: _ownerShareCode,
      ownerName: _ownerDisplayName,
      localEvents: _events,
      aiAnalyses: aiAnalyses,
    );
    if (profile.inviteCode.isNotEmpty &&
        profile.inviteCode != _ownerShareCode) {
      _ownerShareCode = profile.inviteCode;
      await _db.setSetting('owner_share_code', _ownerShareCode);
    }
    _verifiedCloudOwnerCode = _ownerShareCode;
    _verifiedCloudOwnerUid = _cloudSync.currentUserId;
  }

  /// Uploads the crew member's cached monthly AI analyses to Firestore using
  /// `SetOptions(merge: true)` (never blocked by `_autoCloudSync` and never
  /// overwrites `events`). Records any error in [lastAiCloudSyncError].
  Future<bool> syncSelfAiAnalysesToCloud({bool throwOnError = false}) async {
    if (_appMode == AppUserMode.family || _disposed) return false;
    final aiAnalyses = _exportSelfAiAnalysesForCloud();
    if (aiAnalyses.isEmpty) return false;

    _isSyncingAiToCloud = true;
    _lastAiCloudSyncError = null;
    _safeNotify();

    try {
      await _ensureOwnerInviteCodeIfNeeded(aiAnalyses);

      final ok = await _cloudSync.publishAiAnalyses(
        inviteCode: _ownerShareCode,
        ownerName: _ownerDisplayName,
        aiAnalyses: aiAnalyses,
      );
      if (ok) {
        _lastAiCloudSyncedAt = DateTime.now().toUtc().toIso8601String();
        _lastAiCloudSyncError = null;
      }
      return ok;
    } catch (e) {
      _lastAiCloudSyncError =
          e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
      if (throwOnError) rethrow;
      return false;
    } finally {
      _isSyncingAiToCloud = false;
      _safeNotify();
    }
  }

  Future<AiAnalysisResult> analyzeMonth(int year, int month) async {
    if (isFamilyMode || isViewingSharedRoster) {
      throw Exception('親友模式僅供查看組員同步的 AI 分析報告，不支援手動呼叫 AI。');
    }
    final result = await AiAnalysisService.analyzeMonth(
      year: year,
      month: month,
      monthEvents: eventsForMonth(year, month),
      apiKey: _geminiApiKey,
    );
    if (result.usedGemini) {
      await saveCachedAiAnalysis(year, month, result);
      await syncSelfAiAnalysesToCloud();
    }
    return result;
  }

  // -------------------- Cloud Subscription Sync --------------------

  void selectCalendarOwner(String? subscriptionInviteCode) {
    _activeSubscriptionCode = subscriptionInviteCode;
    _rebuildEventIndex();
    _safeNotify();
  }

  Future<void> updateShareProfile({
    required String displayName,
    required bool autoSync,
  }) async {
    _ownerDisplayName =
        displayName.trim().isEmpty ? '我的飛行班表' : displayName.trim();
    _autoCloudSync = autoSync;
    await _db.setSetting('owner_display_name', _ownerDisplayName);
    await _db.setSetting('auto_cloud_sync', autoSync ? '1' : '0');
    _safeNotify();
  }

  Future<SharedSubscription> publishMyRoster() async {
    final aiAnalyses = _exportSelfAiAnalysesForCloud();
    await _ensureOwnerInviteCodeIfNeeded(aiAnalyses);

    final published = await _cloudSync.publishRoster(
      inviteCode: _ownerShareCode,
      ownerName: _ownerDisplayName,
      events: _events,
      aiAnalyses: aiAnalyses,
    );
    _lastPublishedAt = published.updatedAt;
    await _db.setSetting('last_published_at', _lastPublishedAt);
    _safeNotify();
    return published;
  }

  /// Publishes the current local roster to cloud and verifies it by reading
  /// back from the cloud backend.
  Future<CloudPublishResult> publishAndVerifyMyRoster() async {
    final aiAnalyses = _exportSelfAiAnalysesForCloud();
    if (_cloudSync.isFirebaseReady) {
      try {
        await _ensureOwnerInviteCodeIfNeeded(aiAnalyses);
      } catch (e) {
        return CloudPublishResult(
          success: false,
          verified: false,
          message: '無法註冊或確認雲端邀請碼（$e），本機資料已保留。請確認網路通暢後再到「設定 → 共享行事曆」手動補發佈。',
        );
      }
    }

    final result = await _cloudSync.publishAndVerifyRoster(
      inviteCode: _ownerShareCode,
      ownerName: _ownerDisplayName,
      events: _events,
      aiAnalyses: aiAnalyses,
    );

    if (result.success && result.subscription != null) {
      _lastPublishedAt = result.subscription!.updatedAt;
      await _db.setSetting('last_published_at', _lastPublishedAt);
      _safeNotify();
    }
    return result;
  }

  Future<SharedSubscription?> subscribeByInviteCode(String inviteCode) async {
    final normalized = inviteCode.trim().toUpperCase();
    if (normalized.isEmpty) return null;

    final fetched = await _cloudSync.fetchSubscribedRoster(
      normalized,
      preferServer: true,
    );
    if (fetched == null) return null;

    await _db.saveSubscription(fetched);
    await _importAiAnalysesFromCloud(
      ownerPrefix: fetched.inviteCode,
      aiAnalyses: fetched.aiAnalyses,
      replaceExistingForOwner: true,
    );
    _subscriptions = await _db.getAllSubscriptions();

    if (_appMode == AppUserMode.family && _activeSubscriptionCode == null) {
      _activeSubscriptionCode = fetched.inviteCode;
    }

    _rebuildEventIndex();
    _safeNotify();
    return fetched;
  }

  /// Pulls the latest cloud rosters for all subscriptions once in parallel
  /// (triggered automatically once per app launch and on manual refresh tap).
  Future<SubscriptionSyncSummary> refreshSubscriptions() async {
    if (_disposed || _subscriptions.isEmpty) {
      return const SubscriptionSyncSummary(
        totalCount: 0,
        syncedCount: 0,
        failedCount: 0,
      );
    }

    _isSyncingSubscriptions = true;
    _safeNotify();

    var synced = 0;
    var failed = 0;
    String? lastError;

    try {
      final snapshot = List<SharedSubscription>.from(_subscriptions);
      final results = await Future.wait<
          ({
            String inviteCode,
            SharedSubscription? latest,
            Object? error,
          })>(
        snapshot.map((sub) async {
          try {
            final latest = await _cloudSync.fetchSubscribedRoster(
              sub.inviteCode,
              preferServer: true,
            );
            return (
              inviteCode: sub.inviteCode,
              latest: latest,
              error: null,
            );
          } catch (e) {
            return (
              inviteCode: sub.inviteCode,
              latest: null,
              error: e,
            );
          }
        }),
      );

      for (final item in results) {
        if (_disposed) break;
        if (item.error != null) {
          failed++;
          lastError = item.error.toString();
        } else if (item.latest != null) {
          final latest = item.latest!;
          await _db.saveSubscription(latest);
          await _importAiAnalysesFromCloud(
            ownerPrefix: latest.inviteCode,
            aiAnalyses: latest.aiAnalyses,
            replaceExistingForOwner: true,
          );
          synced++;
        } else {
          failed++;
          lastError = '找不到邀請碼 ${item.inviteCode} 的雲端班表';
        }
      }
      if (!_disposed) {
        _subscriptions = await _db.getAllSubscriptions();
        _rebuildEventIndex();
      }
      return SubscriptionSyncSummary(
        totalCount: _subscriptions.length,
        syncedCount: synced,
        failedCount: failed,
        errorMessage: lastError,
      );
    } finally {
      _isSyncingSubscriptions = false;
      _safeNotify();
    }
  }

  Future<void> removeSubscription(String inviteCode) async {
    final normalized = inviteCode.trim().toUpperCase();
    await _cloudSync.unsubscribeRealtimeRoster(normalized);
    await _db.deleteSubscription(normalized);
    final staleAiKeys = _aiAnalysisCache.keys
        .where((k) => k.startsWith('${normalized}_'))
        .toList();
    if (staleAiKeys.isNotEmpty) {
      for (final k in staleAiKeys) {
        _aiAnalysisCache.remove(k);
      }
      await _persistAiAnalysisCache();
    }
    if (_activeSubscriptionCode == normalized) {
      _activeSubscriptionCode = null;
    }
    _subscriptions = await _db.getAllSubscriptions();
    if (_appMode == AppUserMode.family &&
        _activeSubscriptionCode == null &&
        _subscriptions.isNotEmpty) {
      _activeSubscriptionCode = _subscriptions.first.inviteCode;
    }
    _rebuildEventIndex();
    _safeNotify();
  }

  Future<void> _autoSyncIfEnabled() async {
    if (!_autoCloudSync || _appMode == AppUserMode.family) return;
    try {
      await publishMyRoster();
    } catch (_) {
      // Offline-safe: local DB remains authoritative if cloud sync fails.
    }
  }

  // -------------------- Flight Codes & Events CRUD --------------------

  Future<Set<String>> findConflictingDates(Iterable<DateTime> dates) async {
    final keys = dates.map(CalendarEvent.formatDateKey).toSet();
    return _db.findConflictingDateKeys(keys);
  }

  Future<int> importEvents(
    List<CalendarEvent> eventsToImport, {
    required ImportConflictMode conflictMode,
    bool autoSync = true,
  }) async {
    final count = await _db.importCalendarEvents(
      eventsToImport,
      conflictMode: conflictMode,
    );
    _events = await _db.getAllCalendarEvents();
    _rebuildEventIndex();
    _safeNotify();
    if (autoSync) {
      await _autoSyncIfEnabled();
    }
    return count;
  }

  static Set<String> _parseUserEditedFlightCodes(String? raw) {
    if (raw == null || raw.trim().isEmpty) return <String>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .map((e) => e.toString().trim().toUpperCase())
            .where((e) => e.isNotEmpty)
            .toSet();
      }
    } catch (_) {
      // Ignore corrupted settings JSON gracefully.
    }
    return <String>{};
  }

  /// Checks the remote static OTA JSON for a newer seasonal flight-code
  /// database and merges updates into the local database without overwriting
  /// codes manually edited by the user.
  ///
  Future<OtaFlightCodeSyncResult>? _inFlightOtaCheck;

  /// When [force] is false, automatically throttles checks to once every 24h.
  Future<OtaFlightCodeSyncResult> checkAndApplyFlightCodeOta({
    bool force = false,
  }) async {
    if (_disposed) {
      return const OtaFlightCodeSyncResult(
        status: OtaSyncStatus.skipped,
        message: '控制器已釋放，略過檢查',
      );
    }
    if (_inFlightOtaCheck != null) {
      return _inFlightOtaCheck!;
    }

    if (!force && _otaFlightCodesCheckedAt.isNotEmpty) {
      final lastChecked = DateTime.tryParse(_otaFlightCodesCheckedAt);
      if (lastChecked != null &&
          DateTime.now().toUtc().difference(lastChecked.toUtc()) <
              const Duration(hours: 24)) {
        return OtaFlightCodeSyncResult(
          status: OtaSyncStatus.skipped,
          version: _otaFlightCodesVersion,
          season: _otaFlightCodesSeason,
          message: '24 小時內已檢查過代碼庫更新',
        );
      }
    }

    final future = _runFlightCodeOtaCheck(force: force);
    _inFlightOtaCheck = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlightOtaCheck, future)) {
        _inFlightOtaCheck = null;
      }
    }
  }

  Future<OtaFlightCodeSyncResult> _runFlightCodeOtaCheck({
    required bool force,
  }) async {
    _isCheckingFlightCodeOta = true;
    _safeNotify();

    try {
      final payload = await _flightCodeOta.fetchRemotePayload(
        bypassCache: force,
      );
      if (_disposed) {
        return const OtaFlightCodeSyncResult(
          status: OtaSyncStatus.skipped,
          message: '控制器已釋放',
        );
      }

      final checkedIso = DateTime.now().toUtc().toIso8601String();
      _otaFlightCodesCheckedAt = checkedIso;
      await _db.setSetting('ota_flight_codes_checked_at', checkedIso);

      if (_otaFlightCodesVersion > 0 &&
          payload.version <= _otaFlightCodesVersion) {
        final seasonTag =
            payload.season.isNotEmpty ? '（${payload.season}）' : '';
        return OtaFlightCodeSyncResult(
          status: OtaSyncStatus.upToDate,
          version: _otaFlightCodesVersion,
          season: _otaFlightCodesSeason.isNotEmpty
              ? _otaFlightCodesSeason
              : payload.season,
          message: '已是最新代碼庫 v$_otaFlightCodesVersion$seasonTag',
        );
      }

      final merged = await _db.applyOtaFlightCodes(
        payload.codes,
        preserveUserCodes: _userEditedFlightCodes,
      );
      if (_disposed) {
        return const OtaFlightCodeSyncResult(
          status: OtaSyncStatus.skipped,
          message: '控制器已釋放',
        );
      }

      _otaFlightCodesVersion = payload.version;
      _otaFlightCodesSeason = payload.season;
      _otaFlightCodesUpdatedAt = payload.updatedAt;
      await _db.setSetting(
        'ota_flight_codes_version',
        payload.version.toString(),
      );
      await _db.setSetting('ota_flight_codes_season', payload.season);
      await _db.setSetting('ota_flight_codes_updated_at', payload.updatedAt);

      _flightCodes = await _db.getAllFlightCodes();

      final seasonTag = payload.season.isNotEmpty ? '（${payload.season}）' : '';
      final preservedNote = merged.preservedCount > 0
          ? '，保留 ${merged.preservedCount} 筆自訂代碼'
          : '';
      return OtaFlightCodeSyncResult(
        status: OtaSyncStatus.updated,
        version: payload.version,
        season: payload.season,
        updatedCount: merged.updatedCount,
        preservedCount: merged.preservedCount,
        message:
            '代碼庫已更新至 v${payload.version}$seasonTag（更新 ${merged.updatedCount} 筆$preservedNote）',
      );
    } catch (e) {
      final msg = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
      return OtaFlightCodeSyncResult(
        status: OtaSyncStatus.failed,
        version: _otaFlightCodesVersion,
        season: _otaFlightCodesSeason,
        message: '檢查雲端代碼庫失敗：$msg',
      );
    } finally {
      _isCheckingFlightCodeOta = false;
      _safeNotify();
    }
  }

  Future<void> saveFlightCode(FlightCode code) async {
    await _db.upsertFlightCode(code);
    final key = code.normalizedCode;
    if (key.isNotEmpty && _userEditedFlightCodes.add(key)) {
      await _db.setSetting(
        'user_edited_flight_codes',
        jsonEncode(_userEditedFlightCodes.toList()..sort()),
      );
    }
    _flightCodes = await _db.getAllFlightCodes();
    _safeNotify();
  }

  Future<void> deleteFlightCode(int id) async {
    await _db.deleteFlightCode(id);
    _flightCodes = await _db.getAllFlightCodes();
    _safeNotify();
  }

  Future<void> saveCalendarEvent(CalendarEvent event) async {
    await _db.saveCalendarEvent(event);
    _events = await _db.getAllCalendarEvents();
    _rebuildEventIndex();
    _safeNotify();
    await _autoSyncIfEnabled();
  }

  Future<void> deleteCalendarEvent(int id) async {
    await _db.deleteCalendarEvent(id);
    _events = await _db.getAllCalendarEvents();
    _rebuildEventIndex();
    _safeNotify();
    await _autoSyncIfEnabled();
  }

  /// Manually pulls the latest remote `flight_codes.json` (bypassing the 24h
  /// throttle) and the monthly `flight_status/YYYY-MM.json`, then refreshes ALL
  /// flight events in [monthDate]'s calendar month (times, terminals, duration,
  /// title, and actual assigned aircraft/notes).
  Future<({int updatedEvents, bool success, String message})>
      refreshMonthEventsFromRemote(
    DateTime monthDate, {
    http.Client? statusHttpClient,
    String statusBaseUrl = FlightStatusService.defaultBaseUrl,
  }) async {
    final otaResult = await checkAndApplyFlightCodeOta(force: true);
    if (_disposed) {
      return (updatedEvents: 0, success: false, message: '頁面已關閉');
    }

    final statusMap = await FlightStatusService.fetchMonthlyStatus(
      year: monthDate.year,
      month: monthDate.month,
      baseUrl: statusBaseUrl,
      httpClient: statusHttpClient,
      bypassCache: true,
    );
    if (_disposed) {
      return (updatedEvents: 0, success: false, message: '頁面已關閉');
    }

    final ymPrefix =
        '${monthDate.year.toString().padLeft(4, '0')}-${monthDate.month.toString().padLeft(2, '0')}-';
    final monthEvents =
        _events.where((ev) => ev.dateKey.startsWith(ymPrefix)).toList();
    final codeMap = flightCodeMap;
    final aliasCodeMap = <String, FlightCode>{
      for (final fc in _flightCodes)
        FlightStatusService.normalizeFlightAlias(fc.normalizedCode): fc,
    };

    var monthFlightCount = 0;
    var updatedCount = 0;

    for (final ev in monthEvents) {
      final codeUpper = ev.code.trim().toUpperCase();
      if (ev.id == null ||
          ev.isOffDay ||
          codeUpper.isEmpty ||
          codeUpper == 'LAYOVER') {
        continue;
      }

      final alias = FlightStatusService.normalizeFlightAlias(codeUpper);
      final fc = codeMap[codeUpper] ?? aliasCodeMap[alias];
      final statusRec = statusMap['${ev.dateKey}|$alias'];
      if (fc == null && statusRec == null) continue;

      monthFlightCount++;

      var nextNotes =
          (fc != null && fc.notes.trim().isNotEmpty) ? fc.notes : ev.notes;
      if (statusRec != null && statusRec.aircraft.isNotEmpty) {
        nextNotes = _mergeAircraftIntoNotes(nextNotes, statusRec.aircraft);
      }

      final updated = ev.copyWith(
        airline:
            (fc != null && fc.airline.isNotEmpty) ? fc.airline : ev.airline,
        title: (fc != null && fc.title.isNotEmpty) ? fc.title : ev.title,
        origin: (fc != null && fc.origin.isNotEmpty) ? fc.origin : ev.origin,
        originTerminal: (fc != null && fc.originTerminal.isNotEmpty)
            ? fc.originTerminal
            : ev.originTerminal,
        destination: (fc != null && fc.destination.isNotEmpty)
            ? fc.destination
            : ev.destination,
        destinationTerminal: (fc != null && fc.destinationTerminal.isNotEmpty)
            ? fc.destinationTerminal
            : ev.destinationTerminal,
        startTime: (fc != null && fc.startTime.isNotEmpty)
            ? fc.startTime
            : ev.startTime,
        endTime:
            (fc != null && fc.endTime.isNotEmpty) ? fc.endTime : ev.endTime,
        duration:
            (fc != null && fc.duration.isNotEmpty) ? fc.duration : ev.duration,
        notes: nextNotes,
      );

      final changed = updated.airline != ev.airline ||
          updated.title != ev.title ||
          updated.origin != ev.origin ||
          updated.originTerminal != ev.originTerminal ||
          updated.destination != ev.destination ||
          updated.destinationTerminal != ev.destinationTerminal ||
          updated.startTime != ev.startTime ||
          updated.endTime != ev.endTime ||
          updated.duration != ev.duration ||
          updated.notes != ev.notes;

      if (changed) {
        await _db.saveCalendarEvent(updated);
        updatedCount++;
      }
    }

    if (updatedCount > 0) {
      _events = await _db.getAllCalendarEvents();
      _rebuildEventIndex();
      _safeNotify();
      await _autoSyncIfEnabled();
    }

    final verTag = _otaFlightCodesVersion > 0
        ? '（代碼庫 v$_otaFlightCodesVersion）'
        : '';
    final monthLabel = '${monthDate.month} 月';

    if (otaResult.status == OtaSyncStatus.failed &&
        statusMap.isEmpty &&
        updatedCount == 0) {
      return (
        updatedEvents: 0,
        success: false,
        message: '無法連線至雲端資料庫，請檢查網路後重試',
      );
    }

    if (updatedCount > 0) {
      return (
        updatedEvents: updatedCount,
        success: true,
        message: '已更新 $monthLabel $updatedCount 筆行程資料$verTag',
      );
    }

    if (monthFlightCount == 0) {
      return (
        updatedEvents: 0,
        success: true,
        message: '已同步最新代碼庫$verTag，$monthLabel無航班行程可更新',
      );
    }

    return (
      updatedEvents: 0,
      success: true,
      message: '$monthLabel $monthFlightCount 筆行程已是最新資料$verTag',
    );
  }

  /// Convenience alias delegating to [refreshMonthEventsFromRemote].
  Future<({int updatedEvents, bool success, String message})>
      refreshDayEventsFromRemote(
    DateTime date, {
    http.Client? statusHttpClient,
    String statusBaseUrl = FlightStatusService.defaultBaseUrl,
  }) {
    return refreshMonthEventsFromRemote(
      date,
      statusHttpClient: statusHttpClient,
      statusBaseUrl: statusBaseUrl,
    );
  }

  static String _mergeAircraftIntoNotes(String existingNotes, String aircraft) {
    final trimmedAc = aircraft.trim();
    if (trimmedAc.isEmpty) return existingNotes;
    if (existingNotes.trim().isEmpty) return '機型：$trimmedAc';
    final pattern = RegExp(r'機型：[^｜|\n]+');
    if (pattern.hasMatch(existingNotes)) {
      return existingNotes.replaceFirst(pattern, '機型：$trimmedAc');
    }
    return '機型：$trimmedAc｜$existingNotes';
  }

  /// Persists that this browser has completed the one-time Web access passcode
  /// check (Option B: remains unlocked even after future passcode rotations).
  Future<void> markWebAccessUnlocked() async {
    if (_isWebAccessUnlocked) return;
    _isWebAccessUnlocked = true;
    await _db.setSetting('web_access_unlocked', '1');
    _safeNotify();
  }

  @override
  void dispose() {
    _disposed = true;
    _cloudSync.disposeRealtimeListeners();
    _db.close();
    super.dispose();
  }
}

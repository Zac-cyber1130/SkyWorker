import 'dart:math';

import 'package:flutter/foundation.dart';

import '../data/local_database.dart';
import '../models/calendar_event.dart';
import '../models/flight_code.dart';
import '../models/shared_subscription.dart';
import '../services/ai_analysis_service.dart';
import '../services/cloud_sync_service.dart';
import '../theme/app_theme.dart';

class RosterController extends ChangeNotifier {
  final LocalDatabase _db;
  final CloudSyncService _cloudSync;

  RosterController({
    LocalDatabase? database,
    CloudSyncService? cloudSync,
  })  : _db = database ?? LocalDatabase(),
        _cloudSync = cloudSync ?? CloudSyncService();

  bool _isLoading = true;
  bool get isLoading => _isLoading;

  AppThemeStyle _themeStyle = AppThemeStyle.starluxGold;
  AppThemeStyle get themeStyle => _themeStyle;

  String _geminiApiKey = '';
  String get geminiApiKey => _geminiApiKey;

  String _ownerShareCode = '';
  String get ownerShareCode => _ownerShareCode;

  String _ownerDisplayName = '我的飛行班表';
  String get ownerDisplayName => _ownerDisplayName;

  bool _autoCloudSync = true;
  bool get autoCloudSync => _autoCloudSync;

  String _lastPublishedAt = '';
  String get lastPublishedAt => _lastPublishedAt;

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

  Future<void> initialize() async {
    _isLoading = true;
    notifyListeners();
    try {
      await _reloadAll();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> _reloadAll() async {
    final settings = await _db.getAllSettings();
    _themeStyle = AppThemeStyleX.fromKey(settings['theme_style']);
    _geminiApiKey = settings['gemini_api_key'] ?? '';
    _ownerDisplayName = settings['owner_display_name'] ?? '我的飛行班表';
    _autoCloudSync = (settings['auto_cloud_sync'] ?? '1') == '1';
    _lastPublishedAt = settings['last_published_at'] ?? '';

    var code = settings['owner_share_code'] ?? '';
    if (code.isEmpty) {
      code = _generateFixedInviteCode();
      await _db.setSetting('owner_share_code', code);
    }
    _ownerShareCode = code;

    _flightCodes = await _db.getAllFlightCodes();
    _events = await _db.getAllCalendarEvents();
    _subscriptions = await _db.getAllSubscriptions();
    _rebuildEventIndex();
  }

  String _generateFixedInviteCode() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rand = Random();
    final part = List.generate(4, (_) => chars[rand.nextInt(chars.length)]).join();
    return 'SKY-$part';
  }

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
    await _db.setSetting('gemini_api_key', _geminiApiKey);
    notifyListeners();
  }

  Future<int> syncBundledDefaultCodes() async {
    final count = await _db.syncBundledDefaultCodes(overwriteExisting: true);
    _flightCodes = await _db.getAllFlightCodes();
    notifyListeners();
    return count;
  }

  // -------------------- AI Monthly Roster Analysis --------------------

  Future<AiAnalysisResult> analyzeMonth(int year, int month) {
    return AiAnalysisService.analyzeMonth(
      year: year,
      month: month,
      monthEvents: eventsForMonth(year, month),
      apiKey: _geminiApiKey,
    );
  }

  // -------------------- Cloud Subscription Sync --------------------

  void selectCalendarOwner(String? subscriptionInviteCode) {
    _activeSubscriptionCode = subscriptionInviteCode;
    _rebuildEventIndex();
    notifyListeners();
  }

  Future<void> updateShareProfile({
    required String displayName,
    required bool autoSync,
  }) async {
    _ownerDisplayName = displayName.trim().isEmpty ? '我的飛行班表' : displayName.trim();
    _autoCloudSync = autoSync;
    await _db.setSetting('owner_display_name', _ownerDisplayName);
    await _db.setSetting('auto_cloud_sync', autoSync ? '1' : '0');
    notifyListeners();
  }

  Future<SharedSubscription> publishMyRoster() async {
    final published = await _cloudSync.publishRoster(
      inviteCode: _ownerShareCode,
      ownerName: _ownerDisplayName,
      events: _events,
    );
    _lastPublishedAt = published.updatedAt;
    await _db.setSetting('last_published_at', _lastPublishedAt);
    notifyListeners();
    return published;
  }

  Future<SharedSubscription?> subscribeByInviteCode(String inviteCode) async {
    final normalized = inviteCode.trim().toUpperCase();
    if (normalized.isEmpty) return null;

    final fetched = await _cloudSync.fetchSubscribedRoster(normalized);
    if (fetched == null) return null;

    await _db.saveSubscription(fetched);
    _subscriptions = await _db.getAllSubscriptions();
    _rebuildEventIndex();
    notifyListeners();
    return fetched;
  }

  Future<void> refreshSubscriptions() async {
    for (final sub in List<SharedSubscription>.from(_subscriptions)) {
      final latest = await _cloudSync.fetchSubscribedRoster(sub.inviteCode);
      if (latest != null) {
        await _db.saveSubscription(latest);
      }
    }
    _subscriptions = await _db.getAllSubscriptions();
    _rebuildEventIndex();
    notifyListeners();
  }

  Future<void> removeSubscription(String inviteCode) async {
    await _db.deleteSubscription(inviteCode);
    if (_activeSubscriptionCode == inviteCode.trim().toUpperCase()) {
      _activeSubscriptionCode = null;
    }
    _subscriptions = await _db.getAllSubscriptions();
    _rebuildEventIndex();
    notifyListeners();
  }

  Future<void> _autoSyncIfEnabled() async {
    if (!_autoCloudSync) return;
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
  }) async {
    final count = await _db.importCalendarEvents(
      eventsToImport,
      conflictMode: conflictMode,
    );
    _events = await _db.getAllCalendarEvents();
    _rebuildEventIndex();
    notifyListeners();
    await _autoSyncIfEnabled();
    return count;
  }

  Future<void> saveFlightCode(FlightCode code) async {
    await _db.upsertFlightCode(code);
    _flightCodes = await _db.getAllFlightCodes();
    notifyListeners();
  }

  Future<void> deleteFlightCode(int id) async {
    await _db.deleteFlightCode(id);
    _flightCodes = await _db.getAllFlightCodes();
    notifyListeners();
  }

  Future<void> saveCalendarEvent(CalendarEvent event) async {
    await _db.saveCalendarEvent(event);
    _events = await _db.getAllCalendarEvents();
    _rebuildEventIndex();
    notifyListeners();
    await _autoSyncIfEnabled();
  }

  Future<void> deleteCalendarEvent(int id) async {
    await _db.deleteCalendarEvent(id);
    _events = await _db.getAllCalendarEvents();
    _rebuildEventIndex();
    notifyListeners();
    await _autoSyncIfEnabled();
  }

  @override
  void dispose() {
    _db.close();
    super.dispose();
  }
}

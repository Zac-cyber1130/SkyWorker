import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/services.dart';

import '../models/calendar_event.dart';
import '../models/flight_code.dart';
import '../models/shared_subscription.dart';
import 'import_conflict_mode.dart';

@JS('window.localStorage')
external _WebStorage? get _localStorage;

extension type _WebStorage(JSObject _) implements JSObject {
  external String? getItem(String key);
  external void setItem(String key, String value);
}

/// Web-compatible local database backed by browser localStorage + in-memory
/// state so SkyWorker can run in iPhone Safari / desktop browsers without
/// native sqflite.
class LocalDatabase {
  static const bundledCodesVersion = '2026.12.29';
  static const _storageKey = 'skyworker_web_db_v1';

  final String? customDbPath;

  bool _initialized = false;
  int _nextCodeId = 1;
  int _nextEventId = 1;

  final Map<String, String> _settings = {};
  final List<FlightCode> _flightCodes = [];
  final List<CalendarEvent> _events = [];
  final Map<String, SharedSubscription> _subscriptions = {};

  LocalDatabase({this.customDbPath});

  Future<void> _ensureInitialized() async {
    if (_initialized) return;
    _initialized = true;
    _loadFromStorage();

    final installedVersion = _settings['bundled_codes_version'];
    if (_flightCodes.isEmpty || installedVersion != bundledCodesVersion) {
      await _upsertBundledCodes(overwriteExisting: false);
      _settings['bundled_codes_version'] = bundledCodesVersion;
      _persistToStorage();
    }
  }

  void _loadFromStorage() {
    try {
      final raw = _localStorage?.getItem(_storageKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw) as Map<String, dynamic>;

      final rawSettings = decoded['settings'] as Map<String, dynamic>?;
      if (rawSettings != null) {
        for (final entry in rawSettings.entries) {
          _settings[entry.key] = entry.value.toString();
        }
      }

      final rawCodes = decoded['flight_codes'] as List<dynamic>?;
      if (rawCodes != null) {
        for (final item in rawCodes.whereType<Map<String, dynamic>>()) {
          final fc = FlightCode.fromMap(item);
          _flightCodes.add(fc);
          if ((fc.id ?? 0) >= _nextCodeId) _nextCodeId = (fc.id ?? 0) + 1;
        }
      }

      final rawEvents = decoded['calendar_events'] as List<dynamic>?;
      if (rawEvents != null) {
        for (final item in rawEvents.whereType<Map<String, dynamic>>()) {
          final ev = CalendarEvent.fromMap(item);
          _events.add(ev);
          if ((ev.id ?? 0) >= _nextEventId) _nextEventId = (ev.id ?? 0) + 1;
        }
      }

      final rawSubs = decoded['shared_subscriptions'] as List<dynamic>?;
      if (rawSubs != null) {
        for (final item in rawSubs.whereType<Map<String, dynamic>>()) {
          final sub = SharedSubscription.fromDbMap(item);
          _subscriptions[sub.inviteCode] = sub;
        }
      }
    } catch (_) {
      // Ignore corrupt browser storage and start fresh cleanly.
    }
  }

  void _persistToStorage() {
    try {
      final payload = jsonEncode({
        'settings': _settings,
        'flight_codes': _flightCodes.map((e) => e.toMap()).toList(),
        'calendar_events': _events.map((e) => e.toMap()).toList(),
        'shared_subscriptions':
            _subscriptions.values.map((e) => e.toDbMap()).toList(),
      });
      _localStorage?.setItem(_storageKey, payload);
    } catch (_) {
      // Safe fallback when private browsing restricts localStorage quota.
    }
  }

  Future<int> syncBundledDefaultCodes({bool overwriteExisting = true}) async {
    await _ensureInitialized();
    final count = await _upsertBundledCodes(
      overwriteExisting: overwriteExisting,
    );
    _settings['bundled_codes_version'] = bundledCodesVersion;
    _persistToStorage();
    return count;
  }

  /// Applies an OTA flight-code update while preserving any codes that the user
  /// manually edited or created (listed in [preserveUserCodes]).
  Future<({int updatedCount, int preservedCount})> applyOtaFlightCodes(
    List<FlightCode> remoteCodes, {
    Set<String> preserveUserCodes = const {},
  }) async {
    await _ensureInitialized();
    final normalizedPreserve =
        preserveUserCodes.map((c) => c.trim().toUpperCase()).toSet();
    var updatedCount = 0;
    var preservedCount = 0;

    for (final fc in remoteCodes) {
      final codeKey = fc.normalizedCode;
      if (codeKey.isEmpty) continue;
      if (normalizedPreserve.contains(codeKey)) {
        preservedCount++;
        continue;
      }
      final existingIdx = _flightCodes.indexWhere(
        (c) => c.normalizedCode == codeKey,
      );
      if (existingIdx >= 0) {
        _flightCodes[existingIdx] = fc.copyWith(
          id: _flightCodes[existingIdx].id,
        );
      } else {
        _flightCodes.add(fc.copyWith(id: _nextCodeId++));
      }
      updatedCount++;
    }

    _persistToStorage();
    return (updatedCount: updatedCount, preservedCount: preservedCount);
  }

  Future<int> _upsertBundledCodes({required bool overwriteExisting}) async {
    List<FlightCode> seedItems;
    try {
      final rawJson = await rootBundle.loadString(
        'assets/default_flight_codes.json',
      );
      final decoded = jsonDecode(rawJson) as List<dynamic>;
      seedItems = decoded
          .whereType<Map<String, dynamic>>()
          .map(FlightCode.fromMap)
          .toList();
    } catch (_) {
      seedItems = const [
        FlightCode(
          code: 'JX800',
          returnCode: 'JX801',
          airline: '星宇航空',
          title: '星宇航空 JX 800 (TPE → NRT)',
          origin: 'TPE',
          destination: 'NRT',
          startTime: '08:25',
          endTime: '12:35',
          duration: '3小時10分鐘',
        ),
        FlightCode(
          code: 'OFF',
          title: '休假 (OFF)',
          isAllDay: true,
        ),
      ];
    }

    for (final seed in seedItems) {
      final existingIdx = _flightCodes.indexWhere(
        (c) => c.normalizedCode == seed.normalizedCode,
      );
      if (existingIdx >= 0) {
        if (overwriteExisting) {
          _flightCodes[existingIdx] = seed.copyWith(
            id: _flightCodes[existingIdx].id,
          );
        }
      } else {
        _flightCodes.add(seed.copyWith(id: _nextCodeId++));
      }
    }
    return seedItems.length;
  }

  // -------------------- App Settings --------------------

  Future<Map<String, String>> getAllSettings() async {
    await _ensureInitialized();
    return Map<String, String>.from(_settings);
  }

  Future<void> setSetting(String key, String value) async {
    await _ensureInitialized();
    _settings[key] = value;
    _persistToStorage();
  }

  Future<void> deleteSetting(String key) async {
    await _ensureInitialized();
    if (_settings.remove(key) != null) {
      _persistToStorage();
    }
  }

  // -------------------- Shared Subscriptions --------------------

  Future<List<SharedSubscription>> getAllSubscriptions() async {
    await _ensureInitialized();
    final list = _subscriptions.values.toList()
      ..sort((a, b) => a.ownerName.compareTo(b.ownerName));
    return list;
  }

  Future<void> saveSubscription(SharedSubscription subscription) async {
    await _ensureInitialized();
    _subscriptions[subscription.inviteCode] = subscription;
    _persistToStorage();
  }

  Future<void> deleteSubscription(String inviteCode) async {
    await _ensureInitialized();
    _subscriptions.remove(inviteCode.trim().toUpperCase());
    _persistToStorage();
  }

  // -------------------- Flight Codes CRUD --------------------

  Future<List<FlightCode>> getAllFlightCodes() async {
    await _ensureInitialized();
    final list = List<FlightCode>.from(_flightCodes)
      ..sort((a, b) => a.normalizedCode.compareTo(b.normalizedCode));
    return list;
  }

  Future<int> upsertFlightCode(FlightCode code) async {
    await _ensureInitialized();
    if (code.id != null) {
      final idx = _flightCodes.indexWhere((c) => c.id == code.id);
      if (idx >= 0) {
        _flightCodes[idx] = code;
        _persistToStorage();
        return 1;
      }
    }
    final byCodeIdx = _flightCodes.indexWhere(
      (c) => c.normalizedCode == code.normalizedCode,
    );
    if (byCodeIdx >= 0) {
      final keepId = _flightCodes[byCodeIdx].id ?? _nextCodeId++;
      _flightCodes[byCodeIdx] = code.copyWith(id: keepId);
      _persistToStorage();
      return keepId;
    }
    final id = _nextCodeId++;
    _flightCodes.add(code.copyWith(id: id));
    _persistToStorage();
    return id;
  }

  Future<int> deleteFlightCode(int id) async {
    await _ensureInitialized();
    final before = _flightCodes.length;
    _flightCodes.removeWhere((c) => c.id == id);
    _persistToStorage();
    return before - _flightCodes.length;
  }

  // -------------------- Calendar Events CRUD --------------------

  Future<List<CalendarEvent>> getAllCalendarEvents() async {
    await _ensureInitialized();
    final list = List<CalendarEvent>.from(_events)
      ..sort((a, b) {
        final d = a.dateKey.compareTo(b.dateKey);
        if (d != 0) return d;
        final allDayCmp = (b.isAllDay ? 1 : 0).compareTo(a.isAllDay ? 1 : 0);
        if (allDayCmp != 0) return allDayCmp;
        final t = a.startTime.compareTo(b.startTime);
        if (t != 0) return t;
        return (a.id ?? 0).compareTo(b.id ?? 0);
      });
    return list;
  }

  Future<Set<String>> findConflictingDateKeys(Iterable<String> dateKeys) async {
    await _ensureInitialized();
    final target = dateKeys.toSet();
    if (target.isEmpty) return {};
    return _events
        .map((e) => e.dateKey)
        .where(target.contains)
        .toSet();
  }

  Future<int> saveCalendarEvent(CalendarEvent event) async {
    await _ensureInitialized();
    if (event.id != null) {
      final idx = _events.indexWhere((e) => e.id == event.id);
      if (idx >= 0) {
        _events[idx] = event;
        _persistToStorage();
        return 1;
      }
    }
    final id = _nextEventId++;
    _events.add(event.copyWith(id: id));
    _persistToStorage();
    return id;
  }

  Future<int> deleteCalendarEvent(int id) async {
    await _ensureInitialized();
    final before = _events.length;
    _events.removeWhere((e) => e.id == id);
    _persistToStorage();
    return before - _events.length;
  }

  Future<int> importCalendarEvents(
    List<CalendarEvent> events, {
    required ImportConflictMode conflictMode,
  }) async {
    await _ensureInitialized();
    if (events.isEmpty) return 0;

    if (conflictMode == ImportConflictMode.overwrite) {
      final dateKeys = events.map((e) => e.dateKey).toSet();
      _events.removeWhere((e) => dateKeys.contains(e.dateKey));
    }

    for (final event in events) {
      _events.add(event.copyWith(id: _nextEventId++));
    }
    _persistToStorage();
    return events.length;
  }

  Future<int> replaceAllCalendarEvents(List<CalendarEvent> events) async {
    await _ensureInitialized();
    _events.clear();
    for (final event in events) {
      _events.add(event.copyWith(id: _nextEventId++));
    }
    _persistToStorage();
    return events.length;
  }

  Future<void> close() async {}
}

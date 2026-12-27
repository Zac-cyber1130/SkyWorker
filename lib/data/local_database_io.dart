import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/calendar_event.dart';
import '../models/flight_code.dart';
import '../models/shared_subscription.dart';
import 'import_conflict_mode.dart';

class LocalDatabase {
  static const _dbName = 'flight_roster_sync.db';
  static const _dbVersion = 4;

  /// Increment this whenever bundled default_flight_codes.json is updated in an App release.
  static const bundledCodesVersion = '2026.12.29';

  static const tableFlightCodes = 'flight_codes';
  static const tableCalendarEvents = 'calendar_events';
  static const tableAppSettings = 'app_settings';
  static const tableSharedSubscriptions = 'shared_subscriptions';

  Database? _db;
  final String? customDbPath;

  LocalDatabase({this.customDbPath});

  Future<Database> get database async {
    if (_db != null && _db!.isOpen) {
      return _db!;
    }
    _db = await _initDatabase();
    return _db!;
  }

  Future<Database> _initDatabase() async {
    final String path;
    if (customDbPath != null) {
      path = customDbPath!;
    } else {
      final dbDir = await getDatabasesPath();
      path = p.join(dbDir, _dbName);
    }

    final db = await openDatabase(
      path,
      version: _dbVersion,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE $tableFlightCodes (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            code TEXT NOT NULL UNIQUE,
            return_code TEXT NOT NULL DEFAULT '',
            airline TEXT NOT NULL DEFAULT '',
            title TEXT NOT NULL,
            origin TEXT NOT NULL DEFAULT '',
            origin_terminal TEXT NOT NULL DEFAULT '',
            origin_gate TEXT NOT NULL DEFAULT '',
            destination TEXT NOT NULL DEFAULT '',
            destination_terminal TEXT NOT NULL DEFAULT '',
            destination_gate TEXT NOT NULL DEFAULT '',
            start_time TEXT NOT NULL DEFAULT '',
            end_time TEXT NOT NULL DEFAULT '',
            duration TEXT NOT NULL DEFAULT '',
            is_all_day INTEGER NOT NULL DEFAULT 0,
            notes TEXT NOT NULL DEFAULT ''
          )
        ''');

        await db.execute('''
          CREATE TABLE $tableCalendarEvents (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            date_key TEXT NOT NULL,
            code TEXT NOT NULL,
            pairing_id TEXT NOT NULL DEFAULT '',
            pairing_start_date TEXT NOT NULL DEFAULT '',
            pairing_end_date TEXT NOT NULL DEFAULT '',
            airline TEXT NOT NULL DEFAULT '',
            title TEXT NOT NULL,
            origin TEXT NOT NULL DEFAULT '',
            origin_terminal TEXT NOT NULL DEFAULT '',
            origin_gate TEXT NOT NULL DEFAULT '',
            destination TEXT NOT NULL DEFAULT '',
            destination_terminal TEXT NOT NULL DEFAULT '',
            destination_gate TEXT NOT NULL DEFAULT '',
            start_time TEXT NOT NULL DEFAULT '',
            end_time TEXT NOT NULL DEFAULT '',
            duration TEXT NOT NULL DEFAULT '',
            is_all_day INTEGER NOT NULL DEFAULT 0,
            notes TEXT NOT NULL DEFAULT ''
          )
        ''');

        await db.execute(
          'CREATE INDEX idx_calendar_events_date_key ON $tableCalendarEvents(date_key)',
        );

        await _createV2Tables(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await _createV2Tables(db);
        }
        if (oldVersion < 3) {
          await db.execute(
            "ALTER TABLE $tableFlightCodes ADD COLUMN return_code TEXT NOT NULL DEFAULT ''",
          );
        }
        if (oldVersion < 4) {
          await db.execute(
            "ALTER TABLE $tableCalendarEvents ADD COLUMN pairing_id TEXT NOT NULL DEFAULT ''",
          );
          await db.execute(
            "ALTER TABLE $tableCalendarEvents ADD COLUMN pairing_start_date TEXT NOT NULL DEFAULT ''",
          );
          await db.execute(
            "ALTER TABLE $tableCalendarEvents ADD COLUMN pairing_end_date TEXT NOT NULL DEFAULT ''",
          );
        }
      },
    );

    await _syncBundledCodesOnAppUpdate(db);
    return db;
  }

  Future<void> _createV2Tables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $tableAppSettings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS $tableSharedSubscriptions (
        invite_code TEXT PRIMARY KEY,
        owner_name TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        events_json TEXT NOT NULL
      )
    ''');
  }

  Future<void> _syncBundledCodesOnAppUpdate(Database db) async {
    final rows = await db.query(
      tableAppSettings,
      where: 'key = ?',
      whereArgs: ['bundled_codes_version'],
    );
    final installedVersion =
        rows.isNotEmpty ? rows.first['value'] as String? : null;

    final countResult = await db.rawQuery(
      'SELECT COUNT(*) as cnt FROM $tableFlightCodes',
    );
    final count = Sqflite.firstIntValue(countResult) ?? 0;

    if (count == 0 || installedVersion != bundledCodesVersion) {
      await _upsertBundledCodes(db, overwriteExisting: false);
      await db.insert(
        tableAppSettings,
        {'key': 'bundled_codes_version', 'value': bundledCodesVersion},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  /// Re-imports the latest bundled flight codes from assets/default_flight_codes.json
  /// (used on App update or manual refresh from Code Database screen).
  Future<int> syncBundledDefaultCodes({bool overwriteExisting = true}) async {
    final db = await database;
    final count = await _upsertBundledCodes(
      db,
      overwriteExisting: overwriteExisting,
    );
    await db.insert(
      tableAppSettings,
      {'key': 'bundled_codes_version', 'value': bundledCodesVersion},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return count;
  }

  /// Applies an OTA flight-code update while preserving any codes that the user
  /// manually edited or created (listed in [preserveUserCodes]).
  Future<({int updatedCount, int preservedCount})> applyOtaFlightCodes(
    List<FlightCode> remoteCodes, {
    Set<String> preserveUserCodes = const {},
  }) async {
    final db = await database;
    final normalizedPreserve =
        preserveUserCodes.map((c) => c.trim().toUpperCase()).toSet();
    final batch = db.batch();
    var updatedCount = 0;
    var preservedCount = 0;

    for (final fc in remoteCodes) {
      final codeKey = fc.normalizedCode;
      if (codeKey.isEmpty) continue;
      if (normalizedPreserve.contains(codeKey)) {
        preservedCount++;
        continue;
      }
      final map = fc.toMap()..remove('id');
      batch.insert(
        tableFlightCodes,
        map,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      updatedCount++;
    }

    await batch.commit(noResult: true);
    return (updatedCount: updatedCount, preservedCount: preservedCount);
  }

  Future<int> _upsertBundledCodes(
    Database db, {
    required bool overwriteExisting,
  }) async {
    List<Map<String, Object?>> seedItems;
    try {
      final rawJson = await rootBundle.loadString(
        'assets/default_flight_codes.json',
      );
      final decoded = jsonDecode(rawJson) as List<dynamic>;
      seedItems = decoded
          .whereType<Map<String, dynamic>>()
          .map((item) => FlightCode.fromMap(item).toMap())
          .toList();
    } catch (_) {
      seedItems = _fallbackSeedCodes().map((e) => e.toMap()).toList();
    }

    final batch = db.batch();
    for (final map in seedItems) {
      batch.insert(
        tableFlightCodes,
        map,
        conflictAlgorithm: overwriteExisting
            ? ConflictAlgorithm.replace
            : ConflictAlgorithm.ignore,
      );
    }
    await batch.commit(noResult: true);
    return seedItems.length;
  }

  List<FlightCode> _fallbackSeedCodes() {
    return const [
      FlightCode(
        code: 'JX800',
        airline: '星宇航空',
        title: '星宇航空 JX 800 (TPE → NRT)',
        origin: 'TPE',
        originTerminal: '1',
        originGate: 'A5',
        destination: 'NRT',
        destinationTerminal: '2',
        destinationGate: '75',
        startTime: '08:25',
        endTime: '12:35',
        duration: '3小時10分鐘',
        isAllDay: false,
        notes: '機型：A350-900｜臺北市飛往東京都',
      ),
      FlightCode(
        code: 'OFF',
        airline: '',
        title: '休假 (OFF)',
        isAllDay: true,
        notes: '例行休假',
      ),
    ];
  }

  // -------------------- App Settings --------------------

  Future<Map<String, String>> getAllSettings() async {
    final db = await database;
    final rows = await db.query(tableAppSettings);
    return {
      for (final row in rows)
        row['key'] as String: row['value'] as String,
    };
  }

  Future<void> setSetting(String key, String value) async {
    final db = await database;
    await db.insert(
      tableAppSettings,
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteSetting(String key) async {
    final db = await database;
    await db.delete(
      tableAppSettings,
      where: 'key = ?',
      whereArgs: [key],
    );
  }

  // -------------------- Shared Subscriptions --------------------

  Future<List<SharedSubscription>> getAllSubscriptions() async {
    final db = await database;
    final rows = await db.query(
      tableSharedSubscriptions,
      orderBy: 'owner_name ASC',
    );
    return rows.map(SharedSubscription.fromDbMap).toList();
  }

  Future<void> saveSubscription(SharedSubscription subscription) async {
    final db = await database;
    await db.insert(
      tableSharedSubscriptions,
      subscription.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteSubscription(String inviteCode) async {
    final db = await database;
    await db.delete(
      tableSharedSubscriptions,
      where: 'invite_code = ?',
      whereArgs: [inviteCode.trim().toUpperCase()],
    );
  }

  // -------------------- Flight Codes CRUD --------------------

  Future<List<FlightCode>> getAllFlightCodes() async {
    final db = await database;
    final rows = await db.query(
      tableFlightCodes,
      orderBy: 'code ASC',
    );
    return rows.map(FlightCode.fromMap).toList();
  }

  Future<int> upsertFlightCode(FlightCode code) async {
    final db = await database;
    if (code.id != null) {
      return db.update(
        tableFlightCodes,
        code.toMap(),
        where: 'id = ?',
        whereArgs: [code.id],
      );
    }
    return db.insert(
      tableFlightCodes,
      code.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<int> deleteFlightCode(int id) async {
    final db = await database;
    return db.delete(
      tableFlightCodes,
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // -------------------- Calendar Events CRUD --------------------

  Future<List<CalendarEvent>> getAllCalendarEvents() async {
    final db = await database;
    final rows = await db.query(
      tableCalendarEvents,
      orderBy: 'date_key ASC, is_all_day DESC, start_time ASC, id ASC',
    );
    return rows.map(CalendarEvent.fromMap).toList();
  }

  Future<Set<String>> findConflictingDateKeys(Iterable<String> dateKeys) async {
    final uniqueKeys = dateKeys.toSet().toList();
    if (uniqueKeys.isEmpty) return {};

    final db = await database;
    final placeholders = List.filled(uniqueKeys.length, '?').join(',');
    final rows = await db.rawQuery(
      'SELECT DISTINCT date_key FROM $tableCalendarEvents WHERE date_key IN ($placeholders)',
      uniqueKeys,
    );
    return rows
        .map((r) => r['date_key'] as String?)
        .whereType<String>()
        .toSet();
  }

  Future<int> saveCalendarEvent(CalendarEvent event) async {
    final db = await database;
    if (event.id != null) {
      return db.update(
        tableCalendarEvents,
        event.toMap(),
        where: 'id = ?',
        whereArgs: [event.id],
      );
    }
    return db.insert(tableCalendarEvents, event.toInsertMap());
  }

  Future<int> deleteCalendarEvent(int id) async {
    final db = await database;
    return db.delete(
      tableCalendarEvents,
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> importCalendarEvents(
    List<CalendarEvent> events, {
    required ImportConflictMode conflictMode,
  }) async {
    if (events.isEmpty) return 0;

    final db = await database;
    await db.transaction((txn) async {
      if (conflictMode == ImportConflictMode.overwrite) {
        final dateKeys = events.map((e) => e.dateKey).toSet();
        for (final dateKey in dateKeys) {
          await txn.delete(
            tableCalendarEvents,
            where: 'date_key = ?',
            whereArgs: [dateKey],
          );
        }
      }

      for (final event in events) {
        await txn.insert(tableCalendarEvents, event.toInsertMap());
      }
    });
    return events.length;
  }

  Future<int> replaceAllCalendarEvents(List<CalendarEvent> events) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete(tableCalendarEvents);
      for (final event in events) {
        await txn.insert(tableCalendarEvents, event.toInsertMap());
      }
    });
    return events.length;
  }

  Future<void> close() async {
    if (_db != null && _db!.isOpen) {
      await _db!.close();
      _db = null;
    }
  }
}

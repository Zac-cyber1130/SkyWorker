import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/calendar_event.dart';
import '../models/flight_code.dart';

enum ImportConflictMode {
  overwrite,
  append,
}

class LocalDatabase {
  static const _dbName = 'flight_roster_sync.db';
  static const _dbVersion = 1;

  static const tableFlightCodes = 'flight_codes';
  static const tableCalendarEvents = 'calendar_events';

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
      },
    );

    await _seedDefaultCodesIfEmpty(db);
    return db;
  }

  Future<void> _seedDefaultCodesIfEmpty(Database db) async {
    final countResult = await db.rawQuery(
      'SELECT COUNT(*) as cnt FROM $tableFlightCodes',
    );
    final count = Sqflite.firstIntValue(countResult) ?? 0;
    if (count > 0) return;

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
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
    await batch.commit(noResult: true);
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
        notes: '臺北市飛往東京都',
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
    return db.insert(tableCalendarEvents, event.toMap());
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
        await txn.insert(tableCalendarEvents, event.toMap());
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

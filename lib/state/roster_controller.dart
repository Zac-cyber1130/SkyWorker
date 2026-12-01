import 'package:flutter/foundation.dart';

import '../data/local_database.dart';
import '../models/calendar_event.dart';
import '../models/flight_code.dart';

class RosterController extends ChangeNotifier {
  final LocalDatabase _db;

  RosterController({LocalDatabase? database})
      : _db = database ?? LocalDatabase();

  bool _isLoading = true;
  bool get isLoading => _isLoading;

  List<FlightCode> _flightCodes = [];
  List<FlightCode> get flightCodes => List.unmodifiable(_flightCodes);

  Map<String, FlightCode> get flightCodeMap => {
        for (final item in _flightCodes) item.normalizedCode: item,
      };

  List<CalendarEvent> _events = [];
  List<CalendarEvent> get events => List.unmodifiable(_events);

  Map<String, List<CalendarEvent>> _eventsByDate = {};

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
    _flightCodes = await _db.getAllFlightCodes();
    _events = await _db.getAllCalendarEvents();
    _rebuildEventIndex();
  }

  void _rebuildEventIndex() {
    final map = <String, List<CalendarEvent>>{};
    for (final event in _events) {
      map.putIfAbsent(event.dateKey, () => []).add(event);
    }
    _eventsByDate = map;
  }

  List<CalendarEvent> eventsForDate(DateTime date) {
    final key = CalendarEvent.formatDateKey(date);
    return List.unmodifiable(_eventsByDate[key] ?? const []);
  }

  int countEventsInMonth(int year, int month) {
    final prefix =
        '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-';
    return _events.where((e) => e.dateKey.startsWith(prefix)).length;
  }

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
    await _reloadAll();
    notifyListeners();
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
  }

  Future<void> deleteCalendarEvent(int id) async {
    await _db.deleteCalendarEvent(id);
    _events = await _db.getAllCalendarEvents();
    _rebuildEventIndex();
    notifyListeners();
  }

  @override
  void dispose() {
    _db.close();
    super.dispose();
  }
}

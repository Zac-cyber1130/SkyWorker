import 'flight_code.dart';

class CalendarEvent {
  final int? id;

  /// Stored as 'YYYY-MM-DD' for unambiguous local date indexing.
  final String dateKey;
  final String code;
  final String pairingId;
  final String pairingStartDate;
  final String pairingEndDate;
  final String airline;
  final String title;
  final String origin;
  final String originTerminal;
  final String originGate;
  final String destination;
  final String destinationTerminal;
  final String destinationGate;
  final String startTime;
  final String endTime;
  final String duration;
  final bool isAllDay;
  final String notes;

  const CalendarEvent({
    this.id,
    required this.dateKey,
    required this.code,
    this.pairingId = '',
    this.pairingStartDate = '',
    this.pairingEndDate = '',
    this.airline = '',
    required this.title,
    this.origin = '',
    this.originTerminal = '',
    this.originGate = '',
    this.destination = '',
    this.destinationTerminal = '',
    this.destinationGate = '',
    this.startTime = '',
    this.endTime = '',
    this.duration = '',
    this.isAllDay = false,
    this.notes = '',
  });

  static String formatDateKey(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static DateTime parseDateKey(String dateKey) {
    final parts = dateKey.split('-');
    if (parts.length != 3) return DateTime.now();
    return DateTime(
      int.parse(parts[0]),
      int.parse(parts[1]),
      int.parse(parts[2]),
    );
  }

  DateTime get date => parseDateKey(dateKey);

  bool get isOffDay =>
      code.toUpperCase() == 'OFF' ||
      code.toUpperCase() == 'DO' ||
      code.toUpperCase() == 'HDO' ||
      code.toUpperCase() == 'REST' ||
      (isAllDay &&
          code.toUpperCase() != 'LAYOVER' &&
          origin.isEmpty &&
          destination.isEmpty);

  String get routeSummary {
    if (origin.isEmpty && destination.isEmpty) return '';
    if (destination.isEmpty) return origin;
    return '$origin ➔ $destination';
  }

  String get terminalGateSummary {
    final originParts = <String>[
      if (origin.isNotEmpty) origin,
      if (originTerminal.isNotEmpty) '航廈$originTerminal',
      if (originGate.isNotEmpty) originGate,
    ];
    final destParts = <String>[
      if (destination.isNotEmpty) destination,
      if (destinationTerminal.isNotEmpty) '航廈$destinationTerminal',
      if (destinationGate.isNotEmpty) destinationGate,
    ];
    if (originParts.isEmpty && destParts.isEmpty) return '';
    if (destParts.isEmpty) return originParts.join(' ');
    return '${originParts.join(' ')} ➔ ${destParts.join(' ')}';
  }

  String get timeRangeLabel {
    if (isAllDay) return '全天';
    if (startTime.isEmpty && endTime.isEmpty) return '未設定時間';
    if (endTime.isEmpty) return startTime;
    return '$startTime - $endTime';
  }

  factory CalendarEvent.fromFlightCode({
    required DateTime date,
    required FlightCode flightCode,
    String pairingId = '',
    String pairingStartDate = '',
    String pairingEndDate = '',
  }) {
    return CalendarEvent(
      dateKey: formatDateKey(date),
      code: flightCode.normalizedCode,
      pairingId: pairingId,
      pairingStartDate: pairingStartDate,
      pairingEndDate: pairingEndDate,
      airline: flightCode.airline,
      title: flightCode.title,
      origin: flightCode.origin,
      originTerminal: flightCode.originTerminal,
      originGate: flightCode.originGate,
      destination: flightCode.destination,
      destinationTerminal: flightCode.destinationTerminal,
      destinationGate: flightCode.destinationGate,
      startTime: flightCode.startTime,
      endTime: flightCode.endTime,
      duration: flightCode.duration,
      isAllDay: flightCode.isAllDay,
      notes: flightCode.notes,
    );
  }

  CalendarEvent copyWith({
    int? id,
    String? dateKey,
    String? code,
    String? pairingId,
    String? pairingStartDate,
    String? pairingEndDate,
    String? airline,
    String? title,
    String? origin,
    String? originTerminal,
    String? originGate,
    String? destination,
    String? destinationTerminal,
    String? destinationGate,
    String? startTime,
    String? endTime,
    String? duration,
    bool? isAllDay,
    String? notes,
  }) {
    return CalendarEvent(
      id: id ?? this.id,
      dateKey: dateKey ?? this.dateKey,
      code: code ?? this.code,
      pairingId: pairingId ?? this.pairingId,
      pairingStartDate: pairingStartDate ?? this.pairingStartDate,
      pairingEndDate: pairingEndDate ?? this.pairingEndDate,
      airline: airline ?? this.airline,
      title: title ?? this.title,
      origin: origin ?? this.origin,
      originTerminal: originTerminal ?? this.originTerminal,
      originGate: originGate ?? this.originGate,
      destination: destination ?? this.destination,
      destinationTerminal: destinationTerminal ?? this.destinationTerminal,
      destinationGate: destinationGate ?? this.destinationGate,
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
      duration: duration ?? this.duration,
      isAllDay: isAllDay ?? this.isAllDay,
      notes: notes ?? this.notes,
    );
  }

  Map<String, Object?> toMap() {
    return {
      if (id != null) 'id': id,
      'date_key': dateKey,
      'code': code.trim().toUpperCase(),
      'pairing_id': pairingId,
      'pairing_start_date': pairingStartDate,
      'pairing_end_date': pairingEndDate,
      'airline': airline,
      'title': title,
      'origin': origin,
      'origin_terminal': originTerminal,
      'origin_gate': originGate,
      'destination': destination,
      'destination_terminal': destinationTerminal,
      'destination_gate': destinationGate,
      'start_time': startTime,
      'end_time': endTime,
      'duration': duration,
      'is_all_day': isAllDay ? 1 : 0,
      'notes': notes,
    };
  }

  /// Serialization without local SQLite `id` to avoid primary-key collisions
  /// when importing or restoring events across devices / Web.
  Map<String, Object?> toInsertMap() {
    final map = toMap();
    map.remove('id');
    return map;
  }

  factory CalendarEvent.fromMap(Map<String, Object?> map) {
    final rawAllDay = map['is_all_day'];
    final isAllDay = rawAllDay == true || rawAllDay == 1 || rawAllDay == '1';
    final rawId = map['id'];
    final parsedId = rawId is num ? rawId.toInt() : int.tryParse('$rawId');
    return CalendarEvent(
      id: parsedId,
      dateKey: map['date_key']?.toString() ?? '',
      code: (map['code']?.toString() ?? '').trim().toUpperCase(),
      pairingId: map['pairing_id']?.toString() ?? '',
      pairingStartDate: map['pairing_start_date']?.toString() ?? '',
      pairingEndDate: map['pairing_end_date']?.toString() ?? '',
      airline: map['airline'] as String? ?? '',
      title: map['title'] as String? ?? '',
      origin: map['origin'] as String? ?? '',
      originTerminal: map['origin_terminal'] as String? ?? '',
      originGate: map['origin_gate'] as String? ?? '',
      destination: map['destination'] as String? ?? '',
      destinationTerminal: map['destination_terminal'] as String? ?? '',
      destinationGate: map['destination_gate'] as String? ?? '',
      startTime: map['start_time'] as String? ?? '',
      endTime: map['end_time'] as String? ?? '',
      duration: map['duration'] as String? ?? '',
      isAllDay: isAllDay,
      notes: map['notes'] as String? ?? '',
    );
  }
}

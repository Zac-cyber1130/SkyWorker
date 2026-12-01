class FlightCode {
  final int? id;
  final String code;
  final String returnCode;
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

  const FlightCode({
    this.id,
    required this.code,
    this.returnCode = '',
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

  String get normalizedCode => code.trim().toUpperCase();
  String get normalizedReturnCode => returnCode.trim().toUpperCase();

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

  FlightCode copyWith({
    int? id,
    String? code,
    String? returnCode,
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
    return FlightCode(
      id: id ?? this.id,
      code: code ?? this.code,
      returnCode: returnCode ?? this.returnCode,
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
      'code': normalizedCode,
      'return_code': normalizedReturnCode,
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

  factory FlightCode.fromMap(Map<String, Object?> map) {
    final rawAllDay = map['is_all_day'];
    final isAllDay = rawAllDay == true || rawAllDay == 1;
    return FlightCode(
      id: map['id'] as int?,
      code: (map['code'] as String? ?? '').trim().toUpperCase(),
      returnCode: (map['return_code'] as String? ?? '').trim().toUpperCase(),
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

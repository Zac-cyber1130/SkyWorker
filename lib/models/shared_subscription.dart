import 'dart:convert';

import 'calendar_event.dart';

class SharedSubscription {
  final String inviteCode;
  final String ownerName;
  final String updatedAt;
  final List<CalendarEvent> events;
  final Map<String, Map<String, dynamic>> aiAnalyses;

  const SharedSubscription({
    required this.inviteCode,
    required this.ownerName,
    required this.updatedAt,
    required this.events,
    this.aiAnalyses = const {},
  });

  SharedSubscription copyWith({
    String? inviteCode,
    String? ownerName,
    String? updatedAt,
    List<CalendarEvent>? events,
    Map<String, Map<String, dynamic>>? aiAnalyses,
  }) {
    return SharedSubscription(
      inviteCode: inviteCode ?? this.inviteCode,
      ownerName: ownerName ?? this.ownerName,
      updatedAt: updatedAt ?? this.updatedAt,
      events: events ?? this.events,
      aiAnalyses: aiAnalyses ?? this.aiAnalyses,
    );
  }

  Map<String, Object?> toDbMap() {
    return {
      'invite_code': inviteCode.trim().toUpperCase(),
      'owner_name': ownerName,
      'updated_at': updatedAt,
      'events_json': jsonEncode(events.map((e) => e.toMap()).toList()),
    };
  }

  factory SharedSubscription.fromDbMap(Map<String, Object?> map) {
    final rawJson = map['events_json'] as String? ?? '[]';
    final decoded = jsonDecode(rawJson) as List<dynamic>;
    final events = decoded
        .whereType<Map<String, dynamic>>()
        .map(CalendarEvent.fromMap)
        .toList();
    return SharedSubscription(
      inviteCode: (map['invite_code'] as String? ?? '').trim().toUpperCase(),
      ownerName: map['owner_name'] as String? ?? '親友班表',
      updatedAt: map['updated_at'] as String? ?? '',
      events: events,
    );
  }
}

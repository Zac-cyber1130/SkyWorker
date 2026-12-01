import 'dart:convert';
import 'package:http/http.dart' as http;

import '../models/calendar_event.dart';
import '../models/shared_subscription.dart';

/// Cloud real-time subscription sync service.
/// Supports plugging in a Firebase / Supabase / custom REST sync endpoint,
/// with a built-in local loopback fallback for offline MVP testing.
class CloudSyncService {
  final String? syncBaseUrl;

  /// Local loopback store when no remote Firebase/Supabase endpoint is configured.
  final Map<String, SharedSubscription> _loopbackStore = {};

  CloudSyncService({this.syncBaseUrl});

  Future<SharedSubscription> publishRoster({
    required String inviteCode,
    required String ownerName,
    required List<CalendarEvent> events,
  }) async {
    final normalizedCode = inviteCode.trim().toUpperCase();
    final nowIso = DateTime.now().toIso8601String();
    final snapshot = SharedSubscription(
      inviteCode: normalizedCode,
      ownerName: ownerName.trim().isEmpty ? '主要上傳者' : ownerName.trim(),
      updatedAt: nowIso,
      events: events,
    );

    if (syncBaseUrl != null && syncBaseUrl!.trim().isNotEmpty) {
      final uri = Uri.parse('${syncBaseUrl!.trim()}/api/share/publish');
      final resp = await http.post(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'inviteCode': snapshot.inviteCode,
          'ownerName': snapshot.ownerName,
          'events': events.map((e) => e.toMap()).toList(),
        }),
      );
      if (resp.statusCode != 200) {
        throw Exception('雲端同步發佈失敗 (HTTP ${resp.statusCode})');
      }
    }

    _loopbackStore[normalizedCode] = snapshot;
    return snapshot;
  }

  Future<SharedSubscription?> fetchSubscribedRoster(String inviteCode) async {
    final normalizedCode = inviteCode.trim().toUpperCase();
    if (syncBaseUrl != null && syncBaseUrl!.trim().isNotEmpty) {
      final uri = Uri.parse(
        '${syncBaseUrl!.trim()}/api/share/subscribe/${Uri.encodeComponent(normalizedCode)}',
      );
      final resp = await http.get(uri);
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final rawEvents = (data['events'] as List<dynamic>? ?? [])
            .whereType<Map<String, dynamic>>()
            .map(CalendarEvent.fromMap)
            .toList();
        return SharedSubscription(
          inviteCode: normalizedCode,
          ownerName: data['ownerName'] as String? ?? '親友班表',
          updatedAt: data['updatedAt'] as String? ?? DateTime.now().toIso8601String(),
          events: rawEvents,
        );
      }
      if (resp.statusCode == 404) return null;
      throw Exception('雲端訂閱拉取失敗 (HTTP ${resp.statusCode})');
    }

    return _loopbackStore[normalizedCode];
  }
}

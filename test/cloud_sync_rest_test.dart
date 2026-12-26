import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flight_roster_sync/services/cloud_sync_service.dart';

void main() {
  group('CloudSyncService Firestore REST fast-path', () {
    test('decodes Firestore REST document with events and nested aiAnalyses',
        () async {
      Uri? requestedUri;
      final mockClient = MockClient((request) async {
        requestedUri = request.url;
        return http.Response(
          jsonEncode({
            'name':
                'projects/skyworker-953f6/databases/(default)/documents/shared_rosters/SKY-AB12CD',
            'fields': {
              'inviteCode': {'stringValue': 'SKY-AB12CD'},
              'ownerName': {'stringValue': 'Zac 機長'},
              'updatedAt': {'timestampValue': '2026-12-26T08:00:00Z'},
              'events': {
                'arrayValue': {
                  'values': [
                    {
                      'mapValue': {
                        'fields': {
                          'date_key': {'stringValue': '2026-12-27'},
                          'code': {'stringValue': 'JX800'},
                          'title': {'stringValue': '台北 → 東京成田'},
                          'start_time': {'stringValue': '08:30'},
                          'end_time': {'stringValue': '12:30'},
                          'pairing_id': {'stringValue': 'P-001'},
                          'is_all_day': {'integerValue': '0'},
                        },
                      },
                    },
                  ],
                },
              },
              'aiAnalyses': {
                'mapValue': {
                  'fields': {
                    '2026-12': {
                      'mapValue': {
                        'fields': {
                          'summary': {'stringValue': '本月飛時正常，注意東京低溫。'},
                          'usedGemini': {'booleanValue': true},
                          'analyzedAtIso': {
                            'stringValue': '2026-12-26T07:55:00Z',
                          },
                          'highlights': {
                            'arrayValue': {
                              'values': [
                                {'stringValue': '成田氣溫 6°C'},
                              ],
                            },
                          },
                          'flightCount': {'integerValue': '12'},
                          'rating': {'doubleValue': 4.5},
                          'emptyList': {'arrayValue': <String, dynamic>{}},
                          'emptyMap': {'mapValue': <String, dynamic>{}},
                        },
                      },
                    },
                  },
                },
              },
            },
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final service = CloudSyncService(
        httpClient: mockClient,
        firestoreProjectId: 'skyworker-953f6',
      );

      final sub = await service.fetchSubscribedRoster('sky-ab12cd');
      expect(
        requestedUri.toString(),
        'https://firestore.googleapis.com/v1/projects/skyworker-953f6/databases/(default)/documents/shared_rosters/SKY-AB12CD',
      );
      expect(sub, isNotNull);
      expect(sub!.inviteCode, 'SKY-AB12CD');
      expect(sub.ownerName, 'Zac 機長');
      expect(sub.updatedAt, '2026-12-26T08:00:00Z');
      expect(sub.events, hasLength(1));
      expect(sub.events.first.code, 'JX800');
      expect(sub.events.first.pairingId, 'P-001');
      expect(sub.aiAnalyses.containsKey('2026-12'), isTrue);
      final decAi = sub.aiAnalyses['2026-12']!;
      expect(decAi['summary'], '本月飛時正常，注意東京低溫。');
      expect(decAi['usedGemini'], isTrue);
      expect(decAi['flightCount'], 12);
      expect(decAi['rating'], 4.5);
      expect(decAi['highlights'], ['成田氣溫 6°C']);
      expect(decAi['emptyList'], isEmpty);
      expect(decAi['emptyMap'], isEmpty);
    });

    test('returns null immediately on Firestore REST 404', () async {
      final mockClient = MockClient(
        (_) async => http.Response('{"error":{"code":404}}', 404),
      );
      final service = CloudSyncService(
        httpClient: mockClient,
        firestoreProjectId: 'skyworker-953f6',
      );

      final sub = await service.fetchSubscribedRoster('SKY-NOPE99');
      expect(sub, isNull);
    });

    test('falls back cleanly when REST endpoint fails', () async {
      final mockClient = MockClient(
        (_) async => http.Response('Internal Server Error', 500),
      );
      final service = CloudSyncService(
        httpClient: mockClient,
        firestoreProjectId: 'skyworker-953f6',
      );

      // Without Firestore SDK or loopback entry, returns null without throwing.
      final sub = await service.fetchSubscribedRoster('SKY-FAIL99');
      expect(sub, isNull);
    });
  });
}

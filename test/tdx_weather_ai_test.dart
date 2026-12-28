import 'dart:convert';

import 'package:flight_roster_sync/models/calendar_event.dart';
import 'package:flight_roster_sync/services/ai_analysis_service.dart';
import 'package:flight_roster_sync/services/flight_status_service.dart';
import 'package:flight_roster_sync/services/weather_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('TDX Central Cache + Open-Meteo 16-Day Weather + Plain-Text Gemini', () {
    test('WeatherService fetches deduplicated Open-Meteo 16-day forecasts',
        () async {
      var apiCalls = 0;
      final mockClient = MockClient((request) async {
        apiCalls++;
        expect(request.url.host, 'api.open-meteo.com');
        return http.Response(
          jsonEncode({
            'daily': {
              'time': ['2026-12-28', '2026-12-29'],
              'temperature_2m_max': [11.4, 9.8],
              'temperature_2m_min': [3.2, 2.1],
              'weather_code': [2, 61],
              'precipitation_probability_max': [15, 70],
            },
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final upcoming = [
        const CalendarEvent(
          dateKey: '2026-12-28',
          code: 'JX800',
          title: 'TPE -> NRT',
          origin: 'TPE',
          destination: 'NRT',
          startTime: '08:30',
          endTime: '12:30',
          duration: '3小時00分鐘',
        ),
        const CalendarEvent(
          dateKey: '2026-12-29',
          code: 'JX802',
          title: 'TPE -> NRT',
          origin: 'TPE',
          destination: 'NRT',
          startTime: '10:10',
          endTime: '14:20',
          duration: '3小時10分鐘',
        ),
      ];

      final map = await WeatherService.fetchForUpcomingFlights(
        upcoming,
        httpClient: mockClient,
      );

      // Two flights to NRT should only trigger 1 Open-Meteo call.
      expect(apiCalls, 1);
      expect(map['2026-12-28|JX800']?.cityZh, '東京');
      expect(map['2026-12-28|JX800']?.weatherSummary, '3°C–11°C · 晴時多雲');
      expect(
        map['2026-12-29|JX802']?.weatherSummary,
        '2°C–10°C · 有雨 · 降雨機率 70%',
      );
    });

    test('FlightStatusService parses TDX JSON and computes exact on-time rate',
        () async {
      final mockClient = MockClient((request) async {
        expect(request.url.path, endsWith('/2026-12.json'));
        return http.Response(
          jsonEncode({
            'month': '2026-12',
            'source': 'TDX (MOTC Taiwan)',
            'flights': {
              '2026-12-10|JX800': {
                'date': '2026-12-10',
                'code': 'JX800',
                'origin': 'TPE',
                'destination': 'NRT',
                'delayMin': 5,
                'status': 'departed',
              },
              '2026-12-12|JX001': {
                'date': '2026-12-12',
                'code': 'JX1',
                'origin': 'LAX',
                'destination': 'TPE',
                'delayMin': 32,
                'status': 'arrived',
              },
            },
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final tdxMap = await FlightStatusService.fetchMonthlyStatus(
        year: 2026,
        month: 12,
        httpClient: mockClient,
      );

      final perf = FlightStatusService.evaluateCompletedFlights(
        completedFlights: const [
          CalendarEvent(
            dateKey: '2026-12-10',
            code: 'JX800',
            origin: 'TPE',
            destination: 'NRT',
            title: 'JX800',
            startTime: '08:30',
            endTime: '12:30',
            duration: '3小時00分鐘',
          ),
          CalendarEvent(
            dateKey: '2026-12-12',
            code: 'JX001',
            origin: 'LAX',
            destination: 'TPE',
            title: 'JX001',
            startTime: '22:50',
            endTime: '05:30(+2)',
            duration: '14小時40分鐘',
          ),
        ],
        tdxMonthlyMap: tdxMap,
      );

      expect(perf.trackedLegs, 2);
      expect(perf.onTimeLegs, 1);
      expect(perf.delayedLegs, 1);
      expect(perf.onTimeRateLabel, '50%（1/2 班準點 · TDX 實測）');
      expect(perf.delaySummary, contains('JX001 +32分'));
    });

    test(
        'AiAnalysisService.analyzeMonth defaults to plain-text Gemini (no google_search) with TDX + Open-Meteo data',
        () async {
      String? capturedGeminiBody;
      final mockClient = MockClient((request) async {
        if (request.url.path.endsWith('/2026-12.json')) {
          return http.Response(
            jsonEncode({
              'month': '2026-12',
              'flights': {
                '2026-12-10|JX800': {
                  'date': '2026-12-10',
                  'code': 'JX800',
                  'origin': 'TPE',
                  'destination': 'NRT',
                  'delayMin': 4,
                  'status': 'departed',
                },
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (request.url.host == 'api.open-meteo.com') {
          return http.Response(
            jsonEncode({
              'daily': {
                'time': ['2026-12-28'],
                'temperature_2m_max': [8.0],
                'temperature_2m_min': [1.0],
                'weather_code': [71],
                'precipitation_probability_max': [60],
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (request.url.host == 'generativelanguage.googleapis.com') {
          capturedGeminiBody = request.body;
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {
                        'text': jsonEncode({
                          'delaySummary': 'TDX 實測 1 班全數準點。',
                          'upcomingFlights': [
                            {
                              'date': '12/28',
                              'flightCode': 'JX850',
                              'route': 'TPE → CTS',
                              'destinationCity': '札幌',
                              'weather': '1°C–8°C · 降雪 · 降雨機率 60%',
                              'clothingAdvice': '請穿防滑雪靴與羽絨外套。',
                            },
                          ],
                          'weatherClothingAdvice': '札幌有降雪，請注意保暖防滑。',
                          'summaryText': '本月已執飛準點良好，後續札幌行請防寒。',
                        }),
                      },
                    ],
                  },
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('Not Found', 404);
      });

      final result = await AiAnalysisService.analyzeMonth(
        year: 2026,
        month: 12,
        apiKey: 'test-key',
        httpClient: mockClient,
        referenceDate: DateTime(2026, 12, 27),
        monthEvents: const [
          CalendarEvent(
            dateKey: '2026-12-10',
            code: 'JX800',
            origin: 'TPE',
            destination: 'NRT',
            title: 'JX800',
            startTime: '08:30',
            endTime: '12:30',
            duration: '3小時00分鐘',
            notes: '機型：A350-900',
          ),
          CalendarEvent(
            dateKey: '2026-12-28',
            code: 'JX850',
            origin: 'TPE',
            destination: 'CTS',
            title: 'JX850',
            startTime: '09:20',
            endTime: '14:00',
            duration: '3小時40分鐘',
            notes: '機型：A330-900neo',
          ),
        ],
      );

      expect(capturedGeminiBody, isNotNull);
      // Plain-text JSON mode: MUST NOT send google_search tool!
      expect(capturedGeminiBody, isNot(contains('google_search')));
      expect(capturedGeminiBody, contains('1°C–8°C · 降雪 · 降雨機率 60%'));
      expect(capturedGeminiBody, contains('100%（1/1 班準點 · TDX 實測）'));

      expect(result.usedGemini, isTrue);
      expect(result.usedGoogleSearch, isFalse);
      expect(result.onTimeRateLabel, '100%（1/1 班準點 · TDX 實測）');
      expect(result.completedFlightMinutes, 180);
      expect(result.upcomingFlights, hasLength(1));
      expect(result.upcomingFlights.first.destinationCity, '札幌');
      expect(result.upcomingFlights.first.clothingAdvice, contains('羽絨外套'));
    });

    test(
        'Flights beyond Open-Meteo 16-day window return 尚無當天氣象預報 and override Gemini guesses',
        () async {
      final mockClient = MockClient((request) async {
        if (request.url.host == 'api.open-meteo.com') {
          return http.Response(
            jsonEncode({
              'daily': {
                'time': ['2026-12-28', '2027-01-12'],
                'temperature_2m_max': [20.0, 24.0],
                'temperature_2m_min': [14.0, 22.0],
                'weather_code': [51, 51],
                'precipitation_probability_max': [30, 40],
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (request.url.host == 'generativelanguage.googleapis.com') {
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {
                        'text': jsonEncode({
                          'delaySummary': '本月尚無已執飛航班。',
                          'upcomingFlights': [
                            {
                              'date': '01/27',
                              'flightCode': 'JX703',
                              'route': 'TPE → DAD',
                              'destinationCity': '峴港',
                              // Simulate Gemini hallucinating a temperature
                              'weather': '22°C–24°C · 毛毛雨',
                              'clothingAdvice': '峴港 1 月氣候溫和偏涼，建議薄長袖配輕便外套。',
                            },
                          ],
                          'weatherClothingAdvice': '遠期航班請接近出發再查詢預報。',
                          'summaryText': '1 月末航班尚無當日預報。',
                        }),
                      },
                    ],
                  },
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('Not Found', 404);
      });

      const farFlight = CalendarEvent(
        dateKey: '2027-01-27',
        code: 'JX703',
        origin: 'TPE',
        destination: 'DAD',
        title: 'JX703',
        startTime: '15:20',
        endTime: '17:20',
        duration: '3小時00分鐘',
      );

      final weatherMap = await WeatherService.fetchForUpcomingFlights(
        const [farFlight],
        httpClient: mockClient,
      );
      final dadWeather = weatherMap['2027-01-27|JX703'];
      expect(dadWeather, isNotNull);
      expect(dadWeather!.isExactDate, isFalse);
      expect(dadWeather.minTempC, isNull);
      expect(dadWeather.maxTempC, isNull);
      expect(dadWeather.weatherSummary, '尚無當天氣象預報');

      final result = await AiAnalysisService.analyzeMonth(
        year: 2027,
        month: 1,
        apiKey: 'test-key',
        httpClient: mockClient,
        referenceDate: DateTime(2026, 12, 28),
        monthEvents: const [farFlight],
      );

      expect(result.upcomingFlights, hasLength(1));
      expect(result.upcomingFlights.first.weather, '尚無當天氣象預報');
      expect(result.upcomingFlights.first.destinationCity, '峴港');
    });
  });
}

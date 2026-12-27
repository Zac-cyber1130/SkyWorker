import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/calendar_event.dart';

class AirportLocation {
  final String iata;
  final String cityZh;
  final double lat;
  final double lon;

  const AirportLocation({
    required this.iata,
    required this.cityZh,
    required this.lat,
    required this.lon,
  });
}

class DestinationWeather {
  final String iata;
  final String cityZh;
  final String dateKey;
  final double? minTempC;
  final double? maxTempC;
  final int? precipitationProbability;
  final String conditionZh;
  final bool isExactDate;

  const DestinationWeather({
    required this.iata,
    required this.cityZh,
    required this.dateKey,
    this.minTempC,
    this.maxTempC,
    this.precipitationProbability,
    required this.conditionZh,
    required this.isExactDate,
  });

  String get weatherSummary {
    final parts = <String>[];
    if (minTempC != null && maxTempC != null) {
      parts.add('${minTempC!.round()}°C–${maxTempC!.round()}°C');
    }
    if (conditionZh.isNotEmpty) {
      parts.add(conditionZh);
    }
    if (precipitationProbability != null && precipitationProbability! >= 20) {
      parts.add('降雨機率 $precipitationProbability%');
    }
    final base = parts.isEmpty ? '暫無預報資料' : parts.join(' · ');
    return isExactDate ? base : '$base（近期趨勢參考）';
  }
}

/// Fetches 16-day daily weather forecasts from Open-Meteo (100% free, no API
/// key required) for upcoming flight destinations, deduplicated by airport.
class WeatherService {
  static const Duration _timeout = Duration(seconds: 6);

  /// Built-in coordinates for Starlux & major Asian/North American hubs.
  static const Map<String, AirportLocation> airportLocations = {
    'TPE': AirportLocation(iata: 'TPE', cityZh: '台北', lat: 25.0777, lon: 121.2328),
    'TSA': AirportLocation(iata: 'TSA', cityZh: '台北', lat: 25.0694, lon: 121.5525),
    'RMQ': AirportLocation(iata: 'RMQ', cityZh: '台中', lat: 24.2647, lon: 120.6206),
    'KHH': AirportLocation(iata: 'KHH', cityZh: '高雄', lat: 22.5771, lon: 120.3500),
    // Japan
    'NRT': AirportLocation(iata: 'NRT', cityZh: '東京', lat: 35.7647, lon: 140.3864),
    'HND': AirportLocation(iata: 'HND', cityZh: '東京', lat: 35.5494, lon: 139.7798),
    'KIX': AirportLocation(iata: 'KIX', cityZh: '大阪', lat: 34.4347, lon: 135.2441),
    'FUK': AirportLocation(iata: 'FUK', cityZh: '福岡', lat: 33.5859, lon: 130.4511),
    'CTS': AirportLocation(iata: 'CTS', cityZh: '札幌', lat: 42.7752, lon: 141.6923),
    'OKA': AirportLocation(iata: 'OKA', cityZh: '沖繩', lat: 26.1958, lon: 127.6459),
    'SDJ': AirportLocation(iata: 'SDJ', cityZh: '仙台', lat: 38.1397, lon: 140.9170),
    'NGO': AirportLocation(iata: 'NGO', cityZh: '名古屋', lat: 34.8584, lon: 136.8054),
    'KMJ': AirportLocation(iata: 'KMJ', cityZh: '熊本', lat: 32.8373, lon: 130.8551),
    'HKD': AirportLocation(iata: 'HKD', cityZh: '函館', lat: 41.7700, lon: 140.8220),
    'TAK': AirportLocation(iata: 'TAK', cityZh: '高松', lat: 34.2142, lon: 134.0156),
    'UKB': AirportLocation(iata: 'UKB', cityZh: '神戶', lat: 34.6328, lon: 135.2239),
    'SHI': AirportLocation(iata: 'SHI', cityZh: '下地島', lat: 24.8267, lon: 125.1447),
    // Korea & HK/Macau
    'ICN': AirportLocation(iata: 'ICN', cityZh: '首爾', lat: 37.4602, lon: 126.4407),
    'PUS': AirportLocation(iata: 'PUS', cityZh: '釜山', lat: 35.1795, lon: 128.9382),
    'HKG': AirportLocation(iata: 'HKG', cityZh: '香港', lat: 22.3080, lon: 113.9185),
    'MFM': AirportLocation(iata: 'MFM', cityZh: '澳門', lat: 22.1496, lon: 113.5915),
    // Southeast Asia
    'BKK': AirportLocation(iata: 'BKK', cityZh: '曼谷', lat: 13.6900, lon: 100.7501),
    'CNX': AirportLocation(iata: 'CNX', cityZh: '清邁', lat: 18.7668, lon: 98.9626),
    'SGN': AirportLocation(iata: 'SGN', cityZh: '胡志明市', lat: 10.8188, lon: 106.6519),
    'HAN': AirportLocation(iata: 'HAN', cityZh: '河內', lat: 21.2212, lon: 105.8072),
    'DAD': AirportLocation(iata: 'DAD', cityZh: '峴港', lat: 16.0439, lon: 108.1994),
    'PQC': AirportLocation(iata: 'PQC', cityZh: '富國島', lat: 10.1698, lon: 103.9931),
    'SIN': AirportLocation(iata: 'SIN', cityZh: '新加坡', lat: 1.3644, lon: 103.9915),
    'KUL': AirportLocation(iata: 'KUL', cityZh: '吉隆坡', lat: 2.7456, lon: 101.7099),
    'PEN': AirportLocation(iata: 'PEN', cityZh: '檳城', lat: 5.2971, lon: 100.2769),
    'MNL': AirportLocation(iata: 'MNL', cityZh: '馬尼拉', lat: 14.5086, lon: 121.0194),
    'CEB': AirportLocation(iata: 'CEB', cityZh: '宿霧', lat: 10.3075, lon: 123.9794),
    'CRK': AirportLocation(iata: 'CRK', cityZh: '克拉克', lat: 15.1860, lon: 120.5603),
    'CGK': AirportLocation(iata: 'CGK', cityZh: '雅加達', lat: -6.1256, lon: 106.6559),
    'DPS': AirportLocation(iata: 'DPS', cityZh: '峇里島', lat: -8.7482, lon: 115.1672),
    // North America
    'LAX': AirportLocation(iata: 'LAX', cityZh: '洛杉磯', lat: 33.9416, lon: -118.4085),
    'ONT': AirportLocation(iata: 'ONT', cityZh: '安大略', lat: 34.0560, lon: -117.6012),
    'SFO': AirportLocation(iata: 'SFO', cityZh: '舊金山', lat: 37.6213, lon: -122.3790),
    'SEA': AirportLocation(iata: 'SEA', cityZh: '西雅圖', lat: 47.4502, lon: -122.3088),
    'PHX': AirportLocation(iata: 'PHX', cityZh: '鳳凰城', lat: 33.4342, lon: -112.0116),
    'YVR': AirportLocation(iata: 'YVR', cityZh: '溫哥華', lat: 49.1967, lon: -123.1815),
    'JFK': AirportLocation(iata: 'JFK', cityZh: '紐約', lat: 40.6413, lon: -73.7781),
  };

  /// Maps Open-Meteo WMO weather interpretation codes to concise Chinese labels.
  static String wmoCodeToZh(int? code) {
    if (code == null) return '天氣變化';
    if (code == 0) return '晴朗';
    if (code == 1 || code == 2) return '晴時多雲';
    if (code == 3) return '多雲陰天';
    if (code == 45 || code == 48) return '有霧';
    if (code >= 51 && code <= 57) return '毛毛雨';
    if (code >= 61 && code <= 65) return '有雨';
    if (code == 66 || code == 67) return '凍雨';
    if (code >= 71 && code <= 77) return '降雪';
    if (code >= 80 && code <= 82) return '短暫陣雨';
    if (code == 85 || code == 86) return '陣雪';
    if (code >= 95) return '雷陣雨';
    return '多雲';
  }

  /// Fetches 16-day forecasts for all unique destination airports in
  /// [upcomingFlights], returning a map keyed by `"${event.dateKey}|${event.code}"`.
  static Future<Map<String, DestinationWeather>> fetchForUpcomingFlights(
    List<CalendarEvent> upcomingFlights, {
    http.Client? httpClient,
  }) async {
    if (upcomingFlights.isEmpty) return const {};

    final uniqueIatas = <String>{};
    for (final ev in upcomingFlights) {
      final dest = ev.destination.trim().toUpperCase();
      if (dest.isNotEmpty && airportLocations.containsKey(dest)) {
        uniqueIatas.add(dest);
      }
    }
    if (uniqueIatas.isEmpty) return const {};

    final client = httpClient ?? http.Client();
    final ownsClient = httpClient == null;
    try {
      final perAirport = <String, Map<String, DestinationWeather>>{};
      await Future.wait(
        uniqueIatas.map((iata) async {
          final loc = airportLocations[iata]!;
          final daily = await _fetchAirportDailyForecast(client, loc);
          if (daily.isNotEmpty) {
            perAirport[iata] = daily;
          }
        }),
      );

      final result = <String, DestinationWeather>{};
      for (final ev in upcomingFlights) {
        final dest = ev.destination.trim().toUpperCase();
        final dailyMap = perAirport[dest];
        if (dailyMap == null || dailyMap.isEmpty) continue;

        final key = '${ev.dateKey}|${ev.code.trim().toUpperCase()}';
        final exact = dailyMap[ev.dateKey];
        if (exact != null) {
          result[key] = exact;
        } else {
          // Date is beyond the 16-day forecast horizon; use the latest forecast day as trend reference.
          final sortedKeys = dailyMap.keys.toList()..sort();
          final fallback = dailyMap[sortedKeys.last]!;
          result[key] = DestinationWeather(
            iata: fallback.iata,
            cityZh: fallback.cityZh,
            dateKey: ev.dateKey,
            minTempC: fallback.minTempC,
            maxTempC: fallback.maxTempC,
            precipitationProbability: fallback.precipitationProbability,
            conditionZh: fallback.conditionZh,
            isExactDate: false,
          );
        }
      }
      return result;
    } finally {
      if (ownsClient) {
        client.close();
      }
    }
  }

  static Future<Map<String, DestinationWeather>> _fetchAirportDailyForecast(
    http.Client client,
    AirportLocation loc,
  ) async {
    final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
      'latitude': loc.lat.toString(),
      'longitude': loc.lon.toString(),
      'daily':
          'weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max',
      'forecast_days': '16',
      'timezone': 'auto',
    });

    try {
      final resp = await client.get(uri).timeout(_timeout);
      if (resp.statusCode != 200) return const {};
      final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
      if (decoded is! Map<String, dynamic>) return const {};
      final daily = decoded['daily'];
      if (daily is! Map) return const {};

      final times = (daily['time'] as List<dynamic>? ?? const []);
      final maxTemps =
          (daily['temperature_2m_max'] as List<dynamic>? ?? const []);
      final minTemps =
          (daily['temperature_2m_min'] as List<dynamic>? ?? const []);
      final codes = (daily['weather_code'] as List<dynamic>? ?? const []);
      final precip =
          (daily['precipitation_probability_max'] as List<dynamic>? ?? const []);

      final out = <String, DestinationWeather>{};
      for (var i = 0; i < times.length; i++) {
        final dateKey = times[i]?.toString().trim() ?? '';
        if (dateKey.isEmpty) continue;
        final minT = i < minTemps.length && minTemps[i] is num
            ? (minTemps[i] as num).toDouble()
            : null;
        final maxT = i < maxTemps.length && maxTemps[i] is num
            ? (maxTemps[i] as num).toDouble()
            : null;
        final wmo = i < codes.length && codes[i] is num
            ? (codes[i] as num).toInt()
            : null;
        final pProb = i < precip.length && precip[i] is num
            ? (precip[i] as num).toInt()
            : null;

        out[dateKey] = DestinationWeather(
          iata: loc.iata,
          cityZh: loc.cityZh,
          dateKey: dateKey,
          minTempC: minT,
          maxTempC: maxT,
          precipitationProbability: pProb,
          conditionZh: wmoCodeToZh(wmo),
          isExactDate: true,
        );
      }
      return out;
    } catch (_) {
      return const {};
    }
  }
}

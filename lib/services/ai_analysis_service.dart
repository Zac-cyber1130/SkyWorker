import 'dart:convert';
import 'package:http/http.dart' as http;

import '../models/calendar_event.dart';

class MonthlyRosterStats {
  final int year;
  final int month;
  final int flightDays;
  final int flightLegs;
  final int offDays;
  final int dutyStandbyDays;
  final int layoverDays;
  final int totalFlightMinutes;
  final Map<String, int> aircraftMinutes;
  final List<String> destinations;

  const MonthlyRosterStats({
    required this.year,
    required this.month,
    required this.flightDays,
    required this.flightLegs,
    required this.offDays,
    required this.dutyStandbyDays,
    required this.layoverDays,
    required this.totalFlightMinutes,
    required this.aircraftMinutes,
    required this.destinations,
  });

  String get formattedFlightHours {
    final h = totalFlightMinutes ~/ 60;
    final m = totalFlightMinutes % 60;
    return '$h 小時 $m 分鐘';
  }

  int get layoverHours => layoverDays * 24;

  String get formattedLayoverHours => '$layoverHours小時';

  MonthlyRosterStats copyWith({
    int? totalFlightMinutes,
    Map<String, int>? aircraftMinutes,
  }) {
    return MonthlyRosterStats(
      year: year,
      month: month,
      flightDays: flightDays,
      flightLegs: flightLegs,
      offDays: offDays,
      dutyStandbyDays: dutyStandbyDays,
      layoverDays: layoverDays,
      totalFlightMinutes: totalFlightMinutes ?? this.totalFlightMinutes,
      aircraftMinutes: aircraftMinutes ?? this.aircraftMinutes,
      destinations: destinations,
    );
  }

  /// Formats aircraft flying time:
  /// - Under 24 hours: "X小時Y分" (or "X小時")
  /// - 24 hours or more: "X天Y小時Z分" (or "X天Y小時")
  static String formatAircraftDuration(int totalMinutes) {
    if (totalMinutes <= 0) return '0小時';
    final totalHours = totalMinutes ~/ 60;
    final mins = totalMinutes % 60;
    if (totalHours >= 24) {
      final days = totalHours ~/ 24;
      final remHours = totalHours % 24;
      if (mins > 0) return '$days天$remHours小時$mins分';
      return '$days天$remHours小時';
    }
    if (mins > 0) return '$totalHours小時$mins分';
    return '$totalHours小時';
  }

  Map<String, dynamic> toJson() => {
        'year': year,
        'month': month,
        'flightDays': flightDays,
        'flightLegs': flightLegs,
        'offDays': offDays,
        'dutyStandbyDays': dutyStandbyDays,
        'layoverDays': layoverDays,
        'totalFlightMinutes': totalFlightMinutes,
        'aircraftMinutes': aircraftMinutes,
        'destinations': destinations,
      };

  factory MonthlyRosterStats.fromJson(Map<String, dynamic> json) {
    final rawAc = json['aircraftMinutes'];
    final acMap = <String, int>{};
    if (rawAc is Map) {
      for (final e in rawAc.entries) {
        final v = (e.value as num?)?.toInt();
        if (v != null && v > 0) acMap[e.key.toString()] = v;
      }
    }
    return MonthlyRosterStats(
      year: (json['year'] as num?)?.toInt() ?? DateTime.now().year,
      month: (json['month'] as num?)?.toInt() ?? DateTime.now().month,
      flightDays: (json['flightDays'] as num?)?.toInt() ?? 0,
      flightLegs: (json['flightLegs'] as num?)?.toInt() ?? 0,
      offDays: (json['offDays'] as num?)?.toInt() ?? 0,
      dutyStandbyDays: (json['dutyStandbyDays'] as num?)?.toInt() ?? 0,
      layoverDays: (json['layoverDays'] as num?)?.toInt() ?? 0,
      totalFlightMinutes: (json['totalFlightMinutes'] as num?)?.toInt() ?? 0,
      aircraftMinutes: acMap,
      destinations: (json['destinations'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
    );
  }
}

class UpcomingFlightAdvice {
  final String date;
  final String flightCode;
  final String route;
  final String destinationCity;
  final String weather;
  final String clothingAdvice;

  const UpcomingFlightAdvice({
    required this.date,
    required this.flightCode,
    this.route = '',
    this.destinationCity = '',
    this.weather = '',
    this.clothingAdvice = '',
  });

  Map<String, dynamic> toJson() => {
        'date': date,
        'flightCode': flightCode,
        'route': route,
        'destinationCity': destinationCity,
        'weather': weather,
        'clothingAdvice': clothingAdvice,
      };

  factory UpcomingFlightAdvice.fromJson(Map<String, dynamic> json) {
    return UpcomingFlightAdvice(
      date: (json['date'] as String? ?? '').trim(),
      flightCode: (json['flightCode'] as String? ?? '').trim(),
      route: (json['route'] as String? ?? '').trim(),
      destinationCity: (json['destinationCity'] as String? ?? '').trim(),
      weather: (json['weather'] as String? ?? '').trim(),
      clothingAdvice: (json['clothingAdvice'] as String? ?? '').trim(),
    );
  }
}

class AiAnalysisResult {
  final MonthlyRosterStats stats;
  final String delaySummary;
  final String onTimeRateLabel;
  final Map<String, int> completedAircraftMinutes;
  final String weatherClothingAdvice;
  final List<UpcomingFlightAdvice> upcomingFlights;
  final int? completedFlightMinutes;
  final String summaryText;
  final bool usedGemini;
  final bool usedGoogleSearch;
  final String analyzedAtIso;

  const AiAnalysisResult({
    required this.stats,
    required this.delaySummary,
    this.onTimeRateLabel = '',
    this.completedAircraftMinutes = const {},
    this.weatherClothingAdvice = '',
    this.upcomingFlights = const [],
    this.completedFlightMinutes,
    required this.summaryText,
    required this.usedGemini,
    this.usedGoogleSearch = false,
    this.analyzedAtIso = '',
  });

  String get formattedCompletedFlightHours {
    final mins = completedFlightMinutes;
    if (mins == null || mins <= 0) return '0 小時 0 分鐘';
    final h = mins ~/ 60;
    final m = mins % 60;
    return '$h 小時 $m 分鐘';
  }

  String get formattedAnalyzedAt {
    final dt = DateTime.tryParse(analyzedAtIso)?.toLocal();
    if (dt == null) return '';
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$m/$d $hh:$mm';
  }

  Map<String, dynamic> toJson() => {
        'stats': stats.toJson(),
        'delaySummary': delaySummary,
        'onTimeRateLabel': onTimeRateLabel,
        'completedAircraftMinutes': completedAircraftMinutes,
        'weatherClothingAdvice': weatherClothingAdvice,
        'upcomingFlights': upcomingFlights.map((e) => e.toJson()).toList(),
        'completedFlightMinutes': completedFlightMinutes,
        'summaryText': summaryText,
        'usedGemini': usedGemini,
        'usedGoogleSearch': usedGoogleSearch,
        'analyzedAtIso': analyzedAtIso,
      };

  factory AiAnalysisResult.fromJson(Map<String, dynamic> json) {
    final rawCompletedAc = json['completedAircraftMinutes'];
    final completedAc = <String, int>{};
    if (rawCompletedAc is Map) {
      for (final e in rawCompletedAc.entries) {
        final v = (e.value as num?)?.toInt();
        if (v != null && v > 0) completedAc[e.key.toString()] = v;
      }
    }
    final rawStats = json['stats'];
    final statsMap = rawStats is Map
        ? Map<String, dynamic>.from(rawStats)
        : const <String, dynamic>{};
    final rawUpcoming = json['upcomingFlights'] as List<dynamic>? ?? const [];
    final rawUsedGemini = json['usedGemini'];
    final usedGemini = rawUsedGemini == true ||
        rawUsedGemini == 1 ||
        rawUsedGemini == 'true';
    final rawUsedSearch = json['usedGoogleSearch'];
    final usedGoogleSearch = rawUsedSearch == true ||
        rawUsedSearch == 1 ||
        rawUsedSearch == 'true';
    return AiAnalysisResult(
      stats: MonthlyRosterStats.fromJson(statsMap),
      delaySummary: (json['delaySummary'] as String? ?? '').trim(),
      onTimeRateLabel: (json['onTimeRateLabel'] as String? ?? '').trim(),
      completedAircraftMinutes: completedAc,
      weatherClothingAdvice:
          (json['weatherClothingAdvice'] as String? ?? '').trim(),
      upcomingFlights: rawUpcoming
          .whereType<Map>()
          .map((e) => UpcomingFlightAdvice.fromJson(
                Map<String, dynamic>.from(e),
              ))
          .where((u) => u.flightCode.isNotEmpty || u.destinationCity.isNotEmpty)
          .toList(),
      completedFlightMinutes:
          (json['completedFlightMinutes'] as num?)?.toInt(),
      summaryText: (json['summaryText'] as String? ?? '').trim(),
      usedGemini: usedGemini,
      usedGoogleSearch: usedGoogleSearch,
      analyzedAtIso: (json['analyzedAtIso'] as String? ?? '').trim(),
    );
  }
}

class AiAnalysisService {
  static const missingApiKeyMessage =
      '請至「設定 ➔ 連接 AI」填入 Gemini API Key 啟用 AI 深度分析歷史資訊。';

  static final RegExp _durationRegex = RegExp(r'(\d+)\s*小時\s*(\d+)?\s*分?');
  static final RegExp _aircraftRegex = RegExp(
    r'\b(A350-\d+|A330-\d+neo|A321neo|A320neo|B777-\d+[A-Z]*|B787-\d+|B737-\d+)\b',
    caseSensitive: false,
  );

  /// Computes deterministic offline statistics for a month's roster events.
  static MonthlyRosterStats computeStats({
    required int year,
    required int month,
    required List<CalendarEvent> monthEvents,
  }) {
    final flightDateKeys = <String>{};
    var flightLegs = 0;
    var offDays = 0;
    var dutyStandbyDays = 0;
    var layoverDays = 0;
    var totalMinutes = 0;
    final aircraftMinutes = <String, int>{};
    final destinations = <String>{};

    final byDate = <String, List<CalendarEvent>>{};
    for (final ev in monthEvents) {
      byDate.putIfAbsent(ev.dateKey, () => []).add(ev);
    }

    for (final entry in byDate.entries) {
      final dayEvents = entry.value;
      var hasOutboundAway = false;
      var hasReturnHome = false;

      for (final ev in dayEvents) {
        final code = ev.code.toUpperCase();
        if (code == 'LAYOVER') {
          layoverDays++;
          if (ev.destination.isNotEmpty) {
            destinations.add(ev.destination);
          }
          continue;
        }
        if (ev.isOffDay || code == 'DO' || code == 'HDO' || code == 'OFF') {
          offDays++;
          continue;
        }
        if (code == 'AIC' ||
            code == 'CCD' ||
            code == 'MTM' ||
            code.startsWith('PT') ||
            code.startsWith('SH') ||
            code == 'SBY') {
          dutyStandbyDays++;
          continue;
        }

        flightDateKeys.add(entry.key);
        flightLegs++;
        final mins = _parseDurationMinutes(ev.duration);
        totalMinutes += mins;

        if (ev.destination.isNotEmpty && ev.destination.toUpperCase() != 'TPE') {
          destinations.add(ev.destination.toUpperCase());
          hasOutboundAway = true;
        }
        if (ev.origin.isNotEmpty &&
            ev.origin.toUpperCase() != 'TPE' &&
            ev.destination.toUpperCase() == 'TPE') {
          destinations.add(ev.origin.toUpperCase());
          hasReturnHome = true;
        }

        final acMatch = _aircraftRegex.firstMatch('${ev.notes} ${ev.title}');
        if (acMatch != null) {
          final ac = acMatch.group(1)!;
          aircraftMinutes[ac] = (aircraftMinutes[ac] ?? 0) + mins;
        }
      }

      if (hasOutboundAway && !hasReturnHome) {
        layoverDays++;
      }
    }

    return MonthlyRosterStats(
      year: year,
      month: month,
      flightDays: flightDateKeys.length,
      flightLegs: flightLegs,
      offDays: offDays,
      dutyStandbyDays: dutyStandbyDays,
      layoverDays: layoverDays,
      totalFlightMinutes: totalMinutes,
      aircraftMinutes: aircraftMinutes,
      destinations: destinations.toList()..sort(),
    );
  }

  static int _parseDurationMinutes(String duration) {
    final m = _durationRegex.firstMatch(duration);
    if (m == null) return 0;
    final hours = int.tryParse(m.group(1) ?? '0') ?? 0;
    final mins = int.tryParse(m.group(2) ?? '0') ?? 0;
    return hours * 60 + mins;
  }

  /// Active Gemini models tried in order (most reliable free-tier models first).
  /// If static candidates return HTTP 404/429/503, [analyzeMonth] automatically
  /// queries `/v1beta/models` to discover additional active `generateContent`
  /// models for the user's API key, and falls back from Google Search grounding
  /// to standard analysis when Search grounding quota is exhausted.
  static const List<String> defaultCandidateModels = [
    'gemini-2.5-flash',
    'gemini-2.5-flash-lite',
    'gemini-2.0-flash-lite',
    'gemini-3.5-flash-lite',
  ];

  /// Analyzes the monthly roster using Google Gemini API with Google Search
  /// grounding (`tools: [{"google_search": {}}]`) to:
  /// 1. Check completed flights' actual on-time performance & flown hours.
  /// 2. Look up upcoming destinations' local weather & recommend clothing.
  static Future<AiAnalysisResult> analyzeMonth({
    required int year,
    required int month,
    required List<CalendarEvent> monthEvents,
    required String apiKey,
    http.Client? httpClient,
    DateTime? referenceDate,
  }) async {
    final offlineStats = computeStats(
      year: year,
      month: month,
      monthEvents: monthEvents,
    );

    final trimmedKey = apiKey.trim();
    if (trimmedKey.isEmpty) {
      return AiAnalysisResult(
        stats: offlineStats,
        delaySummary: '',
        usedGemini: false,
        summaryText: missingApiKeyMessage,
      );
    }

    final now = referenceDate ?? DateTime.now();
    final todayKey = CalendarEvent.formatDateKey(now);

    bool isFlightEvent(CalendarEvent e) {
      final code = e.code.toUpperCase();
      if (e.isOffDay ||
          code == 'DO' ||
          code == 'HDO' ||
          code == 'OFF' ||
          code == 'LAYOVER' ||
          code == 'AIC' ||
          code == 'CCD' ||
          code == 'MTM' ||
          code == 'SBY' ||
          code.startsWith('PT') ||
          code.startsWith('SH')) {
        return false;
      }
      return true;
    }

    final completedEvents = monthEvents
        .where((e) => e.dateKey.compareTo(todayKey) <= 0 && isFlightEvent(e))
        .toList();
    final upcomingEvents = monthEvents
        .where((e) => e.dateKey.compareTo(todayKey) > 0 && isFlightEvent(e))
        .toList();

    final completedOfflineStats = computeStats(
      year: year,
      month: month,
      monthEvents: completedEvents,
    );

    String formatEventLine(CalendarEvent e) =>
        '${e.dateKey}: ${e.code} | ${e.title} | 航線:${e.origin}->${e.destination} | ${e.timeRangeLabel} | 表定時長:${e.duration} | ${e.notes}';

    final completedLines = completedEvents.isEmpty
        ? '（本月截至今日尚無已執飛航班）'
        : completedEvents.map(formatEventLine).join('\n');
    final upcomingLines = upcomingEvents.isEmpty
        ? '（本月後續已無尚未執飛航班）'
        : upcomingEvents.map(formatEventLine).join('\n');

    final prompt = '''
你是 SkyWorker 航空組員班表分析助理，已開啟 Google Search 聯網功能。今天日期為 $todayKey。
請務必依據實際班表與 Google Search 查核 $year 年 $month 月班表，並將結果精簡分成「本月已執飛航班」與「本月未執飛航班」兩類結構化資料，切勿寫成冗長大段落。

【任務 1：本月已執飛航班（日期 <= $todayKey）】
- 透過 Google Search 查核已執飛航班的實際準點／延誤狀況與飛行時數。
- 精簡摘要整體準點率（例如「100%」或「83%」；無已執飛則填「尚無」）與 1–2 句延誤概況；若查無即時資料請簡短註明以表定推估。
- 回傳截至今日已實際執飛的各機型累計分鐘數。

【任務 2：本月未執飛航班（日期 > $todayKey）】
- 依實際未執飛明細，逐班（或同日去回程合併為一筆）列出尚未執飛的航班，透過 Google Search 查詢該日期（或最新氣象預報／當月氣候）目的地當地天氣狀況（氣溫與天氣現象），並提供精簡實用的穿著建議（每項 1 句即可）。

請只回傳一個合法 JSON 物件（不要多餘前言或說明）：
{
  "totalFlightMinutes": <本月累計總飛行分鐘數整數>,
  "completedFlightMinutes": <截至今日已執飛累計分鐘數整數>,
  "completedOnTimeRate": "<極短準點率標籤，如 95% 或 尚無>",
  "delaySummary": "<1–2 句精簡說明已執飛準點率與延誤概況；若無已執飛請用一句話說明>",
  "completedAircraftMinutes": { "<已執飛機型名稱>": <截至今日已飛行分鐘數整數> },
  "aircraftMinutes": { "<本月全機型名稱>": <本月總飛行分鐘數整數> },
  "upcomingFlights": [
    {
      "date": "<MM/DD>",
      "flightCode": "<航班編號，如 JX804>",
      "route": "<起降航線，如 TPE → NRT>",
      "destinationCity": "<目的地城市，如 東京>",
      "weather": "<精簡當日天氣與氣溫，如 3°C–10°C · 晴時多雲偏冷>",
      "clothingAdvice": "<精簡 1 句穿衣建議，如 洋蔥式穿搭，內搭發熱衣外配防風大衣>"
    }
  ],
  "weatherClothingAdvice": "<簡要彙整未執飛目的地天氣與穿著建議>",
  "summaryText": "<極簡 1–2 句本月總結>"
}

離線資料庫表定基準：
- 本月總飛行分鐘數：${offlineStats.totalFlightMinutes}
- 本月機型分鐘數：${jsonEncode(offlineStats.aircraftMinutes)}
- 截至今日已執飛表定分鐘數：${completedOfflineStats.totalFlightMinutes}
- 截至今日已執飛機型分鐘數：${jsonEncode(completedOfflineStats.aircraftMinutes)}

【已執飛航班明細（日期 <= $todayKey）】
$completedLines

【尚未執飛航班明細（日期 > $todayKey）】
$upcomingLines
''';

    final client = httpClient ?? http.Client();
    final ownsClient = httpClient == null;
    try {
      final result = await _generateWithFallback(
        client: client,
        apiKey: trimmedKey,
        prompt: prompt,
      );

      final analyzedAtIso = DateTime.now().toUtc().toIso8601String();
      final decoded = jsonDecode(result.response.body) as Map<String, dynamic>;
      final candidates = decoded['candidates'] as List<dynamic>?;
      final parts = candidates?.isNotEmpty == true
          ? (candidates!.first['content']?['parts'] as List<dynamic>?)
          : null;
      final rawText = parts == null
          ? ''
          : parts
              .whereType<Map<String, dynamic>>()
              .map((p) => (p['text'] as String?) ?? '')
              .where((t) => t.isNotEmpty)
              .join('\n')
              .trim();

      final parsed = _extractJsonObject(rawText);
      if (parsed != null) {
        final aiTotalMins = (parsed['totalFlightMinutes'] as num?)?.toInt();
        final aiCompletedMins =
            (parsed['completedFlightMinutes'] as num?)?.toInt();
        final aiOnTimeRate =
            (parsed['completedOnTimeRate'] as String?)?.trim() ?? '';
        final aiDelay = (parsed['delaySummary'] as String?)?.trim() ?? '';
        final aiWeather =
            (parsed['weatherClothingAdvice'] as String?)?.trim() ?? '';
        final aiSummary = (parsed['summaryText'] as String?)?.trim() ?? rawText;

        final rawAcMap = parsed['aircraftMinutes'] as Map<String, dynamic>?;
        final aiAcMinutes = <String, int>{};
        if (rawAcMap != null) {
          for (final entry in rawAcMap.entries) {
            final v = (entry.value as num?)?.toInt();
            if (v != null && v > 0) aiAcMinutes[entry.key] = v;
          }
        }

        final rawCompletedAcMap =
            parsed['completedAircraftMinutes'] as Map<String, dynamic>?;
        final aiCompletedAcMinutes = <String, int>{};
        if (rawCompletedAcMap != null) {
          for (final entry in rawCompletedAcMap.entries) {
            final v = (entry.value as num?)?.toInt();
            if (v != null && v > 0) aiCompletedAcMinutes[entry.key] = v;
          }
        }
        final effectiveCompletedAc = aiCompletedAcMinutes.isNotEmpty
            ? aiCompletedAcMinutes
            : completedOfflineStats.aircraftMinutes;

        final rawUpcoming = parsed['upcomingFlights'] as List<dynamic>? ?? const [];
        final upcomingFlights = rawUpcoming
            .whereType<Map<String, dynamic>>()
            .map(UpcomingFlightAdvice.fromJson)
            .where(
              (u) =>
                  u.flightCode.isNotEmpty ||
                  u.destinationCity.isNotEmpty ||
                  u.weather.isNotEmpty,
            )
            .toList();

        final updatedStats = offlineStats.copyWith(
          totalFlightMinutes:
              (aiTotalMins != null && aiTotalMins >= 0) ? aiTotalMins : null,
          aircraftMinutes: aiAcMinutes.isNotEmpty ? aiAcMinutes : null,
        );

        return AiAnalysisResult(
          stats: updatedStats,
          delaySummary: aiDelay,
          onTimeRateLabel: aiOnTimeRate,
          completedAircraftMinutes: effectiveCompletedAc,
          weatherClothingAdvice: aiWeather,
          upcomingFlights: upcomingFlights,
          completedFlightMinutes:
              (aiCompletedMins != null && aiCompletedMins >= 0)
                  ? aiCompletedMins
                  : completedOfflineStats.totalFlightMinutes,
          summaryText: aiSummary,
          usedGemini: true,
          usedGoogleSearch: result.usedGoogleSearch,
          analyzedAtIso: analyzedAtIso,
        );
      }

      return AiAnalysisResult(
        stats: offlineStats,
        delaySummary: rawText,
        completedAircraftMinutes: completedOfflineStats.aircraftMinutes,
        completedFlightMinutes: completedOfflineStats.totalFlightMinutes,
        summaryText: rawText,
        usedGemini: true,
        usedGoogleSearch: result.usedGoogleSearch,
        analyzedAtIso: analyzedAtIso,
      );
    } finally {
      if (ownsClient) {
        client.close();
      }
    }
  }

  /// Extracts a JSON object from Gemini output even when Google Search
  /// grounding wraps it in markdown fences or surrounding prose.
  static Map<String, dynamic>? _extractJsonObject(String rawText) {
    final cleaned = rawText
        .replaceAll(RegExp(r'^```json\s*', multiLine: true), '')
        .replaceAll(RegExp(r'^```\s*', multiLine: true), '')
        .trim();
    if (cleaned.isEmpty) return null;

    try {
      final direct = jsonDecode(cleaned);
      if (direct is Map<String, dynamic>) return direct;
    } catch (_) {}

    final start = cleaned.indexOf('{');
    final end = cleaned.lastIndexOf('}');
    if (start != -1 && end > start) {
      try {
        final slice = jsonDecode(cleaned.substring(start, end + 1));
        if (slice is Map<String, dynamic>) return slice;
      } catch (_) {}
    }
    return null;
  }

  static Future<({http.Response response, bool usedGoogleSearch})>
      _generateWithFallback({
    required http.Client client,
    required String apiKey,
    required String prompt,
  }) async {
    // Enable Google Search grounding tool without forcing responseMimeType so
    // it works cleanly across Gemini 2.5, 3.x, Helium, and 4.x models.
    final groundedPayload = jsonEncode({
      'contents': [
        {
          'parts': [
            {'text': prompt}
          ]
        }
      ],
      'tools': [
        {'google_search': <String, dynamic>{}}
      ],
    });

    final fallbackJsonPayload = jsonEncode({
      'contents': [
        {
          'parts': [
            {'text': prompt}
          ]
        }
      ],
      'generationConfig': {
        'responseMimeType': 'application/json',
      },
    });

    final triedGrounded = <String>{};
    final grounded404 = <String>{};
    final retryableModels = <String>[];
    http.Response? lastResponse;

    bool isAuthFailure(http.Response resp) {
      if (resp.statusCode == 401 || resp.statusCode == 403) return true;
      if (resp.statusCode == 400 &&
          resp.body.toLowerCase().contains('api key')) {
        return true;
      }
      return false;
    }

    bool isSearchToolRejection(http.Response resp) {
      if (resp.statusCode != 400) return false;
      final lower = resp.body.toLowerCase();
      return lower.contains('google_search') ||
          lower.contains('search') ||
          lower.contains('tool');
    }

    Future<({http.Response response, bool usedGoogleSearch})?> tryGroundedModel(
      String model,
    ) async {
      final resp = await _postGenerateContent(
        client: client,
        apiKey: apiKey,
        model: model,
        payload: groundedPayload,
      );
      if (resp.statusCode == 200) {
        return (response: resp, usedGoogleSearch: true);
      }
      lastResponse = resp;
      if (isAuthFailure(resp)) {
        throw Exception(formatApiError(resp.statusCode, resp.body));
      }
      if (resp.statusCode == 404) {
        grounded404.add(model);
        return null;
      }

      // If a model/plan rejects google_search tool with HTTP 400, gracefully
      // retry the same model without tools so analysis still succeeds.
      if (isSearchToolRejection(resp)) {
        final plainResp = await _postGenerateContent(
          client: client,
          apiKey: apiKey,
          model: model,
          payload: fallbackJsonPayload,
        );
        if (plainResp.statusCode == 200) {
          return (response: plainResp, usedGoogleSearch: false);
        }
        lastResponse = plainResp;
        if (isAuthFailure(plainResp)) {
          throw Exception(formatApiError(plainResp.statusCode, plainResp.body));
        }
        if (plainResp.statusCode == 404) {
          grounded404.add(model);
          return null;
        }
        if (plainResp.statusCode == 429 ||
            plainResp.statusCode == 500 ||
            plainResp.statusCode == 503) {
          return null;
        }
        throw Exception(formatApiError(plainResp.statusCode, plainResp.body));
      }

      // On HTTP 429 (quota/rate limit) or 500/503 (transient overload), rotate
      // to the next candidate model and remember this model for non-search fallback.
      if (resp.statusCode == 429 ||
          resp.statusCode == 500 ||
          resp.statusCode == 503) {
        if (!retryableModels.contains(model)) {
          retryableModels.add(model);
        }
        return null;
      }

      throw Exception(formatApiError(resp.statusCode, resp.body));
    }

    // Pass 1A: Try static candidate models with Google Search grounding.
    for (final model in defaultCandidateModels) {
      triedGrounded.add(model);
      final hit = await tryGroundedModel(model);
      if (hit != null) return hit;
    }

    // Pass 1B: Query /v1beta/models to discover additional active models for
    // this API key (handles both retired 404 models and free-tier 429 models).
    final discovered = await _discoverAvailableModels(
      client: client,
      apiKey: apiKey,
    );
    var discoveredTried = 0;
    for (final model in discovered) {
      if (triedGrounded.contains(model)) continue;
      if (discoveredTried >= 4) break;
      triedGrounded.add(model);
      discoveredTried++;
      final hit = await tryGroundedModel(model);
      if (hit != null) return hit;
    }

    // Pass 2: If Search Grounding hit 429/503 quota limits across models,
    // gracefully degrade to standard JSON Gemini analysis (without google_search
    // tool, which has a much higher free-tier allowance).
    if (retryableModels.isNotEmpty) {
      final plainCandidates = <String>[
        ...retryableModels,
        ...discovered.where(
          (m) => !grounded404.contains(m) && !retryableModels.contains(m),
        ),
      ];
      var plainTried = 0;
      for (final model in plainCandidates) {
        if (plainTried >= 4) break;
        plainTried++;
        final plainResp = await _postGenerateContent(
          client: client,
          apiKey: apiKey,
          model: model,
          payload: fallbackJsonPayload,
        );
        if (plainResp.statusCode == 200) {
          return (response: plainResp, usedGoogleSearch: false);
        }
        lastResponse = plainResp;
        if (isAuthFailure(plainResp)) {
          throw Exception(formatApiError(plainResp.statusCode, plainResp.body));
        }
      }
    }

    final status = lastResponse?.statusCode ?? 404;
    final body = lastResponse?.body ?? '';
    throw Exception(formatApiError(status, body));
  }

  static Future<http.Response> _postGenerateContent({
    required http.Client client,
    required String apiKey,
    required String model,
    required String payload,
  }) {
    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent',
    );
    return client
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'x-goog-api-key': apiKey,
          },
          body: payload,
        )
        .timeout(const Duration(seconds: 45));
  }

  static Future<List<String>> _discoverAvailableModels({
    required http.Client client,
    required String apiKey,
  }) async {
    try {
      final uri = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models',
      );
      final resp = await client.get(
        uri,
        headers: {'x-goog-api-key': apiKey},
      ).timeout(const Duration(seconds: 15));
      if (resp.statusCode != 200) return const [];

      final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
      final rawModels = decoded['models'] as List<dynamic>? ?? const [];
      final candidates = <String>[];

      for (final item in rawModels) {
        if (item is! Map<String, dynamic>) continue;
        final fullName = (item['name'] as String? ?? '').trim();
        if (!fullName.startsWith('models/')) continue;
        final id = fullName.substring('models/'.length);
        final methods =
            (item['supportedGenerationMethods'] as List<dynamic>? ?? const [])
                .map((e) => e.toString())
                .toList();
        if (!methods.contains('generateContent')) continue;
        if (!_isTextChatGeminiModel(id)) continue;
        candidates.add(id);
      }

      candidates.sort((a, b) => _modelPriority(a).compareTo(_modelPriority(b)));
      return candidates;
    } catch (_) {
      return const [];
    }
  }

  static bool _isTextChatGeminiModel(String id) {
    final lower = id.toLowerCase();
    if (!lower.startsWith('gemini-')) return false;
    const excluded = [
      'embedding',
      'tts',
      'image',
      'live',
      'audio',
      'transcribe',
      'robotics',
      'decision',
      'nano-banana',
      'omni',
      'deep-research',
      'antigravity',
    ];
    return !excluded.any(lower.contains);
  }

  static int _modelPriority(String id) {
    final lower = id.toLowerCase();
    if (lower.contains('flash-lite')) return 0;
    if (lower.contains('flash')) return 1;
    if (lower.contains('helium')) return 2;
    if (lower.contains('neon')) return 3;
    if (lower.contains('carbon') || lower.contains('pro')) return 4;
    return 5;
  }

  /// Translates Gemini API HTTP status codes and error payloads into clear
  /// Traditional Chinese guidance.
  static String formatApiError(int statusCode, String responseBody) {
    String? apiMessage;
    try {
      final decoded = jsonDecode(responseBody);
      if (decoded is Map<String, dynamic>) {
        final err = decoded['error'];
        if (err is Map<String, dynamic> && err['message'] is String) {
          apiMessage = (err['message'] as String).trim();
        }
      }
    } catch (_) {}

    final lowerMsg = (apiMessage ?? '').toLowerCase();
    if (statusCode == 400 && lowerMsg.contains('api key')) {
      return 'Gemini API 金鑰格式無效，請至「設定 → 連接 AI」重新確認並貼上完整金鑰。';
    }
    if (statusCode == 401 || statusCode == 403) {
      return 'Gemini API 金鑰無效或權限不足，請確認已在 Google AI Studio 啟用並未受網域／IP 限制。';
    }
    if (statusCode == 404) {
      return '找不到可用的 Gemini 文字模型（HTTP 404），請確認 API Key 權限或稍後再試。';
    }
    if (statusCode == 429) {
      return 'Gemini API 已達免費額度或每分鐘請求上限（HTTP 429），請稍候片刻再重試。';
    }
    if (apiMessage != null && apiMessage.isNotEmpty) {
      return 'Gemini API 回應失敗 (HTTP $statusCode)：$apiMessage';
    }
    return 'Gemini API 回應失敗 (HTTP $statusCode)';
  }
}

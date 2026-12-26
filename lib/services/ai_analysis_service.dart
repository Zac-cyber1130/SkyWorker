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
}

class AiAnalysisResult {
  final MonthlyRosterStats stats;
  final String delaySummary;
  final String weatherClothingAdvice;
  final int? completedFlightMinutes;
  final String summaryText;
  final bool usedGemini;
  final bool usedGoogleSearch;

  const AiAnalysisResult({
    required this.stats,
    required this.delaySummary,
    this.weatherClothingAdvice = '',
    this.completedFlightMinutes,
    required this.summaryText,
    required this.usedGemini,
    this.usedGoogleSearch = false,
  });

  String get formattedCompletedFlightHours {
    final mins = completedFlightMinutes;
    if (mins == null || mins <= 0) return '0 小時 0 分鐘';
    final h = mins ~/ 60;
    final m = mins % 60;
    return '$h 小時 $m 分鐘';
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

    final todayKey = CalendarEvent.formatDateKey(referenceDate ?? DateTime.now());
    final completedEvents = monthEvents
        .where((e) => e.dateKey.compareTo(todayKey) <= 0)
        .toList();
    final upcomingEvents = monthEvents
        .where((e) => e.dateKey.compareTo(todayKey) > 0)
        .toList();

    String formatEventLine(CalendarEvent e) =>
        '${e.dateKey}: ${e.code} | ${e.title} | 航線:${e.origin}->${e.destination} | ${e.timeRangeLabel} | 表定時長:${e.duration} | ${e.notes}';

    final completedLines = completedEvents.isEmpty
        ? '（本月截至今日尚無已執飛航班）'
        : completedEvents.map(formatEventLine).join('\n');
    final upcomingLines = upcomingEvents.isEmpty
        ? '（本月後續已無尚未執飛航班）'
        : upcomingEvents.map(formatEventLine).join('\n');

    final prompt = '''
你是一位專業航空組員班表與飛航資訊分析助理，已開啟 Google Search 聯網功能。今天日期為 $todayKey。
請務必使用 Google Search 聯網查核以下 $year 年 $month 月班表的即時與歷史資訊：

【任務 1：已執飛航班（日期 <= $todayKey）】
- 請透過 Google Search 查核每班已執飛航班的實際航班紀錄（準點／延誤時間、實際飛時與機型）。
- 統計並分析：
  1. 本月已執飛航班的**準點率**（列出準點班次、延誤班次與明顯 DELAY 紀錄；若查無即時紀錄請註明並以表定推估）。
  2. 截至今日**已實際飛行時數**（累計小時與分鐘）。

【任務 2：尚未執飛航班（日期 > $todayKey）】
- 請透過 Google Search 查詢尚未執飛航班各**目的地城市**在該日期（或最新氣象預報／當月氣候）的**當地天氣狀況**（氣溫區間、降雨機率、日夜溫差）。
- 針對每個即將前往的外站目的地，提供具體實用的**穿著與攜帶衣物建議**（例如洋蔥式穿搭、防風防水外套、薄長袖、雨具等）。

請只回傳一個合法 JSON 物件（不要加上多餘前言或結尾說明），格式如下：
{
  "totalFlightMinutes": <本月累計總飛行分鐘數整數（已執飛實際飛時＋未執飛表定飛時）>,
  "completedFlightMinutes": <截至今日已執飛累計飛行分鐘數整數>,
  "delaySummary": "<簡潔摘要已執飛航班的準點率、已飛行時數與延誤狀況；若尚無已執飛航班請註明>",
  "weatherClothingAdvice": "<依各尚未執飛外站目的地條列 Google Search 查得的當地天氣狀況與穿著建議；若無未執飛航班請註明>",
  "aircraftMinutes": { "<機型名稱>": <累積飛行分鐘數整數> },
  "summaryText": "<繁體中文完整條列報告：\n1. 已執飛航班準點率與已飛行時數\n2. 尚未執飛航班目的地天氣狀況與穿著建議\n3. 本月累計飛時與機型分布\n4. 組員體力與備勤提醒>"
}

離線資料庫初步統計（表定基準）：
- 總飛行分鐘數：${offlineStats.totalFlightMinutes}
- 外站時數：${offlineStats.formattedLayoverHours}
- 機型分鐘數：${jsonEncode(offlineStats.aircraftMinutes)}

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

        final updatedStats = offlineStats.copyWith(
          totalFlightMinutes:
              (aiTotalMins != null && aiTotalMins >= 0) ? aiTotalMins : null,
          aircraftMinutes: aiAcMinutes.isNotEmpty ? aiAcMinutes : null,
        );

        return AiAnalysisResult(
          stats: updatedStats,
          delaySummary: aiDelay,
          weatherClothingAdvice: aiWeather,
          completedFlightMinutes:
              (aiCompletedMins != null && aiCompletedMins >= 0)
                  ? aiCompletedMins
                  : null,
          summaryText: aiSummary,
          usedGemini: true,
          usedGoogleSearch: result.usedGoogleSearch,
        );
      }

      return AiAnalysisResult(
        stats: offlineStats,
        delaySummary: '請參閱下方 AI 分析內容',
        summaryText: rawText,
        usedGemini: true,
        usedGoogleSearch: result.usedGoogleSearch,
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

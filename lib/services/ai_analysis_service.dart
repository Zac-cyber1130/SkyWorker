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
  final String summaryText;
  final bool usedGemini;

  const AiAnalysisResult({
    required this.stats,
    required this.delaySummary,
    required this.summaryText,
    required this.usedGemini,
  });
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

  /// Active Gemini models tried in order (fastest/lowest-cost general models first).
  /// If all static candidates return HTTP 404 (e.g., future model retirements),
  /// [analyzeMonth] automatically queries `/v1beta/models` to discover an active
  /// `generateContent` model for the user's API key.
  static const List<String> defaultCandidateModels = [
    'gemini-3.5-flash-lite',
    'gemini-helium',
    'gemini-2.5-flash-lite',
  ];

  /// Analyzes the monthly roster using Google Gemini API (structured JSON output)
  /// to evaluate completed historical flights (actual duration, aircraft, DELAY)
  /// and published schedule for upcoming flights.
  static Future<AiAnalysisResult> analyzeMonth({
    required int year,
    required int month,
    required List<CalendarEvent> monthEvents,
    required String apiKey,
    http.Client? httpClient,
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

    final todayKey = CalendarEvent.formatDateKey(DateTime.now());
    final rosterLines = monthEvents
        .map((e) =>
            '${e.dateKey}: ${e.code} | ${e.title} | ${e.timeRangeLabel} | 表定時長:${e.duration} | ${e.notes}')
        .join('\n');

    final prompt = '''
你是一位專業航空組員班表與歷史飛航分析助理。今天日期為 $todayKey。
請針對以下 $year 年 $month 月的班表進行分析：
- 對於日期在 $todayKey 之前（含當日已完成）的航班：分析該航班的歷史實際飛行時數、實際執飛機型種類與 DELAY（準點／延誤）狀況。
- 對於日期在 $todayKey 之後（尚未起飛）的未來航班：以航空公司當下公布的表定時間與機型計算。

請嚴格只回傳一個合法 JSON 物件，格式如下（不可包含多餘文字）：
{
  "totalFlightMinutes": <本月累計總飛行分鐘數整數>,
  "delaySummary": "<簡潔摘要本月已完成航班的準點與 DELAY 狀況；若皆為未來航班請註明皆尚未執飛>",
  "aircraftMinutes": { "<機型名稱>": <累積飛行分鐘數整數> },
  "summaryText": "<繁體中文條列說明：1.飛行狀況 2.實際/表定飛時 3.執飛機型分布 4.DELAY狀況與體力建議>"
}

離線資料庫初步統計（表定基準）：
- 總飛行分鐘數：${offlineStats.totalFlightMinutes}
- 外站時數：${offlineStats.formattedLayoverHours}
- 機型分鐘數：${jsonEncode(offlineStats.aircraftMinutes)}

班表明細：
$rosterLines
''';

    final client = httpClient ?? http.Client();
    final ownsClient = httpClient == null;
    try {
      final response = await _generateWithFallback(
        client: client,
        apiKey: trimmedKey,
        prompt: prompt,
      );

      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      final candidates = decoded['candidates'] as List<dynamic>?;
      final rawText = candidates?.isNotEmpty == true
          ? ((candidates!.first['content']?['parts'] as List<dynamic>?)
                  ?.first?['text'] as String?) ??
              ''
          : '';

      final cleanedJson = rawText
          .replaceAll(RegExp(r'^```json\s*', multiLine: true), '')
          .replaceAll(RegExp(r'^```\s*', multiLine: true), '')
          .trim();

      try {
        final parsed = jsonDecode(cleanedJson) as Map<String, dynamic>;
        final aiTotalMins = (parsed['totalFlightMinutes'] as num?)?.toInt();
        final aiDelay = (parsed['delaySummary'] as String?)?.trim() ?? '無異常延誤紀錄';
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
          summaryText: aiSummary,
          usedGemini: true,
        );
      } catch (_) {
        return AiAnalysisResult(
          stats: offlineStats,
          delaySummary: '請參閱下方 AI 分析內容',
          summaryText: rawText.trim(),
          usedGemini: true,
        );
      }
    } finally {
      if (ownsClient) {
        client.close();
      }
    }
  }

  static Future<http.Response> _generateWithFallback({
    required http.Client client,
    required String apiKey,
    required String prompt,
  }) async {
    final payload = jsonEncode({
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

    final tried = <String>{};
    http.Response? lastResponse;

    for (final model in defaultCandidateModels) {
      tried.add(model);
      final resp = await _postGenerateContent(
        client: client,
        apiKey: apiKey,
        model: model,
        payload: payload,
      );
      if (resp.statusCode == 200) return resp;
      lastResponse = resp;
      // Only fall through to another model if this model is not found / retired.
      if (resp.statusCode != 404) {
        throw Exception(formatApiError(resp.statusCode, resp.body));
      }
    }

    // All static candidate models returned 404: query /v1beta/models to find
    // an active generateContent-capable text model for this API key.
    final discovered = await _discoverAvailableModels(
      client: client,
      apiKey: apiKey,
    );
    for (final model in discovered) {
      if (tried.contains(model)) continue;
      tried.add(model);
      final resp = await _postGenerateContent(
        client: client,
        apiKey: apiKey,
        model: model,
        payload: payload,
      );
      if (resp.statusCode == 200) return resp;
      lastResponse = resp;
      if (resp.statusCode != 404) {
        throw Exception(formatApiError(resp.statusCode, resp.body));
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

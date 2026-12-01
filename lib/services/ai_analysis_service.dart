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
        if (ev.isOffDay || code == 'DO' || code == 'OFF') {
          offDays++;
          continue;
        }
        if (code == 'AIC' || code.startsWith('SH') || code == 'SBY') {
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

  /// Analyzes the monthly roster using Google Gemini API (structured JSON output)
  /// to evaluate completed historical flights (actual duration, aircraft, DELAY)
  /// and published schedule for upcoming flights.
  static Future<AiAnalysisResult> analyzeMonth({
    required int year,
    required int month,
    required List<CalendarEvent> monthEvents,
    required String apiKey,
  }) async {
    final offlineStats = computeStats(
      year: year,
      month: month,
      monthEvents: monthEvents,
    );

    if (apiKey.trim().isEmpty) {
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

    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/gemini-2.0-flash:generateContent?key=${Uri.encodeComponent(apiKey.trim())}',
    );

    final response = await http.post(
      uri,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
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
      }),
    );

    if (response.statusCode != 200) {
      throw Exception('Gemini API 回應失敗 (HTTP ${response.statusCode})');
    }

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
  }
}

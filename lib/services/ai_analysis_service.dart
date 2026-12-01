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
  final String summaryText;
  final bool usedGemini;

  const AiAnalysisResult({
    required this.stats,
    required this.summaryText,
    required this.usedGemini,
  });
}

class AiAnalysisService {
  static final RegExp _durationRegex = RegExp(r'(\d+)\s*小時\s*(\d+)?\s*分?');
  static final RegExp _aircraftRegex = RegExp(
    r'\b(A350-\d+|A330-\d+neo|A321neo|A320neo|B777-\d+[A-Z]*|B787-\d+|B737-\d+)\b',
    caseSensitive: false,
  );

  /// Computes deterministic local statistics for a month's roster events,
  /// accounting for outbound + return flight legs, layover days, and aircraft hours.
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

    // Group events by dateKey to detect same-day turnaround vs overnight layover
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

        // Actual flight leg (outbound or return)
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

      // If crew departed to an outstation without returning the same day, count 1 overnight layover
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

  /// Analyzes the monthly roster using Google Gemini API if [apiKey] is provided;
  /// otherwise returns a clear local statistical summary.
  static Future<AiAnalysisResult> analyzeMonth({
    required int year,
    required int month,
    required List<CalendarEvent> monthEvents,
    required String apiKey,
  }) async {
    final stats = computeStats(
      year: year,
      month: month,
      monthEvents: monthEvents,
    );

    if (apiKey.trim().isEmpty) {
      return AiAnalysisResult(
        stats: stats,
        usedGemini: false,
        summaryText: _buildLocalSummary(stats),
      );
    }

    final aircraftSummary = stats.aircraftMinutes.isEmpty
        ? '未標註'
        : stats.aircraftMinutes.entries
            .map((e) =>
                '${e.key} (${MonthlyRosterStats.formatAircraftDuration(e.value)})')
            .join('、');

    final rosterLines = monthEvents
        .map((e) =>
            '${e.dateKey}: ${e.code} | ${e.title} | ${e.timeRangeLabel} | 時長:${e.duration} | ${e.notes}')
        .join('\n');

    final prompt = '''
你是一位專業的航空組員班表分析助理。請根據以下 $year 年 $month 月的完整往返飛行班表資料，用繁體中文簡明條列分析以下四個面向：
1. 飛行狀況（本月飛航密度、去回程節奏、長短程比例、休假分布與體力負荷評估）
2. 外站天數（跨日長程過夜天數與主要外站航點）
3. 飛行時數（依去回程實際航段累計之總飛時與節奏建議）
4. 飛行機型種類（依各機型累積執飛時數分析）

本機統計參考：
- 飛行日數：${stats.flightDays} 天（共 ${stats.flightLegs} 個航段，含去回程）
- 休假日數：${stats.offDays} 天
- 待命/行政勤務：${stats.dutyStandbyDays} 天
- 外站天數：${stats.layoverDays} 天
- 累積總飛時：${stats.formattedFlightHours}
- 執飛機型時數：$aircraftSummary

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
        ]
      }),
    );

    if (response.statusCode != 200) {
      throw Exception('Gemini API 回應失敗 (HTTP ${response.statusCode})');
    }

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final candidates = decoded['candidates'] as List<dynamic>?;
    final text = candidates?.isNotEmpty == true
        ? ((candidates!.first['content']?['parts'] as List<dynamic>?)
                ?.first?['text'] as String?) ??
            ''
        : '';

    return AiAnalysisResult(
      stats: stats,
      usedGemini: true,
      summaryText: text.trim().isEmpty ? _buildLocalSummary(stats) : text.trim(),
    );
  }

  static String _buildLocalSummary(MonthlyRosterStats stats) {
    final aircraftText = stats.aircraftMinutes.isEmpty
        ? '尚未於備註標註機型'
        : stats.aircraftMinutes.entries
            .map((e) =>
                '${e.key}（${MonthlyRosterStats.formatAircraftDuration(e.value)}）')
            .join('、');
    final destText =
        stats.destinations.isEmpty ? '無' : stats.destinations.join('、');

    return '【本機基礎統計預覽（至「設定 ➔ 連接 AI」填入 Gemini API Key 可解鎖 AI 深度建議）】\n'
        '• 飛行狀況：本月共 ${stats.flightDays} 天飛行日（合計 ${stats.flightLegs} 航段，含去回程）、${stats.offDays} 天休假、${stats.dutyStandbyDays} 天地面/待命勤務。\n'
        '• 外站天數：共 ${stats.layoverDays} 天外站過夜（航點：$destText）。\n'
        '• 飛行時數：依去回程實際航段累計 ${stats.formattedFlightHours}。\n'
        '• 執飛機型時數：$aircraftText。';
  }
}

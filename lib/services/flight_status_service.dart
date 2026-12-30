import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/calendar_event.dart';

class ActualFlightStatusRecord {
  final String date;
  final String code;
  final String origin;
  final String destination;
  final String schedDep;
  final String actDep;
  final String schedArr;
  final String actArr;
  final int? delayMin;
  final String status;
  final String remark;
  final String aircraft;

  const ActualFlightStatusRecord({
    required this.date,
    required this.code,
    this.origin = '',
    this.destination = '',
    this.schedDep = '',
    this.actDep = '',
    this.schedArr = '',
    this.actArr = '',
    this.delayMin,
    this.status = '',
    this.remark = '',
    this.aircraft = '',
  });

  bool get isCancelled => status.toLowerCase() == 'cancelled';

  /// Standard aviation on-time threshold (A14/D15: <= 15 minutes late).
  bool get isOnTime => !isCancelled && (delayMin == null || delayMin! <= 15);

  factory ActualFlightStatusRecord.fromJson(Map<String, dynamic> json) {
    final rawDelay = json['delayMin'];
    final delay = rawDelay is num
        ? rawDelay.toInt()
        : int.tryParse((rawDelay ?? '').toString());
    return ActualFlightStatusRecord(
      date: (json['date'] as String? ?? '').trim(),
      code: (json['code'] as String? ?? '').trim().toUpperCase(),
      origin: (json['origin'] as String? ?? '').trim().toUpperCase(),
      destination: (json['destination'] as String? ?? '').trim().toUpperCase(),
      schedDep: (json['schedDep'] as String? ?? '').trim(),
      actDep: (json['actDep'] as String? ?? '').trim(),
      schedArr: (json['schedArr'] as String? ?? '').trim(),
      actArr: (json['actArr'] as String? ?? '').trim(),
      delayMin: delay,
      status: (json['status'] as String? ?? '').trim(),
      remark: (json['remark'] as String? ?? '').trim(),
      aircraft: (json['aircraft'] as String? ?? '').trim(),
    );
  }
}

class CompletedFlightPerformance {
  final int totalCompletedLegs;
  final int trackedLegs;
  final int onTimeLegs;
  final int delayedLegs;
  final int cancelledLegs;
  final String onTimeRateLabel;
  final String delaySummary;
  final List<String> detailLines;

  const CompletedFlightPerformance({
    required this.totalCompletedLegs,
    required this.trackedLegs,
    required this.onTimeLegs,
    required this.delayedLegs,
    required this.cancelledLegs,
    required this.onTimeRateLabel,
    required this.delaySummary,
    required this.detailLines,
  });

  bool get hasTdxData => trackedLegs > 0;
}

/// Reads the centrally collected Taiwan MOTC TDX monthly flight-status cache
/// from GitHub Pages (`data/flight_status/YYYY-MM.json`) and computes exact
/// on-time performance in Dart without calling Gemini Search.
class FlightStatusService {
  static const String defaultBaseUrl =
      'https://zac-cyber1130.github.io/SkyWorker/data/flight_status';
  static const Duration _timeout = Duration(seconds: 6);

  /// Normalizes `JX001` / `JX 1` -> `JX1` for alias-safe lookup.
  static String normalizeFlightAlias(String code) {
    final cleaned = code.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '');
    final m = RegExp(r'^([A-Z0-9]{2})0*(\d+)$').firstMatch(cleaned);
    if (m == null) return cleaned;
    return '${m.group(1)}${int.parse(m.group(2)!)}';
  }

  /// Fetches the monthly TDX status map keyed by `"YYYY-MM-DD|<alias>"`.
  /// Returns an empty map cleanly on 404 or offline errors.
  static Future<Map<String, ActualFlightStatusRecord>> fetchMonthlyStatus({
    required int year,
    required int month,
    String baseUrl = defaultBaseUrl,
    http.Client? httpClient,
    bool bypassCache = false,
  }) async {
    final ym = '$year-${month.toString().padLeft(2, '0')}';
    var uri = Uri.parse('${baseUrl.trim()}/$ym.json');
    if (bypassCache) {
      final params = Map<String, String>.from(uri.queryParameters);
      params['t'] = DateTime.now().millisecondsSinceEpoch.toString();
      uri = uri.replace(queryParameters: params);
    }
    final client = httpClient ?? http.Client();
    final ownsClient = httpClient == null;
    try {
      final resp = await client.get(uri).timeout(_timeout);
      if (resp.statusCode != 200) return const {};
      final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
      return parseMonthlyJson(decoded);
    } catch (_) {
      return const {};
    } finally {
      if (ownsClient) {
        client.close();
      }
    }
  }

  static Map<String, ActualFlightStatusRecord> parseMonthlyJson(
    Object? decoded,
  ) {
    if (decoded is! Map) return const {};
    final rawFlights = decoded['flights'];
    if (rawFlights is! Map) return const {};

    final out = <String, ActualFlightStatusRecord>{};
    rawFlights.forEach((key, value) {
      if (value is! Map) return;
      final rec = ActualFlightStatusRecord.fromJson(
        Map<String, dynamic>.from(value),
      );
      if (rec.date.isEmpty || rec.code.isEmpty) return;
      final aliasKey = '${rec.date}|${normalizeFlightAlias(rec.code)}';
      out[aliasKey] = rec;
    });
    return out;
  }

  /// Deterministically computes on-time rate and delay summary for
  /// [completedFlights] using the TDX monthly status map.
  static CompletedFlightPerformance evaluateCompletedFlights({
    required List<CalendarEvent> completedFlights,
    required Map<String, ActualFlightStatusRecord> tdxMonthlyMap,
  }) {
    if (completedFlights.isEmpty) {
      return const CompletedFlightPerformance(
        totalCompletedLegs: 0,
        trackedLegs: 0,
        onTimeLegs: 0,
        delayedLegs: 0,
        cancelledLegs: 0,
        onTimeRateLabel: '本月尚無已執飛航班',
        delaySummary: '截至今日尚未有已執飛航班紀錄。',
        detailLines: [],
      );
    }

    var tracked = 0;
    var onTime = 0;
    var delayed = 0;
    var cancelled = 0;
    final delayedNotes = <String>[];
    final detailLines = <String>[];

    for (final ev in completedFlights) {
      final aliasKey = '${ev.dateKey}|${normalizeFlightAlias(ev.code)}';
      final rec = tdxMonthlyMap[aliasKey];
      final route = ev.routeSummary.isNotEmpty ? ' (${ev.routeSummary})' : '';
      final mmdd = ev.dateKey.length >= 10
          ? ev.dateKey.substring(5).replaceAll('-', '/')
          : ev.dateKey;

      if (rec == null) {
        detailLines.add(
          '- $mmdd ${ev.code}$route：表定 ${ev.startTime}-${ev.endTime}（尚無 TDX 實測紀錄，依班表計算）',
        );
        continue;
      }

      tracked++;
      if (rec.isCancelled) {
        cancelled++;
        delayedNotes.add('$mmdd ${ev.code} 取消');
        detailLines.add('- $mmdd ${ev.code}$route：TDX 狀態「取消」');
      } else if (rec.isOnTime) {
        onTime++;
        final dNote = rec.delayMin != null
            ? (rec.delayMin! > 0
                ? '延誤 +${rec.delayMin} 分（準點）'
                : '準時／提早 ${rec.delayMin} 分')
            : '準點';
        detailLines.add('- $mmdd ${ev.code}$route：TDX 實測 $dNote');
      } else {
        delayed++;
        final dMin = rec.delayMin ?? 0;
        delayedNotes.add('$mmdd ${ev.code} +$dMin分');
        detailLines.add('- $mmdd ${ev.code}$route：TDX 實測延誤 +$dMin 分');
      }
    }

    if (tracked == 0) {
      return CompletedFlightPerformance(
        totalCompletedLegs: completedFlights.length,
        trackedLegs: 0,
        onTimeLegs: 0,
        delayedLegs: 0,
        cancelledLegs: 0,
        onTimeRateLabel: '依班表計算（尚無 TDX 實測紀錄）',
        delaySummary:
            '已完成 ${completedFlights.length} 腿航班，目前尚無 TDX 實測起降紀錄，飛時依班表排定值計算。',
        detailLines: detailLines,
      );
    }

    final pct = ((onTime / tracked) * 100).toStringAsFixed(0);
    final rateLabel = '$pct%（$onTime/$tracked 班準點 · TDX 實測）';
    final delaySummary = delayedNotes.isEmpty
        ? 'TDX 實測 $tracked 班全數準點（延誤 ≤ 15 分鐘）。'
        : 'TDX 實測 $tracked 班中 $onTime 班準點、$delayed 班延誤${cancelled > 0 ? '、$cancelled 班取消' : ''}（異常：${delayedNotes.take(4).join('、')}）。';

    return CompletedFlightPerformance(
      totalCompletedLegs: completedFlights.length,
      trackedLegs: tracked,
      onTimeLegs: onTime,
      delayedLegs: delayed,
      cancelledLegs: cancelled,
      onTimeRateLabel: rateLabel,
      delaySummary: delaySummary,
      detailLines: detailLines,
    );
  }
}

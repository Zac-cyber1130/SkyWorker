import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/flight_code.dart';

/// Parsed remote flight-code OTA bundle.
class OtaFlightCodePayload {
  final int version;
  final String season;
  final String updatedAt;
  final String notes;
  final List<FlightCode> codes;

  const OtaFlightCodePayload({
    required this.version,
    required this.season,
    required this.updatedAt,
    required this.notes,
    required this.codes,
  });
}

enum OtaSyncStatus {
  updated,
  upToDate,
  skipped,
  failed,
}

/// Outcome of checking and applying an OTA flight-code update.
class OtaFlightCodeSyncResult {
  final OtaSyncStatus status;
  final int version;
  final String season;
  final int updatedCount;
  final int preservedCount;
  final String message;

  const OtaFlightCodeSyncResult({
    required this.status,
    this.version = 0,
    this.season = '',
    this.updatedCount = 0,
    this.preservedCount = 0,
    required this.message,
  });

  bool get isSuccess =>
      status == OtaSyncStatus.updated ||
      status == OtaSyncStatus.upToDate ||
      status == OtaSyncStatus.skipped;
}

/// Fetches seasonal flight-code database updates over HTTPS (GitHub Pages /
/// static JSON) so iOS, Android, and Web users receive updated flight times
/// and new routes without reinstalling the app.
class FlightCodeOtaService {
  static const String defaultRemoteUrl =
      'https://zac-cyber1130.github.io/SkyWorker/data/flight_codes.json';
  static const Duration _requestTimeout = Duration(seconds: 8);
  static const int defaultMinValidCodes = 10;

  final String remoteUrl;
  final http.Client? httpClient;
  final int minValidCodes;

  const FlightCodeOtaService({
    this.remoteUrl = defaultRemoteUrl,
    this.httpClient,
    this.minValidCodes = defaultMinValidCodes,
  });

  /// Downloads and validates the remote flight-code JSON bundle.
  /// Supports both the wrapped manifest schema (`{version, season, codes}`)
  /// and a legacy raw JSON array (`[...]`).
  Future<OtaFlightCodePayload> fetchRemotePayload({
    bool bypassCache = false,
  }) async {
    final trimmed = remoteUrl.trim();
    if (trimmed.isEmpty) {
      throw Exception('尚未設定雲端代碼庫更新網址');
    }
    var uri = Uri.parse(trimmed);
    if (bypassCache) {
      final params = Map<String, String>.from(uri.queryParameters);
      params['t'] = DateTime.now().millisecondsSinceEpoch.toString();
      uri = uri.replace(queryParameters: params);
    }

    final client = httpClient;
    final resp = client != null
        ? await client.get(uri).timeout(_requestTimeout)
        : await http.get(uri).timeout(_requestTimeout);

    if (resp.statusCode != 200) {
      throw Exception('雲端代碼庫下載失敗 (HTTP ${resp.statusCode})');
    }

    final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
    return parsePayload(decoded, minValidCodes: minValidCodes);
  }

  /// Parses and validates a decoded JSON object or array into an
  /// [OtaFlightCodePayload].
  static OtaFlightCodePayload parsePayload(
    Object? decoded, {
    int minValidCodes = defaultMinValidCodes,
  }) {
    int version = 0;
    String season = '';
    String updatedAt = '';
    String notes = '';
    List<dynamic> rawCodes;

    if (decoded is Map) {
      final map = Map<String, dynamic>.from(decoded);
      final rawVer = map['version'];
      if (rawVer is num) {
        version = rawVer.toInt();
      } else if (rawVer is String) {
        version = int.tryParse(rawVer.trim()) ?? 0;
      }
      season = (map['season'] as String? ?? '').trim();
      updatedAt = (map['updatedAt'] as String? ?? '').trim();
      notes = (map['notes'] as String? ?? '').trim();
      final codesField = map['codes'];
      if (codesField is! List) {
        throw const FormatException('雲端代碼庫格式異常：缺少 codes 清單');
      }
      rawCodes = codesField;
    } else if (decoded is List) {
      rawCodes = decoded;
      version = 1;
    } else {
      throw const FormatException('雲端代碼庫格式異常：無法解析 JSON');
    }

    final seen = <String>{};
    final parsedCodes = <FlightCode>[];
    for (final item in rawCodes) {
      if (item is! Map) continue;
      final fc = FlightCode.fromMap(Map<String, Object?>.from(item));
      if (fc.normalizedCode.isEmpty) continue;
      if (seen.add(fc.normalizedCode)) {
        parsedCodes.add(fc);
      }
    }

    if (parsedCodes.length < minValidCodes) {
      throw FormatException(
        '雲端代碼庫資料筆數過少（僅 ${parsedCodes.length} 筆），已中止套用以保護本機資料',
      );
    }

    return OtaFlightCodePayload(
      version: version > 0 ? version : 1,
      season: season,
      updatedAt: updatedAt.isNotEmpty
          ? updatedAt
          : DateTime.now().toUtc().toIso8601String(),
      notes: notes,
      codes: parsedCodes,
    );
  }
}

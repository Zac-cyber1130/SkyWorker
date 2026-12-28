import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:http/http.dart' as http;

import '../models/flight_code.dart';
import 'ai_analysis_service.dart';
import 'ocr_recognition_result.dart';
import 'starlux_grid_parser.dart';

/// Fast multimodal roster OCR backed by Google Gemini Vision.
///
/// Designed for low latency (~1.5–3s):
/// - Skips re-encoding when the original JPEG/PNG is already compact (<= 400KB)
/// - Downscales oversized screenshots (max edge 1280px) via native `dart:ui`
/// - Requests ultra-compact JSON (`{"items":[{"d":"YYYY-MM-DD","c":"CODE"}]}`)
/// - Uses `gemini-3.5-flash-lite` first with automatic HTTP 404 fallback and
///   dynamic `/v1beta/models` discovery (shared with [AiAnalysisService]).
class GeminiVisionOcrService {
  static const int _maxEdgePx = 1280;
  static const int _directUploadByteLimit = 420 * 1024;

  static Future<OcrRecognitionResult> recognizeRosterImage({
    required Uint8List imageBytes,
    required String apiKey,
    Map<String, FlightCode>? codeLookup,
    http.Client? httpClient,
    bool skipImageResize = false,
    StarluxVisualGrid? visualGridOverride,
  }) async {
    final sw = Stopwatch()..start();
    final trimmedKey = apiKey.trim();
    if (trimmedKey.isEmpty) {
      return const OcrRecognitionResult(
        rawText: '',
        errorMessage: '尚未設定 Gemini API Key，請先至「設定 → 連接 AI」填入 API Key。',
      );
    }

    final prepared = skipImageResize
        ? (bytes: imageBytes, mimeType: _detectMimeType(imageBytes))
        : await _prepareFastImagePayload(imageBytes);

    // Extract pure-pixel STARLUX calendar grid blueprint (works on BOTH Mobile
    // and Web via dart:ui) to guide Gemini Vision and deterministically enforce
    // continuous multi-day bar spans during post-processing.
    final visualGrid = visualGridOverride ??
        (skipImageResize ? null : await _tryExtractVisualGrid(imageBytes));

    final knownDutyHint = codeLookup == null || codeLookup.isEmpty
        ? 'DO, HDO, OFF, ICT, AIC, AIC(A), CCD, MTM, PT5, SH06, SH15, SBY'
        : codeLookup.values
            .where((c) =>
                c.isAllDay ||
                !RegExp(r'^[A-Z]{2}\d{3,4}$').hasMatch(c.normalizedCode))
            .map((c) => c.normalizedCode)
            .take(40)
            .join(', ');

    final gridHintSection = visualGrid == null
        ? ''
        : '''

5. Follow this PIXEL-VERIFIED grid layout strictly — NEVER shorten a multi-day continuous bar or shift a gray DO into a red/blue/green bar's column:
${visualGrid.toPromptBlueprint()}
''';

    final prompt = '''
Extract EVERY flight and duty item from this monthly airline crew roster calendar screenshot.
Rules:
1. Identify the exact calendar year and month from the header (e.g. 2026.JUN = 2026-06, 2026.OCT = 2026-10) AND verify against the day numbers (01..31) in each Sun-Sat column, including leading previous-month and trailing next-month dates shown on the calendar.
2. For multi-day continuous flight bars spanning multiple consecutive dates (e.g. JX862|SDJ across 2 days, JX032|SEA across 4 days, or JX804|NRT across 2 days), emit one entry for EACH covered date with the flight number ONLY (strip "|SDJ", "|NRT", "|SEA", etc., e.g. "JX862", "JX032", "JX804"). Check the left and right edges of every bar carefully!
3. Include ALL duty/training/off codes verbatim (distinguish HDO vs DO, ICT vs AIC, keep parenthesized variants like AIC(A), CCD vs MTM, SH06, PT5, etc.; known duty codes include: $knownDutyHint). If a date has a second-row bar below the main bar (like PT5 under JX741), emit BOTH entries for that date.
4. Return STRICT compact JSON only, no markdown or explanation:
{"items":[{"d":"YYYY-MM-DD","c":"CODE"}]}$gridHintSection
''';

    final payload = jsonEncode({
      'contents': [
        {
          'parts': [
            {'text': prompt},
            {
              'inlineData': {
                'mimeType': prepared.mimeType,
                'data': base64Encode(prepared.bytes),
              }
            }
          ]
        }
      ],
      'generationConfig': {
        'temperature': 0,
        'responseMimeType': 'application/json',
      },
    });

    final client = httpClient ?? http.Client();
    final ownsClient = httpClient == null;
    try {
      final response = await _postWithModelFallback(
        client: client,
        apiKey: trimmedKey,
        payload: payload,
      );

      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      final candidates = decoded['candidates'] as List<dynamic>?;
      final rawText = candidates?.isNotEmpty == true
          ? ((candidates!.first['content']?['parts'] as List<dynamic>?)
                  ?.first?['text'] as String?) ??
              ''
          : '';

      final lines = parseCompactJsonToRosterLines(
        rawText,
        codeLookup: codeLookup,
        visualGrid: visualGrid,
      );
      sw.stop();

      if (lines.isEmpty) {
        return OcrRecognitionResult(
          rawText: '',
          usedGeminiVision: true,
          usedStarluxGridMode: visualGrid != null,
          elapsedMs: sw.elapsedMilliseconds,
          errorMessage: 'Gemini AI 未能從截圖辨識出班表項目，請確認圖片是否清晰完整。',
        );
      }

      return OcrRecognitionResult(
        rawText: lines.join('\n'),
        usedGeminiVision: true,
        usedStarluxGridMode: visualGrid != null,
        elapsedMs: sw.elapsedMilliseconds,
      );
    } catch (e) {
      sw.stop();
      final msg = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
      return OcrRecognitionResult(
        rawText: '',
        usedGeminiVision: true,
        usedStarluxGridMode: visualGrid != null,
        elapsedMs: sw.elapsedMilliseconds,
        errorMessage: msg,
      );
    } finally {
      if (ownsClient) {
        client.close();
      }
    }
  }

  static Future<StarluxVisualGrid?> _tryExtractVisualGrid(
    Uint8List imageBytes,
  ) async {
    try {
      final codec = await ui.instantiateImageCodec(imageBytes);
      final frame = await codec.getNextFrame();
      final image = frame.image;
      try {
        final byteData = await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        if (byteData == null) return null;
        return StarluxGridParser.extractVisualGrid(
          rgbaBytes: byteData.buffer.asUint8List(),
          width: image.width,
          height: image.height,
        );
      } finally {
        image.dispose();
        codec.dispose();
      }
    } catch (_) {
      return null;
    }
  }

  /// Parses compact Gemini Vision JSON output into normalized `YYYY-MM-DD CODE`
  /// lines ready for [RosterParser.parse]. When [visualGrid] is provided,
  /// reconciles multi-day continuous bar spans against the pixel-verified grid.
  static List<String> parseCompactJsonToRosterLines(
    String rawText, {
    Map<String, FlightCode>? codeLookup,
    StarluxVisualGrid? visualGrid,
  }) {
    final cleaned = rawText
        .replaceAll(RegExp(r'^```json\s*', multiLine: true), '')
        .replaceAll(RegExp(r'^```\s*', multiLine: true), '')
        .trim();
    if (cleaned.isEmpty) return const [];

    try {
      final decoded = jsonDecode(cleaned);
      final List<dynamic> rawItems;
      if (decoded is Map<String, dynamic>) {
        rawItems = (decoded['items'] as List<dynamic>?) ??
            (decoded['entries'] as List<dynamic>?) ??
            const [];
      } else if (decoded is List<dynamic>) {
        rawItems = decoded;
      } else {
        rawItems = const [];
      }

      final dateRegex = RegExp(r'^20\d{2}-\d{2}-\d{2}$');
      final parsedItems = <({String dateKey, String code})>[];
      final seen = <String>{};

      for (final item in rawItems) {
        if (item is! Map<String, dynamic>) continue;
        final rawDate = ((item['d'] ?? item['date']) as String? ?? '').trim();
        final rawCode = ((item['c'] ?? item['code']) as String? ?? '').trim();
        if (!dateRegex.hasMatch(rawDate) || rawCode.isEmpty) continue;

        final parts = rawCode.toUpperCase().split('|');
        final baseCode = parts.first.replaceAll(RegExp(r'\s+'), '');
        final airportHint = parts.length > 1 ? parts[1].trim() : null;
        if (baseCode.isEmpty) continue;

        final repaired = StarluxGridParser.correctCodeWithDatabase(
          rawCode: baseCode,
          airportHint: airportHint,
          codeLookup: codeLookup,
        );

        final dedupKey = '$rawDate $repaired';
        if (seen.add(dedupKey)) {
          parsedItems.add((dateKey: rawDate, code: repaired));
        }
      }

      if (parsedItems.isEmpty) return const [];

      if (visualGrid != null) {
        return StarluxGridParser.reconcileAiItemsWithVisualGrid(
          aiItems: parsedItems,
          visualGrid: visualGrid,
          codeLookup: codeLookup,
        );
      }

      return parsedItems.map((e) => '${e.dateKey} ${e.code}').toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<({Uint8List bytes, String mimeType})> _prepareFastImagePayload(
    Uint8List originalBytes,
  ) async {
    final originalMime = _detectMimeType(originalBytes);
    // Already compact JPEG/WebP/PNG: upload directly with zero decode/re-encode latency.
    if (originalBytes.length <= _directUploadByteLimit) {
      return (bytes: originalBytes, mimeType: originalMime);
    }

    try {
      final probeCodec = await ui.instantiateImageCodec(originalBytes);
      final probeFrame = await probeCodec.getNextFrame();
      final origW = probeFrame.image.width;
      final origH = probeFrame.image.height;
      probeFrame.image.dispose();
      probeCodec.dispose();

      final maxEdge = math.max(origW, origH);
      if (maxEdge <= _maxEdgePx) {
        return (bytes: originalBytes, mimeType: originalMime);
      }

      final scale = _maxEdgePx / maxEdge;
      final targetW = (origW * scale).round();
      final targetH = (origH * scale).round();
      final resizedCodec = await ui.instantiateImageCodec(
        originalBytes,
        targetWidth: targetW,
        targetHeight: targetH,
      );
      final resizedFrame = await resizedCodec.getNextFrame();
      final pngData = await resizedFrame.image.toByteData(
        format: ui.ImageByteFormat.png,
      );
      resizedFrame.image.dispose();
      resizedCodec.dispose();

      if (pngData != null && pngData.lengthInBytes < originalBytes.length) {
        return (bytes: pngData.buffer.asUint8List(), mimeType: 'image/png');
      }
    } catch (_) {
      // Fall back to original bytes safely.
    }
    return (bytes: originalBytes, mimeType: originalMime);
  }

  static String _detectMimeType(Uint8List bytes) {
    if (bytes.length >= 4 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'image/png';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'image/webp';
    }
    return 'image/jpeg';
  }

  static Future<http.Response> _postWithModelFallback({
    required http.Client client,
    required String apiKey,
    required String payload,
  }) async {
    final tried = <String>{};
    http.Response? lastResponse;

    for (final model in AiAnalysisService.defaultCandidateModels) {
      tried.add(model);
      final resp = await _postModel(
        client: client,
        apiKey: apiKey,
        model: model,
        payload: payload,
      );
      if (resp.statusCode == 200) return resp;
      lastResponse = resp;
      if (resp.statusCode != 404) {
        throw Exception(AiAnalysisService.formatApiError(resp.statusCode, resp.body));
      }
    }

    final discovered = await _discoverTextModels(client: client, apiKey: apiKey);
    for (final model in discovered) {
      if (tried.contains(model)) continue;
      tried.add(model);
      final resp = await _postModel(
        client: client,
        apiKey: apiKey,
        model: model,
        payload: payload,
      );
      if (resp.statusCode == 200) return resp;
      lastResponse = resp;
      if (resp.statusCode != 404) {
        throw Exception(AiAnalysisService.formatApiError(resp.statusCode, resp.body));
      }
    }

    throw Exception(
      AiAnalysisService.formatApiError(
        lastResponse?.statusCode ?? 404,
        lastResponse?.body ?? '',
      ),
    );
  }

  static Future<http.Response> _postModel({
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
        .timeout(const Duration(seconds: 30));
  }

  static Future<List<String>> _discoverTextModels({
    required http.Client client,
    required String apiKey,
  }) async {
    try {
      final resp = await client.get(
        Uri.parse('https://generativelanguage.googleapis.com/v1beta/models'),
        headers: {'x-goog-api-key': apiKey},
      ).timeout(const Duration(seconds: 12));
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
        final lower = id.toLowerCase();
        if (!lower.startsWith('gemini-')) continue;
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
        if (excluded.any(lower.contains)) continue;
        candidates.add(id);
      }

      candidates.sort((a, b) => _priority(a).compareTo(_priority(b)));
      return candidates;
    } catch (_) {
      return const [];
    }
  }

  static int _priority(String id) {
    final lower = id.toLowerCase();
    if (lower.contains('flash-lite')) return 0;
    if (lower.contains('flash')) return 1;
    if (lower.contains('helium')) return 2;
    if (lower.contains('neon')) return 3;
    return 4;
  }
}

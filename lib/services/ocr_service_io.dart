import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import '../models/flight_code.dart';
import 'gemini_vision_ocr_service.dart';
import 'ocr_recognition_result.dart';
import 'starlux_grid_parser.dart';

/// Hybrid OCR service for Android / iOS:
/// - Fast on-device Pass 1: Google ML Kit + [StarluxGridParser] (HSV bar
///   detection, auto horizontal bounds, dual-engine month detection, airport-
///   verified DB fuzzy matching, and second-row sub-duty bars).
/// - Selective Pass 2: High-contrast 3x upscaled crop OCR on only the cells
///   that were missed, unmatched, or faint gray (e.g. `HDO` vs `DO`).
/// - Optional Gemini Vision multimodal OCR ([GeminiVisionOcrService]) for
///   instant AI refinement or direct cross-airline recognition.
class OcrService {
  static const int _maxSecondPassCrops = 6;

  /// Runs fast on-device offline OCR (ML Kit Pass 1 + selective high-contrast
  /// Pass 2 crop recovery).
  Future<OcrRecognitionResult> recognizeOffline(
    String imagePath, {
    Uint8List? imageBytes,
    Map<String, FlightCode>? codeLookup,
  }) async {
    final sw = Stopwatch()..start();
    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      final inputImage = InputImage.fromFilePath(imagePath);
      final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
      try {
        final recognizedText = await recognizer.processImage(inputImage);
        final text = recognizedText.text.trim();
        if (text.isEmpty) {
          sw.stop();
          return OcrRecognitionResult(
            rawText: '',
            elapsedMs: sw.elapsedMilliseconds,
            errorMessage: '圖片未偵測到班表文字，請確認班表截圖是否完整清晰後重新選取。',
          );
        }

        // Extract word-level bounding boxes so adjacent single-day bars on the
        // same calendar row remain accurately separated by X coordinate.
        final boxes = <OcrTextBox>[];
        for (final block in recognizedText.blocks) {
          for (final line in block.lines) {
            if (line.elements.isNotEmpty) {
              for (final el in line.elements) {
                if (el.text.trim().isNotEmpty) {
                  boxes.add(
                    OcrTextBox(
                      text: el.text,
                      boundingBox: el.boundingBox,
                    ),
                  );
                }
              }
            } else if (line.text.trim().isNotEmpty) {
              boxes.add(
                OcrTextBox(
                  text: line.text,
                  boundingBox: line.boundingBox,
                ),
              );
            }
          }
        }

        // Attempt STARLUX calendar grid + colored bar recognition first.
        try {
          final fileBytes = imageBytes ?? await File(imagePath).readAsBytes();
          final codec = await ui.instantiateImageCodec(fileBytes);
          final frame = await codec.getNextFrame();
          final image = frame.image;
          try {
            final byteData = await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            );
            if (byteData != null) {
              final rgbaBytes = byteData.buffer.asUint8List();
              final detailed = StarluxGridParser.tryParseDetailed(
                rgbaBytes: rgbaBytes,
                width: image.width,
                height: image.height,
                rawText: text,
                textBoxes: boxes,
                codeLookup: codeLookup,
              );
              if (detailed != null && detailed.rosterText.trim().isNotEmpty) {
                var finalRosterText = detailed.rosterText;
                var remainingUncertain = detailed.uncertainCells.length;
                var usedSecondPass = false;

                // Selective Pass 2: high-contrast crop OCR ONLY on uncertain/
                // missed cells (capped at _maxSecondPassCrops for speed).
                if (detailed.uncertainCells.isNotEmpty) {
                  final patched = await _runSelectiveSecondPassCrops(
                    recognizer: recognizer,
                    rgbaBytes: rgbaBytes,
                    imageWidth: image.width,
                    imageHeight: image.height,
                    rosterText: finalRosterText,
                    uncertainCells: detailed.uncertainCells,
                    codeLookup: codeLookup,
                  );
                  finalRosterText = patched.rosterText;
                  remainingUncertain = patched.remainingUncertain;
                  usedSecondPass = patched.ranAnyCrop;
                }

                sw.stop();
                return OcrRecognitionResult(
                  rawText: finalRosterText,
                  usedStarluxGridMode: true,
                  usedSecondPassCrop: usedSecondPass,
                  uncertainCount: remainingUncertain,
                  elapsedMs: sw.elapsedMilliseconds,
                );
              }
            }
          } finally {
            image.dispose();
            codec.dispose();
          }
        } catch (_) {
          // If pixel decoding fails, fall through gracefully to raw ML Kit text.
        }

        sw.stop();
        return OcrRecognitionResult(
          rawText: text,
          uncertainCount: 1,
          elapsedMs: sw.elapsedMilliseconds,
        );
      } finally {
        await recognizer.close();
      }
    }

    sw.stop();
    return OcrRecognitionResult(
      rawText: '',
      elapsedMs: sw.elapsedMilliseconds,
      errorMessage: '目前平台不支援裝置端 ML Kit 辨識，請改用 Android / iOS 實機或啟用 Gemini AI 視覺辨識。',
    );
  }

  /// Runs fast Gemini Vision multimodal OCR on [imageBytes] (or reads from [imagePath]).
  Future<OcrRecognitionResult> recognizeWithGeminiVision({
    String? imagePath,
    Uint8List? imageBytes,
    required String apiKey,
    Map<String, FlightCode>? codeLookup,
  }) async {
    final bytes = imageBytes ??
        (imagePath != null && imagePath.isNotEmpty
            ? await File(imagePath).readAsBytes()
            : null);
    if (bytes == null || bytes.isEmpty) {
      return const OcrRecognitionResult(
        rawText: '',
        usedGeminiVision: true,
        errorMessage: '找不到可辨識的圖片資料，請重新選擇班表截圖。',
      );
    }
    return GeminiVisionOcrService.recognizeRosterImage(
      imageBytes: bytes,
      apiKey: apiKey,
      codeLookup: codeLookup,
    );
  }

  /// Unified recognition entry point supporting [OcrEngineMode.hybrid],
  /// [OcrEngineMode.offlineOnly], and [OcrEngineMode.geminiVision].
  Future<OcrRecognitionResult> recognizeImage(
    String imagePath, {
    Uint8List? imageBytes,
    Map<String, FlightCode>? codeLookup,
    String geminiApiKey = '',
    OcrEngineMode mode = OcrEngineMode.hybrid,
  }) async {
    if (mode == OcrEngineMode.geminiVision) {
      return recognizeWithGeminiVision(
        imagePath: imagePath,
        imageBytes: imageBytes,
        apiKey: geminiApiKey,
        codeLookup: codeLookup,
      );
    }

    final offline = await recognizeOffline(
      imagePath,
      imageBytes: imageBytes,
      codeLookup: codeLookup,
    );

    if (mode == OcrEngineMode.hybrid &&
        geminiApiKey.trim().isNotEmpty &&
        (!offline.hasText || offline.uncertainCount > 0)) {
      final aiResult = await recognizeWithGeminiVision(
        imagePath: imagePath,
        imageBytes: imageBytes,
        apiKey: geminiApiKey,
        codeLookup: codeLookup,
      );
      if (aiResult.hasText) {
        return aiResult;
      }
    }

    return offline;
  }

  Future<({String rosterText, int remainingUncertain, bool ranAnyCrop})>
      _runSelectiveSecondPassCrops({
    required TextRecognizer recognizer,
    required Uint8List rgbaBytes,
    required int imageWidth,
    required int imageHeight,
    required String rosterText,
    required List<StarluxUncertainCell> uncertainCells,
    Map<String, FlightCode>? codeLookup,
  }) async {
    // Prioritize truly missing/unmatched bars first, then faint gray bars
    final prioritized = List<StarluxUncertainCell>.from(uncertainCells)
      ..sort((a, b) {
        final aMissing = a.currentCode == 'UNKNOWN' ? 0 : (a.isMissingText ? 1 : 2);
        final bMissing = b.currentCode == 'UNKNOWN' ? 0 : (b.isMissingText ? 1 : 2);
        return aMissing.compareTo(bMissing);
      });

    final toProcess = prioritized.take(_maxSecondPassCrops).toList();
    final lines = rosterText.split('\n');
    var remaining = uncertainCells.length;
    var ranAny = false;

    for (var i = 0; i < toProcess.length; i++) {
      final cell = toProcess[i];
      File? tmpFile;
      try {
        final crop = StarluxGridParser.buildHighContrastCropRgba(
          rgbaBytes: rgbaBytes,
          imageWidth: imageWidth,
          imageHeight: imageHeight,
          cropRect: cell.cropRect,
        );
        final pngBytes = await _encodeRgbaToPng(
          crop.rgba,
          crop.width,
          crop.height,
        );
        if (pngBytes == null) continue;

        final tmpPath =
            '${Directory.systemTemp.path}/skyworker_crop_${DateTime.now().microsecondsSinceEpoch}_$i.png';
        tmpFile = File(tmpPath);
        await tmpFile.writeAsBytes(pngBytes, flush: true);

        ranAny = true;
        final recognized = await recognizer.processImage(
          InputImage.fromFilePath(tmpPath),
        );
        final recovered = StarluxGridParser.parseSingleCropText(
          rawText: recognized.text,
          colorName: cell.colorName,
          codeLookup: codeLookup,
        );

        if (recovered != null && recovered.isNotEmpty) {
          final isMatched = codeLookup == null ||
              codeLookup.isEmpty ||
              codeLookup.containsKey(recovered.toUpperCase());
          // Replace the uncertain entry for all dates spanned by this segment
          for (final dateKey in cell.dateKeys) {
            final oldLine = '$dateKey ${cell.currentCode}';
            final idx = lines.indexOf(oldLine);
            if (idx != -1) {
              lines[idx] = '$dateKey $recovered';
            }
          }
          if (isMatched) {
            remaining = (remaining - 1).clamp(0, uncertainCells.length);
          }
        }
      } catch (_) {
        // Keep Pass-1 output safely if a crop fails.
      } finally {
        try {
          if (tmpFile != null && await tmpFile.exists()) {
            await tmpFile.delete();
          }
        } catch (_) {}
      }
    }

    return (
      rosterText: lines.join('\n'),
      remainingUncertain: remaining,
      ranAnyCrop: ranAny,
    );
  }

  Future<Uint8List?> _encodeRgbaToPng(
    Uint8List rgba,
    int width,
    int height,
  ) async {
    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      rgba,
      width,
      height,
      ui.PixelFormat.rgba8888,
      completer.complete,
    );
    final img = await completer.future;
    try {
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      return data?.buffer.asUint8List();
    } finally {
      img.dispose();
    }
  }

  /// Sample roster text helper kept for unit tests.
  String buildSampleRosterText({DateTime? referenceMonth}) {
    final now = referenceMonth ?? DateTime.now();
    final m = now.month.toString().padLeft(2, '0');
    return '''
$m/01  JX800
$m/02  JX801
$m/03  OFF
$m/04  OFF
$m/05  JX820
$m/06  JX821
$m/07  SBY
$m/08  JX999
$m/09  OFF
$m/10  JX800
''';
  }
}

import 'dart:typed_data';

import '../models/flight_code.dart';
import 'gemini_vision_ocr_service.dart';
import 'ocr_recognition_result.dart';

/// Web-compatible OCR service.
///
/// Browser environments cannot run native ML Kit offline OCR, so when a Gemini
/// API Key is configured, [recognizeImage] and [recognizeWithGeminiVision]
/// execute fast Gemini Vision multimodal OCR directly from the selected
/// screenshot bytes.
class OcrService {
  Future<OcrRecognitionResult> recognizeOffline(
    String imagePath, {
    Uint8List? imageBytes,
    Map<String, FlightCode>? codeLookup,
  }) async {
    return const OcrRecognitionResult(
      rawText: '',
      errorMessage:
          '瀏覽器環境不支援原生離線 OCR，請填入 Gemini API Key 使用「AI 視覺辨識」，或改用 iOS / Android App。',
    );
  }

  Future<OcrRecognitionResult> recognizeWithGeminiVision({
    String? imagePath,
    Uint8List? imageBytes,
    required String apiKey,
    Map<String, FlightCode>? codeLookup,
  }) async {
    if (imageBytes == null || imageBytes.isEmpty) {
      return const OcrRecognitionResult(
        rawText: '',
        usedGeminiVision: true,
        errorMessage: '找不到可辨識的圖片資料，請重新選擇班表截圖。',
      );
    }
    return GeminiVisionOcrService.recognizeRosterImage(
      imageBytes: imageBytes,
      apiKey: apiKey,
      codeLookup: codeLookup,
    );
  }

  Future<OcrRecognitionResult> recognizeImage(
    String imagePath, {
    Uint8List? imageBytes,
    Map<String, FlightCode>? codeLookup,
    String geminiApiKey = '',
    OcrEngineMode mode = OcrEngineMode.hybrid,
  }) async {
    if (mode != OcrEngineMode.offlineOnly &&
        geminiApiKey.trim().isNotEmpty &&
        imageBytes != null &&
        imageBytes.isNotEmpty) {
      return recognizeWithGeminiVision(
        imagePath: imagePath,
        imageBytes: imageBytes,
        apiKey: geminiApiKey,
        codeLookup: codeLookup,
      );
    }
    return recognizeOffline(
      imagePath,
      imageBytes: imageBytes,
      codeLookup: codeLookup,
    );
  }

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

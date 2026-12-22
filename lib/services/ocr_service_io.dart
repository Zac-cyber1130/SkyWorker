import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import 'ocr_recognition_result.dart';
import 'starlux_grid_parser.dart';

/// On-device OCR service backed by Google ML Kit Text Recognition on Android/iOS,
/// enhanced with STARLUX calendar grid & colored bar recognition, plus an
/// explicit sample roster generator for manual testing/preview.
class OcrService {
  Future<OcrRecognitionResult> recognizeImage(String imagePath) async {
    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      final inputImage = InputImage.fromFilePath(imagePath);
      final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
      try {
        final recognizedText = await recognizer.processImage(inputImage);
        final text = recognizedText.text.trim();
        if (text.isEmpty) {
          return const OcrRecognitionResult(
            rawText: '',
            errorMessage: '圖片未偵測到班表文字，請確認截圖清晰度或手動點擊「載入範例測試」。',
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
          final fileBytes = await File(imagePath).readAsBytes();
          final codec = await ui.instantiateImageCodec(fileBytes);
          final frame = await codec.getNextFrame();
          final image = frame.image;
          try {
            final byteData = await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            );
            if (byteData != null) {
              final gridRoster = StarluxGridParser.tryParseToRosterText(
                rgbaBytes: byteData.buffer.asUint8List(),
                width: image.width,
                height: image.height,
                rawText: text,
                textBoxes: boxes,
              );
              if (gridRoster != null && gridRoster.trim().isNotEmpty) {
                return OcrRecognitionResult(
                  rawText: gridRoster,
                  usedStarluxGridMode: true,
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

        return OcrRecognitionResult(rawText: text);
      } finally {
        await recognizer.close();
      }
    }

    // Do not silently return fake roster data on unsupported platforms.
    return const OcrRecognitionResult(
      rawText: '',
      errorMessage: '目前平台不支援裝置端 ML Kit 辨識，請改用 Android / iOS 實機或點擊「載入範例測試」。',
    );
  }

  /// Generates a realistic monthly roster OCR text for the current month
  /// including both defined codes (JX800, JX801, JX820, OFF, SBY) and an
  /// undefined code (JX999) so users can test every MVP flow immediately.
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

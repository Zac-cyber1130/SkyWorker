import 'ocr_recognition_result.dart';

/// Web-compatible OCR service stub. Browser environments cannot run native
/// Google ML Kit text recognition, so users are guided to use sample or pasted
/// roster text instead of silently returning fake data.
class OcrService {
  Future<OcrRecognitionResult> recognizeImage(String imagePath) async {
    return const OcrRecognitionResult(
      rawText: '',
      errorMessage:
          '瀏覽器環境不支援原生 ML Kit 圖片辨識，請使用 iOS 或 Android App 進行班表截圖辨識。',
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

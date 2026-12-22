import 'dart:ui' show Rect;

class OcrTextBox {
  final String text;
  final Rect boundingBox;

  const OcrTextBox({
    required this.text,
    required this.boundingBox,
  });
}

class OcrRecognitionResult {
  final String rawText;
  final bool usedFallbackSample;
  final bool usedStarluxGridMode;
  final String? errorMessage;

  const OcrRecognitionResult({
    required this.rawText,
    this.usedFallbackSample = false,
    this.usedStarluxGridMode = false,
    this.errorMessage,
  });

  bool get hasText => rawText.trim().isNotEmpty;
}

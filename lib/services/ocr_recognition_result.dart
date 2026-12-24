import 'dart:ui' show Rect;

enum OcrEngineMode {
  /// Fast offline first (<1s), auto-escalating to Gemini Vision when uncertain
  /// or unmatched cells are detected (or directly on Web).
  hybrid,

  /// 100% on-device ML Kit + STARLUX grid parser (zero network).
  offlineOnly,

  /// Direct Gemini Vision multimodal OCR (~1.5-3s, cross-airline & Web capable).
  geminiVision,
}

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
  final bool usedSecondPassCrop;
  final bool usedGeminiVision;
  final int uncertainCount;
  final int elapsedMs;
  final String? errorMessage;

  const OcrRecognitionResult({
    required this.rawText,
    this.usedFallbackSample = false,
    this.usedStarluxGridMode = false,
    this.usedSecondPassCrop = false,
    this.usedGeminiVision = false,
    this.uncertainCount = 0,
    this.elapsedMs = 0,
    this.errorMessage,
  });

  bool get hasText => rawText.trim().isNotEmpty;
}

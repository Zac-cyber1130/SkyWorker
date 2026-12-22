class OcrRecognitionResult {
  final String rawText;
  final bool usedFallbackSample;
  final String? errorMessage;

  const OcrRecognitionResult({
    required this.rawText,
    this.usedFallbackSample = false,
    this.errorMessage,
  });

  bool get hasText => rawText.trim().isNotEmpty;
}

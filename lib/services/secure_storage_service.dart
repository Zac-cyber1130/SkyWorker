import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Encrypted key-value storage wrapper for sensitive credentials such as the
/// user's Google Gemini API key (iOS Keychain / Android KeyStore / WebCrypto).
class SecureStorageService {
  static const String geminiApiKeyStorageKey = 'skyworker_gemini_api_key';

  final FlutterSecureStorage? _storage;
  final Map<String, String> _memoryFallback = {};

  SecureStorageService({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(resetOnError: true),
              iOptions: IOSOptions(
                accessibility: KeychainAccessibility.first_unlock_this_device,
              ),
              webOptions: WebOptions(
                dbName: 'SkyWorkerSecureStorage',
                publicKey: 'SkyWorkerSecureKey',
              ),
            );

  /// Pure in-memory storage instance for deterministic unit / widget tests.
  SecureStorageService.inMemory() : _storage = null;

  Future<String> readGeminiApiKey() async {
    final storage = _storage;
    if (storage == null) {
      return _memoryFallback[geminiApiKeyStorageKey] ?? '';
    }
    try {
      final value = await storage.read(key: geminiApiKeyStorageKey);
      if (value != null && value.isNotEmpty) {
        _memoryFallback[geminiApiKeyStorageKey] = value;
        return value;
      }
      return _memoryFallback[geminiApiKeyStorageKey] ?? '';
    } on MissingPluginException {
      return _memoryFallback[geminiApiKeyStorageKey] ?? '';
    } on PlatformException {
      return _memoryFallback[geminiApiKeyStorageKey] ?? '';
    } catch (_) {
      return _memoryFallback[geminiApiKeyStorageKey] ?? '';
    }
  }

  Future<void> writeGeminiApiKey(String apiKey) async {
    final trimmed = apiKey.trim();
    if (trimmed.isEmpty) {
      await deleteGeminiApiKey();
      return;
    }
    _memoryFallback[geminiApiKeyStorageKey] = trimmed;
    final storage = _storage;
    if (storage == null) return;
    try {
      await storage.write(key: geminiApiKeyStorageKey, value: trimmed);
    } on MissingPluginException {
      // Headless widget tests without registered native channel.
    } on PlatformException {
      // Fallback to in-memory cache if secure storage is temporarily restricted.
    } catch (_) {
      // Ignore WebCrypto restrictions (e.g. insecure non-HTTPS context) safely.
    }
  }

  Future<void> deleteGeminiApiKey() async {
    _memoryFallback.remove(geminiApiKeyStorageKey);
    final storage = _storage;
    if (storage == null) return;
    try {
      await storage.delete(key: geminiApiKeyStorageKey);
    } on MissingPluginException {
      // Headless widget tests without registered native channel.
    } on PlatformException {
      // Ignore deletion errors if entry does not exist.
    } catch (_) {
      // Ignore platform-specific errors safely.
    }
  }
}

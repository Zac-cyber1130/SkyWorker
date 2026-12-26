import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

/// Web-only first-visit access passcode verification.
///
/// The expected SHA-256 digest is injected at build time via:
/// `--dart-define=WEB_ACCESS_HASH=<64-char-lowercase-sha256>`
///
/// In GitHub Actions (`deploy-web.yml`), the repository secret
/// `WEB_ACCESS_PASSCODE` is hashed automatically during build so the plaintext
/// passcode never appears in source code or build output.
///
/// Persistence follows Option B: once a browser successfully unlocks once,
/// it remains unlocked locally even if the passcode is later rotated; new
/// visitors / new browsers must enter the latest passcode.
class WebAccessGate {
  WebAccessGate._();

  static const String configuredHash =
      String.fromEnvironment('WEB_ACCESS_HASH');

  /// Computes the lowercase 64-character SHA-256 hex digest of [input]
  /// after trimming leading/trailing whitespace.
  static String hashPasscode(String input) {
    final normalized = input.trim();
    return sha256.convert(utf8.encode(normalized)).toString();
  }

  /// Returns `true` when [input] matches the configured (or overridden)
  /// SHA-256 hash using a constant-time comparison.
  static bool verifyPasscode(
    String input, {
    String? expectedHash,
  }) {
    final target = (expectedHash ?? configuredHash).trim().toLowerCase();
    final trimmedInput = input.trim();
    if (target.isEmpty || trimmedInput.isEmpty) {
      return false;
    }
    final actual = hashPasscode(trimmedInput).toLowerCase();
    return _constantTimeEquals(actual, target);
  }

  /// Determines whether the Web passcode gate screen must be shown.
  ///
  /// - Only active on Web (`isWeb == true`).
  /// - Disabled automatically when no `WEB_ACCESS_HASH` is configured.
  /// - Option B: returns `false` whenever [isAlreadyUnlocked] is `true`.
  static bool isGateRequired({
    required bool isAlreadyUnlocked,
    bool isWeb = kIsWeb,
    String? expectedHash,
  }) {
    if (!isWeb || isAlreadyUnlocked) {
      return false;
    }
    final target = (expectedHash ?? configuredHash).trim();
    return target.isNotEmpty;
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}

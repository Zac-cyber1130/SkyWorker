import 'dart:js_interop';

import 'package:material_ui/material_ui.dart';

@JS('document')
external _DomDocument? get _document;

extension type _DomDocument(JSObject _) implements JSObject {
  external _DomElement? get documentElement;
  external _DomElement? get body;
  external _DomElement? querySelector(String selectors);
}

extension type _DomElement(JSObject _) implements JSObject {
  external _DomStyle? get style;
  external void setAttribute(String name, String value);
}

extension type _DomStyle(JSObject _) implements JSObject {
  external set backgroundColor(String value);
}

String? _lastSyncedHex;

/// Syncs `html`, `body`, and `<meta name="theme-color">` with the active
/// SkyWorker airline theme background so iOS Safari / PWA never shows a color
/// seam at the top or bottom safe areas.
void syncWebSurfaceColor(Color color) {
  try {
    final argb = color.toARGB32();
    final hex = '#${(argb & 0x00FFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
    if (_lastSyncedHex == hex) return;
    _lastSyncedHex = hex;
    final doc = _document;
    doc?.documentElement?.style?.backgroundColor = hex;
    doc?.body?.style?.backgroundColor = hex;
    doc?.querySelector('meta[name="theme-color"]')?.setAttribute('content', hex);
  } catch (_) {
    // Ignore restricted DOM environments safely.
  }
}

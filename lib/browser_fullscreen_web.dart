import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Browser Fullscreen API adapter. The call is issued from the originating
/// button/key interaction so browser user-activation requirements are met.
class BrowserFullscreenBridge {
  const BrowserFullscreenBridge._();

  static Future<void> setEnabled(bool enabled) async {
    final document = web.document;
    if (enabled) {
      if (document.fullscreenElement != null) return;
      if (!document.fullscreenEnabled) {
        throw UnsupportedError('The browser or embedding frame disallows fullscreen mode.');
      }
      final root = document.documentElement;
      if (root == null) {
        throw StateError('The browser document has no root element.');
      }
      await root.requestFullscreen().toDart;
      return;
    }

    if (document.fullscreenElement != null) {
      await document.exitFullscreen().toDart;
    }
  }
}

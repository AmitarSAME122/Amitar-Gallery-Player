// Non-Web implementation of the conditional browser fullscreen bridge.
// In-app fullscreen remains available on native targets.
class BrowserFullscreenBridge {
  const BrowserFullscreenBridge._();

  static Future<void> setEnabled(bool enabled) async {
    throw UnsupportedError('Browser fullscreen is available only on Web.');
  }
}

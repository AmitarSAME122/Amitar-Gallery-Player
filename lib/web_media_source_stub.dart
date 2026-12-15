// Non-Web implementation of the conditional browser media bridge.
// The class name and static API intentionally match web_media_source_web.dart.
import 'dart:typed_data';

class MediaObjectUrlBridge {
  const MediaObjectUrlBridge._();

  static String create(Uint8List bytes, String mimeType) {
    throw UnsupportedError('Browser object URLs are available only on Web.');
  }

  static void revoke(String url) {}
}

import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

class MediaObjectUrlBridge {
  const MediaObjectUrlBridge._();

  static String create(Uint8List bytes, String mimeType) {
    if (bytes.isEmpty) {
      throw ArgumentError.value(
        bytes,
        'bytes',
        'Cannot create a media URL for an empty file.',
      );
    }
    final blob = web.Blob(
      <web.BlobPart>[bytes.toJS].toJS,
      web.BlobPropertyBag(type: mimeType),
    );
    final url = web.URL.createObjectURL(blob).trim();
    if (!url.startsWith('blob:')) {
      throw StateError('The browser did not return a valid Blob URL.');
    }
    return url;
  }

  static void revoke(String url) {
    final value = url.trim();
    if (value.startsWith('blob:')) {
      web.URL.revokeObjectURL(value);
    }
  }
}

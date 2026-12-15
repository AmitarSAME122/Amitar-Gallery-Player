import 'package:media_kit/media_kit.dart';

/// Browser-safe diagnostics. The Web media_kit backend uses the browser media
/// element and intentionally does not expose private decoder/libmpv properties.
Future<Map<String, String>> readVideoPlaybackDiagnostics({
  required Player player,
  required String platformLabel,
  required String playbackLabel,
}) async {
  return <String, String>{
    'Platform': platformLabel,
    'Playback': playbackLabel,
    'Decoder': 'Browser-managed; private browser decoder metrics are not exposed.',
  };
}

import 'package:media_kit/media_kit.dart';

/// Native-only libmpv diagnostics. This file is selected only when
/// `dart.library.io` is available; it is never compiled as the Web backend.
Future<Map<String, String>> readVideoPlaybackDiagnostics({
  required Player player,
  required String platformLabel,
  required String playbackLabel,
}) async {
  final result = <String, String>{
    'Platform': platformLabel,
    'Playback': playbackLabel,
  };
  final native = player.platform;
  if (native is! NativePlayer) {
    result['Decoder'] = 'Native media backend is not available.';
    return result;
  }

  const properties = <String, String>{
    'hwdec-current': 'Hardware decoder',
    'video-codec-name': 'Codec',
    'video-params': 'Video parameters',
    'container-fps': 'Container FPS',
    'estimated-vf-fps': 'Estimated decoded FPS',
    'decoder-frame-drop-count': 'Decoder dropped frames',
    'frame-drop-count': 'Renderer dropped frames',
    'avsync': 'A/V synchronization',
  };
  for (final entry in properties.entries) {
    try {
      final value = (await native.getProperty(
        entry.key,
        waitForInitialization: false,
      )).trim();
      if (value.isNotEmpty && value.toLowerCase() != 'null') {
        result[entry.value] = value;
      }
    } catch (_) {
      // MPV properties may be unavailable until a stream/output is initialized.
      // Diagnostics must never interrupt playback.
    }
  }
  result.putIfAbsent(
    'Hardware decoding',
    () => 'Unavailable before a supported video decoder is initialized.',
  );
  return result;
}

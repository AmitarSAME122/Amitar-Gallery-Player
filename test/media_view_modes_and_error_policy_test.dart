import 'package:amitar_gallery_player/AmitarGalleryPlayer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MediaViewMode', () {
    test('exposes list, grid, tiles and masonry collection views', () {
      expect(MediaViewMode.values, containsAll(<MediaViewMode>[
        MediaViewMode.list,
        MediaViewMode.grid,
        MediaViewMode.tiles,
        MediaViewMode.masonry,
      ]));
      expect(MediaViewMode.values, hasLength(4));
    });
  });

  group('MediaExportPolicy', () {
    test('offers only compatible non-GPL video encoder/container profiles', () {
      expect(MediaExportPolicy.supportsVideoCodec('mp4', 'h264'), isTrue);
      expect(MediaExportPolicy.supportsVideoCodec('mp4', 'mpeg4'), isTrue);
      expect(MediaExportPolicy.supportsVideoCodec('mp4', 'av1'), isFalse);
      expect(MediaExportPolicy.supportsVideoCodec('mkv', 'hevc'), isTrue);
      expect(MediaExportPolicy.supportsVideoCodec('mkv', 'av1'), isTrue);
      expect(MediaExportPolicy.supportsVideoCodec('webm', 'vp9'), isTrue);
      expect(MediaExportPolicy.supportsVideoCodec('webm', 'h264'), isFalse);
      expect(MediaExportPolicy.supportsVideoCodec('unknown', 'h264'), isFalse);
    });

    test('validates supported audio export containers case-insensitively', () {
      expect(MediaExportPolicy.supportsAudioFormat('mp3'), isTrue);
      expect(MediaExportPolicy.supportsAudioFormat(' M4A '), isTrue);
      expect(MediaExportPolicy.supportsAudioFormat('wav'), isTrue);
      expect(MediaExportPolicy.supportsAudioFormat('flac'), isFalse);
    });

    test('normalizes video codec and container identifiers', () {
      expect(MediaExportPolicy.supportsVideoCodec(' MP4 ', ' H264 '), isTrue);
      expect(MediaExportPolicy.supportsVideoCodec('WebM', 'VP9'), isTrue);
      expect(MediaExportPolicy.supportsVideoCodec('MKV', 'AV1'), isTrue);
      expect(MediaExportPolicy.supportsVideoCodec('MP4', ''), isFalse);
      expect(MediaExportPolicy.supportsVideoCodec('MP4', 'VP9'), isFalse);
    });
  });

  group('MediaErrorPolicy', () {
    test('ignores an empty browser media source only while idle', () {
      expect(
        MediaErrorPolicy.isIgnorableIdleSourceError(
          'MEDIA_ELEMENT_ERROR: Empty src attribute',
          hasActiveSource: false,
        ),
        isTrue,
      );
    });

    test('does not hide an empty source error while media is opening or active', () {
      expect(
        MediaErrorPolicy.isIgnorableIdleSourceError(
          'MEDIA_ELEMENT_ERROR: Empty src attribute',
          hasActiveSource: true,
        ),
        isFalse,
      );
    });

    test('does not hide unrelated decoder or network errors', () {
      expect(
        MediaErrorPolicy.isIgnorableIdleSourceError(
          'Could not initialize decoder',
          hasActiveSource: false,
        ),
        isFalse,
      );
    });
  });
}

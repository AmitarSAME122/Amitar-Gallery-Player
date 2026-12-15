import 'package:amitar_gallery_player/AmitarGalleryPlayer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MediaControlPolicy', () {
    test('image controls are isolated from audio and video actions', () {
      final actions = MediaControlPolicy.actionsFor(MediaKind.image);

      expect(actions, contains(MediaControlAction.imageZoom));
      expect(actions, contains(MediaControlAction.imageExport));
      expect(actions, contains(MediaControlAction.imageEffects));
      expect(actions, contains(MediaControlAction.imageAdvancedEdit));
      expect(actions, isNot(contains(MediaControlAction.videoEditExport)));
      expect(actions, isNot(contains(MediaControlAction.audioEditExport)));
      expect(actions, isNot(contains(MediaControlAction.videoSubtitles)));
      expect(actions, isNot(contains(MediaControlAction.videoFrameCapture)));
      expect(actions, isNot(contains(MediaControlAction.audioPitch)));
      expect(actions, isNot(contains(MediaControlAction.audioOutput)));
      expect(actions, isNot(contains(MediaControlAction.transport)));
    });

    test('video exposes only playable and video-specific actions', () {
      final actions = MediaControlPolicy.actionsFor(MediaKind.video);

      expect(actions, containsAll(<MediaControlAction>[
        MediaControlAction.queue,
        MediaControlAction.transport,
        MediaControlAction.timeline,
        MediaControlAction.volume,
        MediaControlAction.videoSubtitles,
        MediaControlAction.videoAudioTracks,
        MediaControlAction.videoExternalSubtitle,
        MediaControlAction.videoExternalAudio,
        MediaControlAction.videoFrameCapture,
        MediaControlAction.videoEffects,
        MediaControlAction.shuffleRepeat,
        MediaControlAction.videoEditExport,
      ]));
      expect(actions, isNot(contains(MediaControlAction.audioEditExport)));
      expect(actions, isNot(contains(MediaControlAction.imageAdvancedEdit)));
      expect(actions, isNot(contains(MediaControlAction.imageExport)));
      expect(actions, isNot(contains(MediaControlAction.imageZoom)));
      expect(actions, isNot(contains(MediaControlAction.audioPitch)));
    });

    test('audio has transport, timeline, queue and audio-only tools', () {
      final actions = MediaControlPolicy.actionsFor(MediaKind.audio);

      expect(actions, containsAll(<MediaControlAction>[
        MediaControlAction.queue,
        MediaControlAction.transport,
        MediaControlAction.timeline,
        MediaControlAction.volume,
        MediaControlAction.shuffleRepeat,
        MediaControlAction.audioPitch,
        MediaControlAction.audioExternalTrack,
        MediaControlAction.audioOutput,
        MediaControlAction.audioEditExport,
      ]));
      expect(actions, isNot(contains(MediaControlAction.videoEditExport)));
      expect(actions, isNot(contains(MediaControlAction.imageAdvancedEdit)));
      expect(actions, isNot(contains(MediaControlAction.videoSubtitles)));
      expect(actions, isNot(contains(MediaControlAction.videoFrameCapture)));
      expect(actions, isNot(contains(MediaControlAction.imageExport)));
      expect(actions, isNot(contains(MediaControlAction.imageZoom)));
    });

    test('unknown media has no media-specific controls', () {
      expect(MediaControlPolicy.actionsFor(MediaKind.unknown), isEmpty);
      expect(MediaControlPolicy.isPlayable(MediaKind.unknown), isFalse);
      expect(MediaControlPolicy.isPlayable(null), isFalse);
    });

    test('timeline safely handles zero duration and clamps positions', () {
      expect(MediaControlPolicy.timelineMax(0), 1.0);
      expect(MediaControlPolicy.timelineMax(-1), 1.0);
      expect(MediaControlPolicy.timelineValue(300, 0), 0.0);
      expect(MediaControlPolicy.timelineValue(-10, 120), 0.0);
      expect(MediaControlPolicy.timelineValue(240, 120), 120.0);
      expect(MediaControlPolicy.timelineValue(60, 120), 60.0);
      expect(MediaControlPolicy.canSeek(0), isFalse);
      expect(MediaControlPolicy.canSeek(-1), isFalse);
      expect(MediaControlPolicy.canSeek(1), isTrue);
    });
  });
}

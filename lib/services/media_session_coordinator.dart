import 'dart:async';

import 'package:flutter_media_session/flutter_media_session.dart' as media_session;
import 'package:media_kit/media_kit.dart';
import 'package:universal_io/universal_io.dart' as uio;

typedef MediaSessionCommand = Future<void> Function();
typedef MediaSessionSeekCommand = Future<void> Function(Duration position);

/// Owns the single process-wide operating-system/browser media session.
///
/// The OS exposes one transport session per app. The primary player or the
/// currently audio-focused workspace pane is bound at a time. This coordinator
/// serializes native updates and rejects stale player/metadata callbacks when
/// a media item changes or a different pane receives audio focus.
class MediaSessionCoordinator {
  final media_session.FlutterMediaSession _session =
      media_session.FlutterMediaSession();
  final List<StreamSubscription<dynamic>> _subscriptions = [];

  Player? _player;
  String _title = '';
  String? _artist;
  String? _album;
  bool _active = false;
  bool _disposed = false;
  bool _desktopIdentityConfigured = false;
  Future<void>? _activation;
  Future<void> _lifecycleChain = Future<void>.value();
  Future<void> _platformUpdateChain = Future<void>.value();
  int _generation = 0;
  Duration _lastPublishedPosition = Duration.zero;

  bool get isActive => _active;
  Player? get activePlayer => _player;

  Future<void> bind({
    required Player player,
    required String title,
    String? artist,
    String? album,
    required MediaSessionCommand onPlay,
    required MediaSessionCommand onPause,
    required MediaSessionCommand onStop,
    required MediaSessionSeekCommand onSeekTo,
    MediaSessionCommand? onSkipToNext,
    MediaSessionCommand? onSkipToPrevious,
    MediaSessionCommand? onRewind,
    MediaSessionCommand? onFastForward,
  }) {
    final generation = ++_generation;
    return _enqueueLifecycle(() => _bind(
          player: player,
          title: title,
          artist: artist,
          album: album,
          onPlay: onPlay,
          onPause: onPause,
          onStop: onStop,
          onSeekTo: onSeekTo,
          onSkipToNext: onSkipToNext,
          onSkipToPrevious: onSkipToPrevious,
          onRewind: onRewind,
          onFastForward: onFastForward,
          generation: generation,
        ));
  }

  Future<void> _bind({
    required Player player,
    required String title,
    String? artist,
    String? album,
    required MediaSessionCommand onPlay,
    required MediaSessionCommand onPause,
    required MediaSessionCommand onStop,
    required MediaSessionSeekCommand onSeekTo,
    MediaSessionCommand? onSkipToNext,
    MediaSessionCommand? onSkipToPrevious,
    MediaSessionCommand? onRewind,
    MediaSessionCommand? onFastForward,
    required int generation,
  }) async {
    if (_disposed || generation != _generation) return;
    await _ensureActive();
    if (_disposed || generation != _generation) return;

    // Recreate subscriptions even when the Player instance is unchanged:
    // its media item and metadata closures may have changed after `open()`.
    await _cancelPlayerSubscriptions();
    if (_disposed || generation != _generation) return;
    _player = player;
    _title = title;
    _artist = artist;
    _album = album;
    _lastPublishedPosition = Duration.zero;

    _subscriptions.add(player.stream.playing.listen((_) {
      if (generation == _generation) {
        unawaited(_publishPlaybackState(generation));
      }
    }));
    _subscriptions.add(player.stream.position.listen((position) {
      if (generation != _generation) return;
      if ((position - _lastPublishedPosition).inMilliseconds.abs() >= 700) {
        _lastPublishedPosition = position;
        unawaited(_publishPlaybackState(generation));
      }
    }));
    _subscriptions.add(player.stream.duration.listen((_) {
      if (generation != _generation) return;
      unawaited(_publishMetadata(generation));
      unawaited(_publishPlaybackState(generation));
    }));
    _subscriptions.add(player.stream.buffer.listen((_) {
      if (generation == _generation) {
        unawaited(_publishPlaybackState(generation));
      }
    }));
    _subscriptions.add(player.stream.rate.listen((_) {
      if (generation == _generation) {
        unawaited(_publishPlaybackState(generation));
      }
    }));

    _session.setActionHandler(
      onPlay: () => unawaited(_runCommand(onPlay)),
      onPause: () => unawaited(_runCommand(onPause)),
      onStop: () => unawaited(_runCommand(onStop)),
      onSeekTo: (position) => unawaited(_runSeek(onSeekTo, position)),
      onSkipToNext: onSkipToNext == null
          ? null
          : () => unawaited(_runCommand(onSkipToNext)),
      onSkipToPrevious: onSkipToPrevious == null
          ? null
          : () => unawaited(_runCommand(onSkipToPrevious)),
      onRewind: onRewind == null
          ? null
          : () => unawaited(_runCommand(onRewind)),
      onFastForward: onFastForward == null
          ? null
          : () => unawaited(_runCommand(onFastForward)),
    );

    await _publishMetadata(generation);
    await _publishPlaybackState(generation);
    if (_disposed || generation != _generation) return;
    await _enqueuePlatformUpdate(() async {
      if (_disposed || generation != _generation) return;
      await media_session.FlutterMediaSessionPlatform.instance
          .updateAvailableActions(<media_session.MediaAction>{
        media_session.MediaAction.play,
        media_session.MediaAction.pause,
        media_session.MediaAction.stop,
        media_session.MediaAction.seekTo,
        if (onSkipToNext != null) media_session.MediaAction.skipToNext,
        if (onSkipToPrevious != null) media_session.MediaAction.skipToPrevious,
      });
    });
  }

  Future<void> _configureDesktopMediaIdentity() async {
    // The unified API registers a Windows AUMID or Linux MPRIS DesktopEntry.
    // Other targets either derive identity from their app bundle/browser or
    // do not expose a process-level desktop identity.
    if (!(uio.Platform.isWindows || uio.Platform.isLinux) ||
        _desktopIdentityConfigured) {
      return;
    }
    try {
      await media_session.FlutterMediaSessionPlatform.instance.setAppId(
        'com.amitar.AmitarGalleryPlayer',
        displayName: 'AmitarGalleryPlayer',
      );
      _desktopIdentityConfigured = true;
    } catch (_) {
      // Identity metadata is best-effort; it must never block media playback.
    }
  }

  Future<void> _ensureActive() async {
    if (_active) return;
    await _configureDesktopMediaIdentity();
    _activation ??= _session.activate().then((_) {
      _active = true;
    });
    try {
      await _activation;
    } catch (_) {
      _activation = null;
      rethrow;
    }
  }

  Future<void> _enqueueLifecycle(Future<void> Function() operation) {
    final next = _lifecycleChain.then((_) => operation());
    _lifecycleChain = next.catchError((Object _) {});
    return next;
  }

  Future<void> _enqueuePlatformUpdate(Future<void> Function() update) {
    final next = _platformUpdateChain.then((_) => update());
    _platformUpdateChain = next.catchError((Object _) {});
    return next;
  }

  Future<void> _runCommand(MediaSessionCommand command) async {
    try {
      await command();
    } catch (_) {
      // A transient remote-command failure must not stop the visible player.
    }
  }

  Future<void> _runSeek(
    MediaSessionSeekCommand command,
    Duration position,
  ) async {
    try {
      await command(position);
    } catch (_) {
      // Seeking can be unavailable while a source is still opening.
    }
  }

  Future<void> _publishMetadata(int generation) async {
    final player = _player;
    if (!_active || _disposed || generation != _generation || player == null) {
      return;
    }
    await _enqueuePlatformUpdate(() async {
      if (!_active ||
          _disposed ||
          generation != _generation ||
          !identical(_player, player)) {
        return;
      }
      await media_session.FlutterMediaSessionPlatform.instance.updateMetadata(
        media_session.MediaMetadata(
          title: _title,
          artist: (_artist == null || _artist!.trim().isEmpty) ? null : _artist,
          album: (_album == null || _album!.trim().isEmpty) ? null : _album,
          duration: player.state.duration,
        ),
      );
    });
  }

  Future<void> _publishPlaybackState(int generation) async {
    final player = _player;
    if (!_active || _disposed || generation != _generation || player == null) {
      return;
    }
    final state = player.state;
    final status = state.buffering
        ? media_session.PlaybackStatus.buffering
        : state.playing
            ? media_session.PlaybackStatus.playing
            : state.completed
                ? media_session.PlaybackStatus.ended
                : media_session.PlaybackStatus.paused;
    final repeatMode = switch (state.playlistMode) {
      PlaylistMode.single => media_session.MediaRepeatMode.one,
      PlaylistMode.loop => media_session.MediaRepeatMode.all,
      _ => media_session.MediaRepeatMode.none,
    };
    await _enqueuePlatformUpdate(() async {
      if (!_active ||
          _disposed ||
          generation != _generation ||
          !identical(_player, player)) {
        return;
      }
      await media_session.FlutterMediaSessionPlatform.instance.updatePlaybackState(
        media_session.PlaybackState(
          status: status,
          position: state.position,
          speed: state.rate,
          bufferedPosition: state.buffer,
          repeatMode: repeatMode,
          shuffleModeEnabled: false,
        ),
      );
    });
  }

  Future<void> _cancelPlayerSubscriptions() async {
    final oldSubscriptions = List<StreamSubscription<dynamic>>.from(_subscriptions);
    _subscriptions.clear();
    for (final subscription in oldSubscriptions) {
      try {
        await subscription.cancel();
      } catch (_) {
        // Always attempt to release the remaining listeners.
      }
    }
  }

  Future<void> unbindIf(Player player) async {
    if (!identical(_player, player)) return;
    await deactivate();
  }

  Future<void> deactivate() {
    final generation = ++_generation;
    return _enqueueLifecycle(() => _deactivate(generation));
  }

  Future<void> _deactivate(int generation) async {
    await _cancelPlayerSubscriptions();
    if (generation != _generation) return;
    _player = null;
    _title = '';
    _artist = null;
    _album = null;
    _lastPublishedPosition = Duration.zero;
    try {
      _session.clearActionHandler();
    } catch (_) {}

    // If activate() was still pending, wait for it before deactivating. This
    // avoids a late activation completing after a previous deactivation.
    final pendingActivation = _activation;
    if (pendingActivation != null) {
      try {
        await pendingActivation;
      } catch (_) {}
    }
    if (generation != _generation) return;
    try {
      await _platformUpdateChain;
    } catch (_) {}
    if (generation != _generation) return;
    if (!_active) {
      _activation = null;
      return;
    }
    try {
      await _session.deactivate();
    } catch (_) {
      // The host may already have removed the session during app shutdown.
    } finally {
      _active = false;
      _activation = null;
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await deactivate();
  }
}

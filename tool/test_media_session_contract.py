"""Regression checks for system media-session integration and multi-window audio focus."""
from __future__ import annotations

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "lib/AmitarGalleryPlayer.dart").read_text(encoding="utf-8")
SERVICE = (ROOT / "lib/services/media_session_coordinator.dart").read_text(encoding="utf-8")
PUBSPEC = (ROOT / "pubspec.yaml").read_text(encoding="utf-8")
BOOTSTRAP = (ROOT / "tool/bootstrap_platforms.py").read_text(encoding="utf-8")


class MediaSessionContractTests(unittest.TestCase):
    def test_media_session_is_a_direct_dependency_and_generation_safe(self) -> None:
        self.assertIn("flutter_media_session: ^3.3.1", PUBSPEC)
        self.assertIn("class MediaSessionCoordinator", SERVICE)
        self.assertIn("generation != _generation", SERVICE)
        self.assertIn("_platformUpdateChain", SERVICE)
        self.assertIn("setActionHandler(", SERVICE)
        self.assertIn("updateMetadata(", SERVICE)
        self.assertIn("updatePlaybackState(", SERVICE)
        self.assertIn("updateAvailableActions(", SERVICE)

    def test_remote_controls_cover_transport_and_playlist_actions(self) -> None:
        for action in ("onPlay:", "onPause:", "onStop:", "onSeekTo:", "onSkipToNext:", "onSkipToPrevious:", "onRewind:", "onFastForward:"):
            self.assertIn(action, SERVICE)
        self.assertIn("bindSystemMediaSession", SOURCE)
        self.assertIn("detachSystemMediaSession", SOURCE)
        self.assertIn("mediaSessionEnabled", SOURCE)

    def test_macos_ios_background_configuration_and_user_facing_setting_exist(self) -> None:
        self.assertIn('"UIBackgroundModes": ["audio"]', BOOTSTRAP)
        self.assertIn("System media controls", SOURCE)
        self.assertIn("mediaSessionEnabled", SOURCE)

    def test_desktop_identity_uses_unified_windows_and_linux_api(self) -> None:
        self.assertIn("setAppId(", SERVICE)
        self.assertNotIn("setWindowsAppUserModelId(", SERVICE)
        self.assertIn("uio.Platform.isWindows || uio.Platform.isLinux", SERVICE)
        self.assertIn("com.amitar.AmitarGalleryPlayer", SERVICE)
        self.assertIn("displayName: 'AmitarGalleryPlayer'", SERVICE)
        self.assertIn("await _configureDesktopMediaIdentity();", SERVICE)
        self.assertIn("_desktopIdentityConfigured", SERVICE)

    def test_web_is_not_excluded_and_focus_owner_survives_setting_toggle(self) -> None:
        self.assertNotIn("if (!kIsWeb) unawaited(bindSystemMediaSession", SOURCE)
        self.assertIn("_systemMediaSessionPlayer", SOURCE)
        self.assertIn("rememberedPlayer.state.playing", SOURCE)
        self.assertIn("_systemMediaSessionPrimary", SOURCE)
        self.assertIn("await detachSystemMediaSession(player);", SOURCE)

    def test_switching_media_clears_only_the_session_owned_by_that_player(self) -> None:
        self.assertIn(
            "await detachSystemMediaSession(player);\n        if (_controllerDisposed || requestToken != _playbackRequestToken) return;",
            SOURCE,
        )
        video_start = SOURCE.index("final ownerKey = 'multi:${widget.entry.id}")
        audio_start = SOURCE.index("final ownerKey = 'multi-audio:${widget.entry.id}")
        video_chunk = SOURCE[video_start:video_start + 1200]
        audio_chunk = SOURCE[audio_start:audio_start + 1200]
        self.assertIn("await widget.controller.detachSystemMediaSession(_player);", video_chunk)
        self.assertIn("await widget.controller.detachSystemMediaSession(_player);", audio_chunk)

    def test_workspace_audio_focus_is_exclusive_and_can_be_cleared(self) -> None:
        self.assertIn("_audioFocusId = _audioFocusId == entry.id ? null : entry.id", SOURCE)
        self.assertIn("widget.audioFocused ? _paneVolume : 0", SOURCE)
        self.assertIn("Future<void> _setPaneVolume(double value)", SOURCE)


if __name__ == "__main__":
    unittest.main()

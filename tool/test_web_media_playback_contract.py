"""Static regression contracts for safe browser media import and playback."""
from __future__ import annotations

import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "lib/AmitarGalleryPlayer.dart").read_text(encoding="utf-8")
PUBSPEC = (ROOT / "pubspec.yaml").read_text(encoding="utf-8")
LOCK_PATH = ROOT / "pubspec.lock"
LOCK = LOCK_PATH.read_text(encoding="utf-8") if LOCK_PATH.is_file() else ""


class WebMediaPlaybackContractTests(unittest.TestCase):
    def test_browser_bridge_is_conditional_and_uses_standard_web_api(self) -> None:
        self.assertIn("if (dart.library.js_interop) 'web_media_source_web.dart'", SOURCE)
        self.assertIn("package:web/web.dart", (ROOT / "lib/web_media_source_web.dart").read_text(encoding="utf-8"))
        web_helper = (ROOT / "lib/web_media_source_web.dart").read_text(encoding="utf-8")
        self.assertIn("web.Blob(", web_helper)
        self.assertIn("web.URL.createObjectURL(blob)", web_helper)
        self.assertIn("web.URL.revokeObjectURL(value)", web_helper)
        self.assertIn("class MediaObjectUrlBridge", web_helper)
        self.assertIn("static String create(", web_helper)
        self.assertIn("static void revoke(", web_helper)
        self.assertIn("browser_media.MediaObjectUrlBridge.create(", SOURCE)
        self.assertIn("browser_media.MediaObjectUrlBridge.revoke(", SOURCE)
        stub = (ROOT / "lib/web_media_source_stub.dart").read_text(encoding="utf-8")
        self.assertIn("class MediaObjectUrlBridge", stub)
        self.assertIn("static String create(", stub)
        self.assertIn("static void revoke(", stub)

    def test_web_picker_imports_bytes_and_persists_browser_media(self) -> None:
        picker_start = SOURCE.index("Future<void> _pickFiles()")
        picker_end = SOURCE.index("Future<void> _addUrl()", picker_start)
        picker = SOURCE[picker_start:picker_end]
        self.assertIn("FilePicker.pickFiles(type: FileType.any)", picker)
        self.assertNotIn("withData:", picker)
        self.assertNotIn("withReadStream:", picker)
        self.assertNotRegex(SOURCE, r"\bwithData\s*:")
        self.assertNotRegex(SOURCE, r"\bwithReadStream\s*:")
        import_start = SOURCE.index("Future<int> addPickedFiles")
        import_end = SOURCE.index("\n  Future<", import_start + 10)
        importer = SOURCE[import_start:import_end]
        self.assertIn("file.readAsBytes()", importer)
        self.assertIn("file.readAsByteStream()", SOURCE)
        self.assertIn("file.lengthSync() ?? await file.length() ?? 0", importer)
        self.assertIn("_collectionBox.put(pendingBrowserStorageKey, browserBytes)", importer)
        self.assertIn("source = '$_webMediaScheme://$entryId'", importer)
        self.assertIn("pendingBrowserStorageKey = null", importer)
        self.assertIn("_collectionBox.delete(pendingBrowserStorageKey)", importer)
        self.assertIn("_maxBrowserMediaBytes = 256 * 1024 * 1024", SOURCE)

    def test_playback_never_passes_empty_or_native_paths_to_browser_video(self) -> None:
        start = SOURCE.index("Future<String> _resolveBrowserPlaybackSource")
        end = SOURCE.index("Future<void> _releaseBrowserObjectUrl", start)
        resolver = SOURCE[start:end]
        self.assertIn("if (source.isEmpty)", resolver)
        self.assertIn("scheme == 'blob'", resolver)
        self.assertIn("scheme == 'https'", resolver)
        self.assertIn("scheme == _webMediaScheme", resolver)
        self.assertIn("throw UnsupportedError(", resolver)
        play_start = SOURCE.index("Future<void> playAt(")
        play_end = SOURCE.index("Future<void> togglePlayback", play_start)
        play = SOURCE[play_start:play_end]
        self.assertIn("if (kIsWeb)", play)
        self.assertIn("_resolveBrowserPlaybackSource(item)", play)
        self.assertIn("await _releaseBrowserObjectUrl(item.id)", play)
        self.assertIn("if (browserSource.trim().isEmpty)", play)
        self.assertIn("playable = Media(browserSource)", play)
        self.assertIn("if (nativeSource.isEmpty)", play)
        self.assertIn("_openedMediaId = item.id", play)
        self.assertIn("requestToken != _playbackRequestToken", play)

    def test_persistent_browser_media_is_read_after_reload_and_orphans_are_pruned(self) -> None:
        self.assertIn("Future<void> _pruneOrphanedBrowserMedia()", SOURCE)
        self.assertIn("await _pruneOrphanedBrowserMedia()", SOURCE)
        self.assertIn("_collectionBox.keys", SOURCE)
        self.assertIn("web.media.${entry.id}", SOURCE)
        self.assertIn("storedBytes.length > maxBytes", SOURCE)
        image_start = SOURCE.index("class _PlayerImageState")
        image_end = SOURCE.index("class _", image_start + 10)
        image = SOURCE[image_start:image_end]
        self.assertIn("isStoredBrowserMedia", image)
        self.assertIn("readEntryBytes(entry", image)

    def test_one_video_surface_and_main_player_navigation_are_kept_alive(self) -> None:
        self.assertEqual(SOURCE.count("controller: c.videoController"), 1)
        main_shell_start = SOURCE.index("class _MainShellState")
        main_shell_end = SOURCE.index("class SurfaceMaterialScope", main_shell_start)
        shell = SOURCE[main_shell_start:main_shell_end]
        self.assertIn("onPlayerRequested", shell)
        self.assertIn("navigate(2)", shell)
        self.assertIn("child: IndexedStack(", shell)
        self.assertIn("fit: StackFit.expand", shell)
        self.assertIn("onPlayerRequested?.call()", SOURCE)
        self.assertIn("isCurrentMediaOpened", SOURCE)
        self.assertIn("_VideoOpeningStage(controller: c, entry: current)", SOURCE)
        self.assertIn("class _VideoOpeningStage", SOURCE)
        self.assertIn("Positioned(", shell)
        self.assertIn("left: 0", shell)
        self.assertIn("right: 0", shell)
        self.assertIn("bottom: isWide ? 36 : (width < 600 ? 98 : 82)", shell)
        self.assertIn("Center(", shell)

    def test_shared_player_uses_one_cross_platform_pitch_free_rate_path(self) -> None:
        self.assertIn("pitch: false", SOURCE)
        self.assertIn("bool get supportsPitch => false", SOURCE)
        play_start = SOURCE.index("Future<void> playAt(")
        play_end = SOURCE.index("Future<void> closeCurrentMedia", play_start)
        play_method = SOURCE[play_start:play_end]
        self.assertIn("await _applyPlaybackRate(speed, persist: false)", play_method)
        self.assertNotIn("player.setPitch(", play_method)
        self.assertNotIn("if (!kIsWeb)", play_method)
    def test_empty_src_is_not_silently_classified_as_a_source_switch(self) -> None:
        start = SOURCE.index('bool _isExpectedSourceSwitchError(String message)')
        end = SOURCE.index('bool _isAutoplayPolicyError', start)
        source_filter = SOURCE[start:end]
        self.assertIn("if (value.contains('empty src')", source_filter)
        self.assertIn('return false', source_filter)
        self.assertIn("value.contains('play() request was interrupted')", source_filter)
        self.assertIn("value.contains('new load request')", source_filter)
        self.assertNotIn('_ignoreSourceSwitchErrorsUntil', source_filter)
        self.assertNotIn('_beginSourceSwitchGrace', SOURCE)

    def test_expected_source_switch_error_is_specific_and_not_time_limited(self) -> None:
        start = SOURCE.index('bool _isExpectedSourceSwitchError(String message)')
        end = SOURCE.index('bool _isAutoplayPolicyError', start)
        source_filter = SOURCE[start:end]
        self.assertIn('final interruptedByNewLoad', source_filter)
        self.assertNotIn('abortedDuringLoad', source_filter)
        self.assertIn('return interruptedByNewLoad', source_filter)
        self.assertNotRegex(source_filter, r'DateTime|Duration\.seconds|Timer')

    def test_image_decode_failure_falls_back_once_and_has_retry(self) -> None:
        start = SOURCE.index('class _PlayerImageState')
        end = SOURCE.index('class _AudioVisual', start)
        image = SOURCE[start:end]
        self.assertIn('bool _decodeErrorHandled = false', image)
        self.assertIn('if (!mounted || _decodeErrorHandled) return', image)
        self.assertIn('bool _thumbnailFallbackUsed = false', image)
        self.assertIn('_thumbnailFallbackUsed = true', image)
        self.assertIn('_decodeErrorHandled = true', image)
        self.assertIn('void _retry()', image)
        self.assertIn('_decodeErrorHandled = false', image)
        self.assertIn('void _handleImageDecodeError(Object error)', image)

    def test_play_and_pause_button_state_updates_before_backend_future_completes(self) -> None:
        start = SOURCE.index('Future<void> togglePlayback()')
        end = SOURCE.index('Future<void> pausePrimaryForMultiView()', start)
        toggle = SOURCE[start:end]
        self.assertIn('final playCommand = player.play()', toggle)
        self.assertIn('isPlaying = true', toggle)
        self.assertIn('final pauseCommand = player.pause()', toggle)
        self.assertIn('isPlaying = false', toggle)
        self.assertIn('notifyListeners()', toggle)

    def test_multi_view_video_panes_own_independent_players_and_browser_urls(self) -> None:
        self.assertIn("class _IndependentVideoPaneState", SOURCE)
        self.assertIn("_player = Player(", SOURCE)
        self.assertIn("_videoController = VideoController(\n      _player,", SOURCE)
        self.assertIn("enableHardwareAcceleration: true", SOURCE)
        self.assertIn("createIndependentPlaybackMedia(", SOURCE)
        self.assertIn("releaseIndependentPlaybackSource(ownerKey)", SOURCE)
        self.assertIn("_player.setVolume(widget.audioFocused ? 75 : 0)", SOURCE)
        self.assertIn("static const int _maxPanes = 4", SOURCE)
    def test_player_close_minimize_restore_and_auto_reveal_navigation(self) -> None:
        self.assertIn("Future<void> closeCurrentMedia()", SOURCE)
        self.assertIn("void minimizePlayer()", SOURCE)
        self.assertIn("void restorePlayer()", SOURCE)
        self.assertIn("c.onPlayerMinimized = _returnToLastNonPlayerPage", SOURCE)
        self.assertIn("start: _revealPlayerNavigation ? 0 : -62", SOURCE)
        self.assertIn("bool get autoHidePlayerSidebar => true", SOURCE)
        self.assertNotIn("agp.autoHidePlayerSidebar", SOURCE)
        self.assertNotIn("onChanged: c.setAutoHidePlayerSidebar", SOURCE)
        self.assertNotIn("setAutoHidePlayerSidebar", SOURCE)

    def test_web_dependency_is_direct_and_release_identity_is_unchanged(self) -> None:
        self.assertRegex(PUBSPEC, r"(?m)^version:\s*1\.0\.0\+1$")
        self.assertRegex(PUBSPEC, r"(?m)^  web:\s*\^1\.1\.1$")
        if not LOCK_PATH.is_file():
            self.skipTest("pubspec.lock is resolved locally with flutter pub get")
        match = re.search(r"(?ms)^  web:\n(.*?)(?=^  [A-Za-z0-9_]+:\n|\Z)", LOCK)
        self.assertIsNotNone(match)
        self.assertIn('dependency: "direct main"', match.group(1))
        self.assertIn('version: "1.1.2"', match.group(1))

    def test_existing_session_enters_player_and_shell_fills_the_viewport(self) -> None:
        shell_start = SOURCE.index('class _MainShellState')
        shell_end = SOURCE.index('class SurfaceMaterialScope', shell_start)
        shell = SOURCE[shell_start:shell_end]
        self.assertIn('selectedIndex = c.currentItem == null ? 0 : 2', shell)
        self.assertIn('Positioned.fill(\n            child: Scaffold(', shell)
        self.assertIn('fit: StackFit.expand', shell)
        self.assertIn('Icons.open_in_full_rounded', SOURCE)
        self.assertIn("tooltip: c.t('بازگردانی پنجرهٔ پخش', 'Restore player')", SOURCE)

    def test_multi_view_player_commands_are_serialized_and_disposed(self) -> None:
        pane_start = SOURCE.index('class _IndependentVideoPaneState')
        pane_end = SOURCE.index('class _VideoOpeningStage', pane_start)
        pane = SOURCE[pane_start:pane_end]
        self.assertIn('Future<void> _commandChain = Future<void>.value()', pane)
        self.assertIn('_commandChain.then((_) => _openEntryRequest(token))', pane)
        self.assertIn('await _player.stop()', pane)
        self.assertIn('_player.dispose().then<void>', pane)
        self.assertIn('onError: (Object error, StackTrace stackTrace)', pane)
        self.assertIn('releaseIndependentPlaybackSource(ownerKey)', pane)
        self.assertIn('await _player.setVolume(widget.audioFocused ? 75 : 0)', pane)

    def test_multi_view_is_documented_as_in_app_not_native_os_windows(self) -> None:
        for path, phrase in [
            ('README.md', 'not a promise of separate native desktop windows'),
            ('README.fa.md', 'پنجره‌های مستقل سیستم‌عامل نیست'),
            ('UI_UX_GUIDE.md', 'not a native multi-window feature'),
            ('MEDIA_EDITING_GUIDE.md', 'rather than separate operating-system windows'),
            ('MEDIA_EDITING_GUIDE_FA.md', 'نه پنجره‌های مستقل سیستم‌عامل'),
        ]:
            self.assertIn(phrase, (ROOT / path).read_text(encoding='utf-8'))

    def test_escape_key_restores_image_viewport_zoom(self) -> None:
        start = SOURCE.index("KeyEventResult _handlePlayerKey(")
        end = SOURCE.index("List<double> _videoColorMatrix", start)
        handler = SOURCE[start:end]
        self.assertIn("kind == MediaKind.image && key == LogicalKeyboardKey.escape", handler)
        self.assertIn("c.resetImageTransform()", handler)
        self.assertIn("Reset zoom", SOURCE)

    def test_docs_explain_browser_codec_and_storage_boundaries(self) -> None:
        for path, phrase in [
            ("README.md", "Browser media storage and playback"),
            ("README.fa.md", "ذخیره‌سازی و پخش رسانه در مرورگر"),
            ("MEDIA_EDITING_GUIDE.md", "Web playback source handling"),
            ("MEDIA_EDITING_GUIDE_FA.md", "مدیریت منبع پخش در Web"),
            ("SUPPORTED_FORMATS.md", "Browser-specific playback"),
            ("COMPATIBILITY_FA.md", "محدودیت‌های اختصاصی مرورگر"),
        ]:
            self.assertIn(phrase, (ROOT / path).read_text(encoding="utf-8"))


if __name__ == "__main__":
    unittest.main()

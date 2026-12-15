"""Regression contracts for page-scoped preview work and Player-only navigation."""
from __future__ import annotations

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "lib/AmitarGalleryPlayer.dart").read_text(encoding="utf-8")


class PageScopedLazyPreprocessingTests(unittest.TestCase):
    def test_inactive_indexed_stack_pages_have_no_work_session(self) -> None:
        shell = SOURCE.split("class _MainShellState", 1)[1].split(
            "class _AmbientBackground", 1
        )[0]
        self.assertIn("_activePageWorkSession.cancel()", shell)
        self.assertIn("_activePageWorkSession = _PageWorkSession()", shell)
        self.assertIn("session: index == selectedIndex", shell)
        self.assertIn("? _activePageWorkSession", shell)
        self.assertIn(": null", shell)
        self.assertIn("TickerMode(", shell)
        self.assertIn("ExcludeFocus(", shell)

    def test_thumbnail_jobs_start_only_after_active_page_session_is_resolved(self) -> None:
        thumbnail = SOURCE.split("class _ThumbnailState", 1)[1].split(
            "class _KindBadge", 1
        )[0]
        self.assertIn("void initState()", thumbnail)
        init_state = thumbnail.split("void initState()", 1)[1].split(
            "void didChangeDependencies()", 1
        )[0]
        self.assertNotIn("_startPageWork()", init_state)
        deps = thumbnail.split("void didChangeDependencies()", 1)[1].split(
            "void didUpdateWidget", 1
        )[0]
        self.assertIn("_PageActivityScope.sessionOf(context)", deps)
        self.assertIn("nextSession?.isActive == true", deps)
        self.assertIn("if (nextSession?.isActive == true) _startPageWork()", deps)
        self.assertIn("isCancelled: () => !session.isActive", thumbnail)
        self.assertIn("controller.cacheGeneratedPreview(entry", thumbnail)

    def test_full_resolution_image_and_audio_artwork_are_page_scoped(self) -> None:
        image = SOURCE.split("class _PlayerImageState", 1)[1].split(
            "class _PlayerImage", 1
        )[0]
        self.assertIn("_PageActivityScope.sessionOf(context)", image)
        self.assertIn("_pageSession?.isActive == true", image)
        self.assertIn("_loadRequestToken++", image)
        audio = SOURCE.split("class _AudioVisualState", 1)[1].split(
            "class _AudioWaveform", 1
        )[0]
        self.assertIn("_PageActivityScope.sessionOf(context)", audio)
        self.assertIn("session?.isActive != true", audio)
        self.assertIn("requestToken != _artworkRequestToken", audio)

    def test_initial_library_scan_is_metadata_only_and_does_not_create_thumbnails(self) -> None:
        scan = SOURCE.split("Future<void> scanDeviceLibrary", 1)[1].split(
            "String _scanRootKey", 1
        )[0]
        folder = SOURCE.split("Future<void> _scanFolderPath", 1)[1].split(
            "Future<void> deleteSystemAsset", 1
        )[0]
        self.assertNotIn("thumbnailData", scan)
        self.assertNotIn("_decodeScannedImage", scan)
        self.assertNotIn("thumbnailData", folder)
        self.assertNotIn("_decodeScannedImage", folder)
        self.assertIn("waitUntilLowPriorityWindow", scan)
        self.assertIn("waitUntilLowPriorityWindow", folder)

    def test_preview_future_registry_keeps_only_inflight_jobs(self) -> None:
        thumbnail = SOURCE.split("class _ThumbnailState", 1)[1].split(
            "class _KindBadge", 1
        )[0]
        self.assertIn("_removeCompletedJob", thumbnail)
        cleanup = thumbnail.split("void _removeCompletedJob", 1)[1].split(
            "static const int _maxLocalSvgBytes", 1
        )[0]
        self.assertIn("jobs.remove(key)", cleanup)
        self.assertIn("identical(jobs[key], job)", cleanup)
        self.assertNotIn("bytes == null", cleanup)
        self.assertNotIn("_trimJobs", thumbnail)
        self.assertNotIn("_allowRetryWhenMissing", thumbnail)

    def test_all_queued_preview_preprocessing_yields_to_active_video(self) -> None:
        queue = SOURCE.split("class _ThumbnailWorkQueue", 1)[1].split(
            "class _Thumbnail extends", 1
        )[0]
        self.assertIn("if (kIsWeb) return 1", queue)
        self.assertIn("return 2", queue)
        self.assertIn("return 3", queue)
        self.assertIn("if (_applicationInBackground || _bufferingPriority ||\n        _videoPlaybackPriority || _audioPlaybackPriority) {", queue)
        self.assertIn("      return false;\n    }", queue)
        background_gate = queue.split("if (background)", 1)[1].split("if (priority", 1)[0]
        self.assertIn("_active == 0", background_gate)
        self.assertIn("!item.background", background_gate)
        self.assertIn("_activeDecoderHeavy == 0", queue)
        self.assertIn("_audioPlaybackOwners.isNotEmpty", queue)
        self.assertIn("setAudioPlaybackPriority(this, false)", SOURCE)
        self.assertIn("candidate.priority == _PreviewWorkPriority.lightweightImage", queue)
        self.assertIn("_wakePriorityWaiters", queue)
        self.assertIn("await gate.future", queue)
        self.assertNotIn("_activeLightweight", queue)
        self.assertNotIn("allowDuringVideoPlayback", queue)
        self.assertNotIn("isPreprocessingPaused", queue)


    def test_preprocessing_is_limited_to_active_viewport_widgets(self) -> None:
        self.assertNotIn("_PagePreviewWarmup", SOURCE)
        self.assertNotIn("preloadOnly", SOURCE)
        self.assertNotIn("backgroundBatchSize", SOURCE)
        grid = SOURCE.split("      switch (mode) {", 1)[1].split("class _MediaListTile", 1)[0]
        self.assertEqual(grid.count("scrollCacheExtent: ScrollCacheExtent.pixels(0)"), 4)
        self.assertIn("CustomScrollView(", grid)
        self.assertIn("SliverPadding(", grid)
        self.assertIn("SliverMasonryGrid.count(", grid)
        self.assertIn("childCount: entries.length", grid)
        self.assertNotIn("cacheExtent:", grid)
        self.assertIn("_startVideoThumbnail()", SOURCE)
        self.assertIn("_startAudioArtwork()", SOURCE)
        self.assertIn("_PageActivityScope.sessionOf(context)", SOURCE)

    def test_audio_artwork_has_web_and_native_bounded_fallbacks(self) -> None:
        thumbnail = SOURCE.split("void _startAudioArtwork()", 1)[1].split("@override", 1)[0]
        self.assertIn("if (kIsWeb)", thumbnail)
        self.assertIn("_webMediaScheme", thumbnail)
        self.assertIn("_extractEmbeddedAudioArtwork(raw, entry.extension)", thumbnail)
        self.assertIn("readEmbeddedMetadata(entry)", thumbnail)
        self.assertIn("maxBytes: 32 * 1024 * 1024", thumbnail)
        player = SOURCE.split("Future<void> _loadEmbeddedArtwork() async {", 1)[1].split(
            "@override\n  Widget build(BuildContext context)", 1
        )[0]
        self.assertIn("if (kIsWeb)", player)
        self.assertIn("cachedArtwork?.isNotEmpty", player)
        self.assertIn("_extractEmbeddedAudioArtwork(raw, entry.extension)", player)

    def test_audio_preprocessing_handles_id3v22_picture_description_and_frame_boundary(self) -> None:
        parser = SOURCE.split("Uint8List? _extractEmbeddedAudioArtwork", 1)[1].split("enum _PreviewWorkPriority", 1)[0]
        pic = parser.split("if (version == 2)", 1)[1].split("} else {", 1)[0]
        self.assertIn("final frameEnd = bodyStart + frameSize", pic)
        self.assertIn("encoding == 1 || encoding == 2", pic)
        self.assertIn("dataStart < frameEnd", parser)
        self.assertIn("Uint8List.sublistView(bytes, dataStart, frameEnd)", parser)

    def test_inactive_indexed_stack_builds_do_not_decode_images_or_artwork(self) -> None:
        thumbnail = SOURCE.split("class _ThumbnailState", 1)[1].split(
            "class _KindBadge", 1
        )[0]
        build = thumbnail.split("Widget build(BuildContext context)", 1)[1]
        self.assertLess(build.index("_pageSession?.isActive != true"), build.index("cachedBytes"))
        self.assertIn("Image.file(", thumbnail)
        self.assertIn("cacheWidth: _thumbnailWidth", thumbnail)
        image = SOURCE.split("class _PlayerImageState", 1)[1].split(
            "class _PlayerImage", 1
        )[0]
        image_build = image.split("Widget build(BuildContext context)", 1)[1]
        self.assertLess(image_build.index("_pageSession?.isActive != true"), image_build.index("final bytes ="))
        audio = SOURCE.split("class _AudioVisualState", 1)[1].split(
            "class _AudioWaveform", 1
        )[0]
        audio_build = audio.split("Widget build(BuildContext context)", 1)[1]
        self.assertLess(audio_build.index("_pageSession?.isActive != true"), audio_build.index("final artwork ="))

    def test_independent_video_claims_priority_while_opening(self) -> None:
        pane = SOURCE.split("class _IndependentVideoPaneState", 1)[1].split(
            "class _IndependentAudioPane", 1
        )[0]
        self.assertIn("_openingPriorityActive = true", pane)
        self.assertIn("_ThumbnailWorkQueue.setVideoPlaybackPriority(this, true)", pane)
        self.assertIn("playing || _buffering || _openingPriorityActive", pane)
        self.assertIn("if (mounted && token == _requestToken)", pane)
        self.assertIn("_openingPriorityActive = false", pane)
        self.assertIn("_ThumbnailWorkQueue.setVideoBufferingPriority(this, false)", pane)

    def test_player_shell_navigation_compacts_only_player_destination(self) -> None:
        bottom = SOURCE.split("Widget? _buildBottomBar", 1)[1].split(
            "bool _handleGalleryScroll", 1
        )[0]
        shell = SOURCE.split("Widget build(BuildContext context)", 1)[-1]
        self.assertIn("selectedIndex == 2 && c.autoHidePlayerSidebar && !_playerFullscreen", bottom)
        self.assertIn("return SafeArea(top: false, child: navigation)", bottom)
        self.assertIn("height: visible ? navHeight : 9", bottom)
        self.assertIn("navHeight = compactLandscape ? 42.0 : 52.0", bottom)
        self.assertIn("height: compactLandscape ? 42 : (compact ? 50", SOURCE)
        self.assertIn("Duration(seconds: compact ? 7 : 5)", SOURCE)
        self.assertIn("hidePlayerRail =", shell)
        self.assertIn("start: _revealPlayerNavigation ? 0 : -62", shell)
        self.assertIn("width: 62", shell)
        self.assertIn("selectedIndex == 2 && !playerFullscreen && c.autoHidePlayerSidebar", shell)
        self.assertIn("bool get autoHidePlayerSidebar => true", SOURCE)
        self.assertNotIn("setAutoHidePlayerSidebar", SOURCE)

    def test_about_repository_link_is_slightly_smaller_without_shrinking_section_title(self) -> None:
        repository_link = "github.com/AmitarSAME122/Amitar-Gallery-Player"
        about_link_text = SOURCE.rfind(repository_link)
        self.assertGreater(about_link_text, 0)
        about = SOURCE[about_link_text:about_link_text + 900]
        self.assertIn("fontSize: 9.5", about)
        self.assertIn("height: 1.12", about)
        self.assertIn("مخزن پروژه", SOURCE)

    def test_documentation_explains_page_scope_platform_workers_and_reference_boundaries(self) -> None:
        fa = (ROOT / "PERFORMANCE_GUIDE_FA.md").read_text(encoding="utf-8")
        en = (ROOT / "PERFORMANCE_GUIDE.md").read_text(encoding="utf-8")
        scan_fa = (ROOT / "MEDIA_LIBRARY_SCAN_GUIDE_FA.md").read_text(encoding="utf-8")
        player_fa = (ROOT / "PLAYER_ZOOM_AND_INPUT_GUIDE_FA.md").read_text(encoding="utf-8")
        self.assertIn("session قبلی را لغو می‌کند", fa)
        self.assertIn("Web یک worker، Android/iOS دو worker", fa)
        self.assertIn("۵۲ واحد", fa)
        self.assertIn("Shell navigation has its own timer and is auto-hidden only on the Player destination", en)
        self.assertIn("metadata-only", en)
        self.assertIn("session token", scan_fa)
        self.assertIn("راهنمای رسمی Samsung Galaxy", player_fa)
        self.assertIn("KMPlayer", player_fa)


if __name__ == "__main__":
    unittest.main()

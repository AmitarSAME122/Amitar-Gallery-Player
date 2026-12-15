#!/usr/bin/env python3
"""Regression tests for analyzer errors reported in the December 2026 build."""
from __future__ import annotations

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "lib/AmitarGalleryPlayer.dart"
LOCALIZATION_TEST = ROOT / "test/material_localizations_test.dart"
WEB_STUB = ROOT / "lib/web_media_source_stub.dart"


class AnalyzerRegressionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.source = SOURCE.read_text(encoding="utf-8")
        cls.localization_test = LOCALIZATION_TEST.read_text(encoding="utf-8")
        cls.web_stub = WEB_STUB.read_text(encoding="utf-8")

    def test_localization_test_uses_namespaced_flutter_widget_type(self) -> None:
        self.assertIn("import 'package:flutter/widgets.dart' as widgets;", self.localization_test)
        self.assertIn("widgets.Widget _modernAppWithLegacyBridge", self.localization_test)
        self.assertIn("required widgets.Widget home", self.localization_test)
        self.assertNotRegex(self.localization_test, r"(?m)^Widget _modernAppWithLegacyBridge")

    def test_mini_player_dock_has_one_balanced_widget_close(self) -> None:
        dock = self.source.split("class _MiniPlayerDock", 1)[1].split(
            "class _TopHeader", 1
        )[0]
        self.assertRegex(dock, r"(?m)^\s*\],\s*\n^\s*\),\s*\n^\s*\);\s*$")
        self.assertNotRegex(
            dock,
            r"(?m)^\s*\),\s*\n^\s*\),\s*\n^\s*\);\s*$",
        )

    def test_conditional_web_media_stub_uses_shared_class_api(self) -> None:
        self.assertIn("class MediaObjectUrlBridge", self.web_stub)
        self.assertIn("static String create(", self.web_stub)
        self.assertIn("static void revoke(", self.web_stub)
        self.assertNotIn("String createMediaObjectUrl(", self.web_stub)
        self.assertNotIn("void revokeMediaObjectUrl(", self.web_stub)
        self.assertIn("browser_media.MediaObjectUrlBridge.create(", self.source)
        self.assertIn("browser_media.MediaObjectUrlBridge.revoke(", self.source)

    def test_localization_test_has_no_duplicate_deprecation_ignore(self) -> None:
        self.assertIn("// ignore_for_file: deprecated_member_use", self.localization_test)
        self.assertNotIn("// ignore: deprecated_member_use", self.localization_test)

    def test_previous_image_navigation_guards_nullable_current_item(self) -> None:
        body = self.source.split("Future<void> previous() async {", 1)[1].split(
            "Future<void> next() async {", 1
        )[0]
        self.assertRegex(body, r"final current = currentItem;\s*if \(current == null\) return;")
        self.assertIn("entry.id == current.id", body)

    def test_player_information_widgets_are_top_level_declarations(self) -> None:
        self.assertRegex(self.source, r"(?m)^class _PlayerPill extends StatelessWidget")
        self.assertRegex(self.source, r"(?m)^class _PlayerControls extends StatelessWidget")
        self.assertIn("_PlayerControls(controller: c, onClose:", self.source)
        self.assertIn("_PlayerPill(", self.source)

    def test_multi_view_panes_accept_widget_keys(self) -> None:
        image = self.source.split("class _IndependentImagePane extends StatefulWidget", 1)[1].split(
            "class _IndependentImagePaneState", 1
        )[0]
        video = self.source.split("class _IndependentVideoPane extends StatefulWidget", 1)[1].split(
            "class _IndependentVideoPaneState", 1
        )[0]
        self.assertIn("super.key", image)
        self.assertIn("super.key", video)

    def test_image_loader_uses_assignable_buffer_and_preserves_thumbnail_warning(self) -> None:
        body = self.source.split("Future<void> _loadOriginal() async {", 1)[1].split(
            "Future<void> _retryLoad() async {", 1
        )[0]
        self.assertIn("late Uint8List data;", body)
        self.assertIn("String? loadWarning;", body)
        self.assertIn("_loadError = loadWarning;", body)
        self.assertNotIn("final Uint8List data;", body)

    def test_floating_audio_controls_declares_safe_media_kind_before_policy_use(self) -> None:
        body = self.source.split("class _FloatingAudioControls", 1)[1].split(
            "class _OverlayActionButton", 1
        )[0]
        self.assertRegex(
            body,
            r"final entry = c\.currentItem;\s*final kind = entry\?\.kind \?\? MediaKind\.unknown;",
        )
        self.assertIn(
            "MediaControlPolicy.supports(kind, MediaControlAction.audioPitch)",
            body,
        )

    def test_windows_path_examples_are_valid_dart_string_escapes(self) -> None:
        self.assertIn("C:\\\\ یا D:\\\\", self.source)

    def test_media_list_tile_uses_its_controller_field_not_an_undefined_local(self) -> None:
        tile = self.source.split("class _MediaListTile extends StatelessWidget", 1)[1].split(
            "Future<Uint8List?> _generateVideoThumbnail", 1
        )[0]
        self.assertIn("required this.controller", tile)
        self.assertIn("_Thumbnail(entry: entry, controller: controller, fit: BoxFit.cover)", tile)
        self.assertNotRegex(tile, r"\bcontroller:\s*c\b")


    def test_pointer_input_types_are_imported_from_flutter_gestures(self) -> None:
        self.assertIn("import 'package:flutter/gestures.dart';", self.source)
        for symbol in (
            "PointerDeviceKind",
            "kPrimaryButton",
            "PointerDownEvent",
            "PointerMoveEvent",
            "PointerUpEvent",
            "PointerCancelEvent",
            "PointerSignalEvent",
            "PointerScrollEvent",
        ):
            self.assertIn(symbol, self.source)

    def test_reported_if_style_warnings_use_explicit_blocks(self) -> None:
        media_session_guard = self.source.split(
            "Future<void> bindSystemMediaSession(", 1
        )[1].split("_systemMediaSessionPlayer = sourcePlayer;", 1)[0]
        self.assertRegex(media_session_guard, r"\) \{\s*return;\s*\}")
        video_pointer_guard = self.source.split(
            "if (_activePointers.length != 1", 1
        )[1].split("final previous = _singlePointerLast!;", 1)[0]
        self.assertRegex(video_pointer_guard, r"\) \{\s*return;\s*\}")
        service = (ROOT / "lib/services/media_session_coordinator.dart").read_text(encoding="utf-8")
        guarded_updates = service.split("await _enqueuePlatformUpdate", 1)[1]
        self.assertGreaterEqual(guarded_updates.count("!identical(_player, player)) {\n        return;\n      }") , 2)


# New diagnostics reported against the 2026-12-12 app-lock/audio-scan snapshot.
class December12AnalyzerRegressionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.source = SOURCE.read_text(encoding="utf-8")
        cls.lock_service = (ROOT / "lib/security/app_lock_service.dart").read_text(encoding="utf-8")

    def test_mobile_header_collection_closes_before_else_branch(self) -> None:
        header = self.source.split("class _TopHeader", 1)[1].split("class _FeedbackStrip", 1)[0]
        self.assertIn("menuItem('queue'", header)
        self.assertIn("itemBuilder: (_) => [", header)
        self.assertIn("menuItem('albums'", header)
        self.assertIn("menuItem('settings'", header)
        self.assertIn("if (c.supportsFolderScanning)", header)
        self.assertNotIn("\n          else ...[", header)

    def test_device_asset_modified_timestamp_is_non_nullable(self) -> None:
        scan = self.source.split("Future<void> scanDeviceLibrary", 1)[1].split(
            "bool get supportsFolderScanning", 1
        )[0]
        self.assertIn("final modifiedAt = asset.modifiedDateTime;", scan)
        self.assertNotIn("asset.modifiedDateTime ??", scan)

    def test_browser_object_url_bridge_non_nullable_result_is_checked_only_by_scheme(self) -> None:
        body = self.source.split("Future<String> _resolveBrowserPlaybackSource", 1)[1].split(
            "/// Builds a media source for a secondary compare pane", 1
        )[0]
        self.assertIn("browser_media.MediaObjectUrlBridge.create(", body)
        self.assertIn("if (objectUrl.trim().isEmpty || !objectUrl.startsWith('blob:'))", body)
        self.assertNotIn("objectUrl == null", body)
        thumbnail = self.source.split("Future<Uint8List?> _generateVideoThumbnail", 1)[1].split(
            "class _ThumbnailQueueWaiter", 1
        )[0]
        self.assertIn("if (cancelled()) return null;", thumbnail)
        self.assertIn("if (kIsWeb)", thumbnail)
        self.assertIn("scheme != 'http' && scheme != 'https'", thumbnail)
        self.assertIn("temporaryObjectUrl != null", thumbnail)
        self.assertIn("MediaObjectUrlBridge.create", thumbnail)
        self.assertIn("MediaObjectUrlBridge.revoke", thumbnail)
        self.assertIn("maxBytes: _maxScopedPlaybackBytes", thumbnail)

    def test_legacy_secure_storage_method_is_narrowed_after_validation(self) -> None:
        legacy = self.lock_service.split("final method = await _storage.read(key: _methodKey);", 1)[1]
        self.assertIn("if (!methodIsSupported || salt == null || verifier == null)", legacy)
        self.assertIn("'method': method as String,", legacy)
        self.assertNotIn("'method': method,", legacy)

    def test_app_lock_dialog_checks_context_after_each_async_gap(self) -> None:
        body = self.source.split("Future<void> _configureAppLock", 1)[1].split(
            "Future<void> _removeAppLock", 1
        )[0]
        self.assertIn("if (current == null || !context.mounted) return;", body)
        self.assertIn("final verified = await c.verifyAppLock(current);", body)
        self.assertIn("if (!verified || !context.mounted) return;", body)
        self.assertIn("if (!context.mounted) return;", body)

    def test_unused_private_accordion_helper_is_removed(self) -> None:
        self.assertNotIn("_AlbumGroupAccordion", self.source)

    def test_ignored_async_error_parameters_use_single_wildcards(self) -> None:
        self.assertNotIn("StackTrace __", self.source)
        self.assertIn("onError: (Object _, StackTrace _) {}", self.source)


class December12LatestBuildDiagnosticsTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.source = SOURCE.read_text(encoding="utf-8")

    def test_linux_scoped_folder_stream_expands_paths_into_filesystem_entities(self) -> None:
        folder = self.source.split("Future<void> _scanFolderPath", 1)[1].split(
            "Future<void> deleteSystemAsset", 1
        )[0]
        self.assertIn("Stream<uio.FileSystemEntity> requestedPathEntities() async*", folder)
        self.assertIn("for (final path in minimalRequestedPaths)", folder)
        self.assertIn("yield* entitiesForPath(path)", folder)
        self.assertIn(": requestedPathEntities();", folder)
        self.assertNotIn("fromIterable(minimalRequestedPaths)", folder)

    def test_player_controls_use_runtime_dependent_shapes_without_const(self) -> None:
        controls = self.source.split("class _PlayerControls", 1)[1].split(
            "class _PlayerPill", 1
        )[0]
        self.assertIn("thumbShape: RoundSliderThumbShape(", controls)
        self.assertIn("overlayShape: RoundSliderOverlayShape(", controls)
        self.assertIn("SizedBox(height: dense ? 1 : 3)", controls)
        self.assertNotIn("const RoundSliderThumbShape(", controls)
        self.assertNotIn("const RoundSliderOverlayShape(", controls)
        self.assertNotIn("const SizedBox(height: dense ? 1 : 3)", controls)

    def test_speed_menu_has_unique_named_arguments(self) -> None:
        controls = self.source.split("class _PlayerControls", 1)[1].split(
            "class _PlayerPill", 1
        )[0]
        speed_marker = controls.index("initialValue: c.speed")
        speed_start = controls.rfind("PopupMenuButton<double>(", 0, speed_marker)
        speed_end = controls.index("itemBuilder: (context) => [", speed_start)
        speed_menu = controls[speed_start:speed_end]
        self.assertEqual(speed_menu.count("padding:"), 1)
        self.assertEqual(speed_menu.count("iconSize:"), 1)

    def test_landscape_header_scroll_direction_is_explicitly_imported(self) -> None:
        self.assertIn("import 'package:flutter/rendering.dart' show ScrollDirection;", self.source)
        self.assertIn('notification.direction == ScrollDirection.reverse', self.source)
        self.assertIn('notification.direction == ScrollDirection.forward', self.source)

    def test_reported_unused_and_style_diagnostics_are_fixed(self) -> None:
        self.assertNotIn("var processed = 0;", self.source)
        self.assertNotIn("processed++;", self.source)
        self.assertIn("void onDeviceLibraryChange(MethodCall call)", self.source)
        self.assertNotIn("final callback = (MethodCall call)", self.source)
        self.assertIn("?changedPath,", self.source)
        self.assertNotIn("if (!_isFullscreen && current != null)", self.source)
        self.assertIn("if (!_isFullscreen)\n                                PositionedDirectional(", self.source)
        linux_watcher = self.source.split("void _watchLinuxDirectory", 1)[1].split(
            "Future<void> _removeLinuxDirectoryWatchersUnder", 1
        )[0]
        self.assertIn(")) {\n      return;\n    }", linux_watcher)

    def test_stream_thumbnail_030_uses_typed_source_for_all_platform_inputs(self) -> None:
        body = self.source.split("Future<Uint8List?> _generateVideoThumbnail", 1)[1].split(
            "class _ThumbnailWorkQueue", 1
        )[0]
        self.assertIn("StreamThumbnailSource.network(parsed!)", body)
        self.assertIn("StreamThumbnailSource.file(source)", body)
        self.assertIn("StreamThumbnail.thumbnailData(\n      source: thumbnailSource", body)
        self.assertNotIn("video: source", body)
        self.assertIn("scheme == 'content'", body)
        self.assertIn("StreamThumbnailSource.contentUri(parsed!)", body)
        self.assertIn("scheme == 'photo-manager'", body)

    def test_material_ui_bridge_deprecation_is_ignored_only_at_legacy_bridge_sites(self) -> None:
        self.assertEqual(self.source.count("MaterialUiCompatibilityBridge("), 2)
        self.assertIn(
            "// ignore: deprecated_member_use\n              child: MaterialUiCompatibilityBridge(",
            self.source,
        )
        startup = self.source.split("class _StartupFailureApp", 1)[1].split(
            "enum MediaKind", 1
        )[0]
        self.assertIn("// ignore: deprecated_member_use\n      return MaterialUiCompatibilityBridge(", startup)

    def test_reported_unnecessary_interpolation_braces_are_removed(self) -> None:
        self.assertIn("String _formatPlaybackRate(double rate)", self.source)
        self.assertIn("safe.toStringAsFixed", self.source)
        self.assertNotIn("${value}×", self.source)
        self.assertIn("_formatPlaybackRate(value)", self.source)

if __name__ == "__main__":
    unittest.main()


class December14PageSessionAndFlutterApiDiagnosticsTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.source = SOURCE.read_text(encoding="utf-8")
        cls.media_session = (ROOT / "lib/services/media_session_coordinator.dart").read_text(encoding="utf-8")

    def test_async_audio_artwork_revalidates_nullable_page_session_safely(self) -> None:
        body = self.source.split("Future<void> _loadEmbeddedArtwork() async {", 1)[1].split(
            "@override\n  Widget build(BuildContext context)", 1
        )[0]
        self.assertGreaterEqual(body.count("session?.isActive"), 3)
        self.assertNotIn("session.isActive", body)
        self.assertIn("identical(session, _pageSession)", body)
        self.assertIn("requestToken != _artworkRequestToken", body)

    def test_dynamic_theme_icon_is_not_in_a_const_expression(self) -> None:
        audio = self.source.split("class _AudioVisualState", 1)[1].split(
            "class _AudioWaveform", 1
        )[0]
        target = audio.split("if (_pageSession?.isActive != true)", 1)[1].split(
            "final c = widget.controller;", 1
        )[0]
        self.assertIn("return Center(", target)
        self.assertIn("Theme.of(context).colorScheme.onSurfaceVariant", target)
        self.assertNotIn("return const Center(", target)
        self.assertNotIn("const Icon(Icons.graphic_eq_rounded", target)

    def test_unused_preprocessing_getter_and_slider_enabled_parameter_are_removed(self) -> None:
        queue = self.source.split("class _ThumbnailWorkQueue", 1)[1].split(
            "class _Thumbnail extends", 1
        )[0]
        slider = self.source.split("class _SliderSetting", 1)[1].split(
            "class _EmptyState", 1
        )[0]
        self.assertNotIn("isPreprocessingPaused", queue)
        self.assertNotIn("this.enabled = true", slider)
        self.assertNotIn("final bool enabled", slider)
        self.assertIn("onChanged: onChanged", slider)

    def test_scroll_cache_extent_uses_flutter_344_api(self) -> None:
        grid = self.source.split("      switch (mode) {", 1)[1].split("class _MediaListTile", 1)[0]
        self.assertEqual(grid.count("scrollCacheExtent: ScrollCacheExtent.pixels(0)"), 4)
        masonry = grid.split("return CustomScrollView(", 1)[1]
        masonry = masonry.split("case MediaViewMode.list:", 1)[0] if "case MediaViewMode.list:" in masonry else masonry
        self.assertIn("SliverPadding(", masonry)
        self.assertIn("SliverMasonryGrid.count(", masonry)
        self.assertIn("childCount: entries.length", masonry)
        self.assertNotIn("cacheExtent:", masonry)

    def test_pointer_and_image_swipe_null_assertion_is_removed(self) -> None:
        self.assertNotIn("start!.dx", self.source)
        self.assertIn("end.dx < start.dx", self.source)

    def test_media_session_uses_unified_app_id_without_deprecated_windows_api(self) -> None:
        self.assertIn("setAppId(", self.media_session)
        self.assertNotIn("setWindowsAppUserModelId(", self.media_session)
        self.assertIn("uio.Platform.isWindows || uio.Platform.isLinux", self.media_session)

    def test_reported_audio_artwork_guard_uses_explicit_block(self) -> None:
        body = self.source.split("Future<void> _loadEmbeddedArtwork() async {", 1)[1].split(
            "@override\n  Widget build(BuildContext context)", 1
        )[0]
        self.assertRegex(body, r"widget\.entry\.id != entry\.id\) \{\s*return;\s*\}")

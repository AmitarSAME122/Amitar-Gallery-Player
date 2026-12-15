"""Regression contracts for lazy media previews and player input affordances."""
from __future__ import annotations

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "lib/AmitarGalleryPlayer.dart").read_text(encoding="utf-8")


class TouchAndPreviewRegressions(unittest.TestCase):
    def test_restored_images_without_thumbnails_get_lazy_bounded_preview(self):
        block = SOURCE.split("class _ThumbnailState", 1)[1].split("class _KindBadge", 1)[0]
        self.assertIn("_startImageThumbnail()", block)
        self.assertIn("pm.AssetEntity.fromId(entry.assetId!)", block)
        self.assertIn("asset?.thumbnailData", block)
        self.assertIn("controller.readEntryBytes(", block)
        self.assertIn("maxBytes: _maxImageReadBytes", block)
        self.assertIn("_decodeScannedImage", block)
        self.assertIn("controller.cacheGeneratedPreview(entry, thumbnail, null)", block)
        self.assertIn("_ThumbnailWorkQueue.run<Uint8List?>", block)
        self.assertIn("_imageThumbnailJobs", block)

    def test_remote_images_and_svg_have_explicit_preview_renderers(self):
        block = SOURCE.split("class _ThumbnailState", 1)[1].split("class _KindBadge", 1)[0]
        self.assertIn("Image.network(", block)
        self.assertIn("SvgPicture.network(", block)
        self.assertIn("errorBuilder:", block)
        self.assertIn("entry.thumbnailBytes?.isNotEmpty ?? false", block)
        self.assertIn("entry.previewBytes?.isNotEmpty ?? false", block)
        self.assertIn("if (bytes != null && bytes.isNotEmpty) return _image(context, bytes)", block)

    def test_generated_video_and_audio_artwork_are_persisted_when_available(self):
        block = SOURCE.split("class _ThumbnailState", 1)[1].split("class _KindBadge", 1)[0]
        self.assertIn("controller?.cacheGeneratedPreview(entry, generated, null)", block)
        self.assertIn("controller.cacheGeneratedPreview(entry, artwork, null)", block)
        self.assertIn("_audioArtworkJobs.putIfAbsent", block)

    def test_device_video_previews_use_photo_manager_and_missing_jobs_can_retry(self):
        generator = SOURCE.split("Future<Uint8List?> _generateVideoThumbnail", 1)[1].split(
            "class _ThumbnailWorkQueue", 1
        )[0]
        block = SOURCE.split("class _ThumbnailState", 1)[1].split("class _KindBadge", 1)[0]
        self.assertIn("pm.AssetEntity.fromId(entry.assetId!)", generator)
        self.assertIn("asset?.thumbnailData", generator)
        self.assertIn("_removeCompletedJob", block)
        self.assertIn("identical(jobs[key], job)", block)
        self.assertIn("jobs.remove(key)", block)
        self.assertNotIn("_allowRetryWhenMissing", block)
        self.assertNotIn("_trimJobs", block)

    def test_touch_gestures_are_inside_shared_player_chrome_layer(self):
        player = SOURCE.split("class _PlayerPageState", 1)[1].split("class _PlayerPill", 1)[0]
        self.assertIn("class _PlayerTouchGestureLayer", SOURCE)
        self.assertIn("onDoubleTapDown", SOURCE)
        self.assertIn("onDoubleTap: _handleDoubleTap", SOURCE)
        self.assertIn("onPointerDown: _onPointerDown", SOURCE)
        self.assertIn("onPointerMove: _onPointerMove", SOURCE)
        self.assertNotIn("onHorizontalDragUpdate", SOURCE)
        self.assertNotIn("onVerticalDragUpdate", SOURCE)
        self.assertIn("onLongPressStart", SOURCE)
        self.assertIn("onLongPressEnd", SOURCE)
        self.assertIn("rightmost fifth", SOURCE)
        self.assertIn("_PlayerTouchGestureLayer(", player)
        self.assertIn("_AutoHidePlayerChrome(", player)

    def test_touch_seek_is_clamped_by_controller_and_hold_speed_is_restored(self):
        gestures = SOURCE.split("class _PlayerTouchGestureLayerState", 1)[1].split(
            "class _AutoHidePlayerChrome", 1
        )[0]
        self.assertIn("_controller.seekTo(target)", gestures)
        self.assertIn("_controller.setSpeed(2.0)", gestures)
        self.assertIn("_controller.setSpeed(previous)", gestures)
        self.assertIn("_feedbackTimer?.cancel()", gestures)

    def test_image_viewport_routes_touch_mouse_pinch_and_swipe_through_one_transform(self):
        viewport = SOURCE.split("class _ImageViewportState", 1)[1].split(
            "class _ImageNavigationButton", 1
        )[0]
        self.assertIn("onPointerDown: _onPointerDown", viewport)
        self.assertIn("onPointerMove: _onPointerMove", viewport)
        self.assertIn("onPointerUp: _onPointerUp", viewport)
        self.assertIn("_startPinch()", viewport)
        self.assertIn("_updatePinch()", viewport)
        self.assertIn("_panBy(event.localPosition - previous)", viewport)
        self.assertIn("PointerDeviceKind.mouse", viewport)
        self.assertIn("PointerDeviceKind.touch", viewport)
        self.assertIn("wasTouchSwipe", viewport)
        self.assertIn("ValueListenableBuilder<Matrix4>", viewport)
        self.assertIn("transform: matrix", viewport)
        self.assertNotIn("InteractiveViewer(", viewport)
    def test_player_supports_jkl_and_ignores_space_key_repeat_for_toggle(self):
        handler = SOURCE.split("KeyEventResult _handlePlayerKey", 1)[1].split(
            "List<double> _videoColorMatrix", 1
        )[0]
        self.assertIn("LogicalKeyboardKey.keyJ", handler)
        self.assertIn("LogicalKeyboardKey.keyK", handler)
        self.assertIn("LogicalKeyboardKey.keyL", handler)
        self.assertIn("LogicalKeyboardKey.arrowRight ? c.next() : c.previous()", handler)
        self.assertIn("event is KeyDownEvent", handler)
        self.assertIn("('J / L',", SOURCE)

    def test_video_pinch_zoom_uses_isolated_notifier_and_throttled_feedback(self):
        gesture = SOURCE.split("class _PlayerTouchGestureLayerState", 1)[1].split(
            "class _AutoHidePlayerChrome", 1
        )[0]
        player = SOURCE.split("class _PlayerPageState", 1)[1].split("class _PlayerPill", 1)[0]
        self.assertIn("onPointerDown: _onPointerDown", gesture)
        self.assertIn("onPointerMove: _onPointerMove", gesture)
        self.assertIn("_pinchStartDistance", gesture)
        self.assertIn("setVideoTransform(next, nextPan, persist: false)", gesture)
        self.assertIn("persistVideoZoom()", gesture)
        self.assertIn("Duration(milliseconds: 100)", gesture)
        self.assertIn("valueListenable: c.videoZoomNotifier", player)
        self.assertIn("Transform.scale(", player)
        self.assertIn("valueListenable: c.videoPanNotifier", player)
        self.assertIn("Transform.translate(", player)

    def test_preview_persistence_is_debounced_and_thumbnail_work_is_bounded(self):
        cache = SOURCE.split("void cacheGeneratedPreview", 1)[1].split("Future<Uint8List> readEntryBytes", 1)[0]
        self.assertIn("_schedulePreviewCacheFlush()", cache)
        self.assertIn("Duration(seconds: 5)", SOURCE)
        queue = SOURCE.split("class _ThumbnailWorkQueue", 1)[1].split("class _Thumbnail extends", 1)[0]
        self.assertIn("static int get _maxConcurrent", queue)
        self.assertIn("TargetPlatform.android", queue)
        self.assertIn("TargetPlatform.iOS", queue)
        self.assertIn("if (kIsWeb) return 1", queue)
        self.assertIn("return 2", queue)
        self.assertIn("return 3", queue)
        self.assertIn("_waiting", queue)
        self.assertIn("static bool _canStart(_PreviewWorkPriority priority, {bool background = false})", queue)
        self.assertIn("if (_applicationInBackground || _bufferingPriority ||\n        _videoPlaybackPriority || _audioPlaybackPriority) {\n      return false;\n    }", queue)
        self.assertIn("if (background)", queue)
        self.assertIn("priority == _PreviewWorkPriority.lightweightImage", queue)
        self.assertIn("_activeDecoderHeavy == 0", queue)
        self.assertNotIn("_activeLightweight", queue)
        thumbnail = SOURCE.split("class _ThumbnailState", 1)[1].split("class _KindBadge", 1)[0]
        self.assertNotIn("allowDuringVideoPlayback", thumbnail)
        self.assertIn("_active++", queue)
        self.assertIn("next.reserved = true", queue)
        wake = queue.split("static void _wakeWaiters()", 1)[1]
        reservation_index = wake.index("next.reserved = true")
        completion_index = wake.index("if (!next.completer.isCompleted) next.completer.complete()", reservation_index)
        self.assertLess(reservation_index, completion_index)
        self.assertIn("setVideoPlaybackPriority", queue)
        self.assertIn("setVideoBufferingPriority", queue)
        self.assertNotIn("setPlayerForeground", queue)
        self.assertIn("setApplicationInBackground", queue)
        self.assertIn("waitUntilLowPriorityWindow", queue)
        self.assertIn("await _ThumbnailWorkQueue.waitUntilLowPriorityWindow()", SOURCE)
        self.assertIn("cacheWidth: _thumbnailWidth", SOURCE)
        self.assertIn("filterQuality: FilterQuality.medium", SOURCE)

    def test_auto_hide_chrome_pins_expanded_tools_and_reveals_for_keyboard(self):
        auto_hide_widget = SOURCE.split("class _AutoHidePlayerChrome extends", 1)[1].split(
            "class _AutoHidePlayerChromeState", 1
        )[0]
        chrome = SOURCE.split("class _AutoHidePlayerChromeState", 1)[1].split(
            "class _FloatingVideoToolbar", 1
        )[0]
        player = SOURCE.split("class _PlayerPageState", 1)[1].split(
            "class _PlayerPill", 1
        )[0]
        self.assertIn("ValueListenable<bool>? keepVisible", auto_hide_widget)
        for required in (
            "_handleKeepVisibleChanged",
            "widget.keepVisible?.value == true",
            "revealForInteraction()",
        ):
            self.assertIn(required, chrome)
        self.assertIn("GlobalKey<_AutoHidePlayerChromeState>", player)
        self.assertIn("_playerChromeKey.currentState?.revealForInteraction()", player)
        self.assertIn("_keepChromeVisible.dispose()", player)
        self.assertIn("_setChromePinned('video-tools', value)", player)
        self.assertIn("_setChromePinned('audio-tools', value)", player)

    def test_expanded_audio_video_toolbars_pin_and_release_player_chrome(self):
        video = SOURCE.split("class _FloatingVideoToolbarState", 1)[1].split(
            "class _FloatingAudioToolbar", 1
        )[0]
        audio = SOURCE.split("class _FloatingAudioToolbarState", 1)[1].split(
            "class _FloatingVideoControls", 1
        )[0]
        for block in (video, audio):
            self.assertIn("void _setExpanded(bool value)", block)
            self.assertIn("widget.onExpandedChanged(value)", block)
            self.assertIn("if (_expanded) widget.onExpandedChanged(false)", block)
            self.assertIn("_setExpanded(!_expanded)", block)

    def test_popup_menus_pin_player_chrome_until_dismissed(self):
        player = SOURCE.split("class _PlayerPageState", 1)[1].split(
            "class _PlayerPill", 1
        )[0]
        video = SOURCE.split("class _FloatingVideoControls extends", 1)[1].split(
            "Future<void> _showQueue", 1
        )[0]
        audio = SOURCE.split("class _FloatingAudioControls extends", 1)[1].split(
            "class _OverlayActionButton", 1
        )[0]
        self.assertIn("final Set<String> _chromePinReasons", player)
        self.assertIn("_chromePinReasons.add(reason)", player)
        self.assertIn("_chromePinReasons.remove(reason)", player)
        self.assertIn("_chromePinReasons.isNotEmpty", player)
        for block in (video, audio):
            self.assertIn("onOpened: () => onMenuVisibilityChanged(true)", block)
            self.assertIn("onCanceled: () => onMenuVisibilityChanged(false)", block)
            self.assertIn("onSelected: (value) {", block)
            self.assertIn("onMenuVisibilityChanged(false)", block)
        self.assertIn("_setChromePinned('video-menu', value)", player)
        self.assertIn("_setChromePinned('audio-menu', value)", player)
        self.assertIn("_setChromePinned('mobile-info-sheet', true)", player)

    def test_mobile_controls_have_longer_reveal_grace_than_desktop(self):
        self.assertIn("idleDelay: Duration(seconds: compactControls ? 7 : 5)", SOURCE)
        self.assertIn("if (_activePointers.isNotEmpty || widget.keepVisible?.value == true) return", SOURCE)
        self.assertIn("if (_activePointers.isEmpty) _scheduleHide()", SOURCE)

    def test_shell_navigation_auto_hides_only_on_player_and_keeps_other_pages_unchanged(self):
        shell = SOURCE.split("Widget? _buildBottomBar", 1)[1].split(
            "bool _handleGalleryScroll", 1
        )[0]
        self.assertIn("selectedIndex == 2 && c.autoHidePlayerSidebar && !_playerFullscreen", shell)
        self.assertIn("return SafeArea(top: false, child: navigation)", shell)
        self.assertIn("height: visible ? navHeight : 9", shell)
        self.assertIn("AnimatedOpacity(", shell)
        self.assertIn("Duration(seconds: compact ? 7 : 5)", SOURCE)
        wide_shell = SOURCE.split("Widget build(BuildContext context)", 1)[-1]
        self.assertIn("hidePlayerRail =", wide_shell)
        self.assertIn("start: _revealPlayerNavigation ? 0 : -62", wide_shell)
        self.assertIn("width: 62", wide_shell)

    def test_video_zoom_keyboard_shortcuts_are_supported(self):
        handler = SOURCE.split("KeyEventResult _handlePlayerKey", 1)[1].split(
            "List<double> _videoColorMatrix", 1
        )[0]
        self.assertIn("setVideoZoom(c.videoZoom + 0.1)", handler)
        self.assertIn("setVideoZoom(c.videoZoom - 0.1)", handler)
        self.assertIn("c.setVideoZoom(1.0)", handler)


    def test_image_zoom_is_focal_anchored_and_pan_is_not_reset_by_toolbar_updates(self):
        viewport = SOURCE.split("class _ImageViewportState", 1)[1].split(
            "class _ImageNavigationButton", 1
        )[0]
        controller = SOURCE.split("void setZoom(double value)", 1)[1].split(
            "void rotateImageBy", 1
        )[0]
        self.assertIn("void _onPointerDown(PointerDownEvent event)", viewport)
        self.assertIn("now.difference(oldTime) <= const Duration(milliseconds: 330)", viewport)
        self.assertIn("_toggleZoomAt(end)", viewport)
        self.assertIn("_applyScaleAboutPoint(double requestedScale, Offset focalPoint)", viewport)
        self.assertIn("focalPoint.dx + (current[12] - focalPoint.dx) * factor", viewport)
        self.assertIn("focalPoint.dy + (current[13] - focalPoint.dy) * factor", viewport)
        self.assertIn("_commitTransform()", viewport)
        self.assertIn("void panImageBy(Offset delta)", controller)
        self.assertIn("final maxX = size.width * (zoom - 1) / 2", controller)
    def test_image_programmatic_zoom_clamps_pan_and_avoids_double_center_alignment(self):
        viewport = SOURCE.split("class _ImageViewportState", 1)[1].split(
            "class _ImageNavigationButton", 1
        )[0]
        controller = SOURCE.split("void setImagePan(Offset value)", 1)[1].split(
            "void panImageBy", 1
        )[0]
        self.assertIn("Offset _boundedPan(double scale, Offset pan)", viewport)
        self.assertIn("pan.dx.clamp(-maxX, maxX)", viewport)
        self.assertIn("pan.dy.clamp(-maxY, maxY)", viewport)
        self.assertIn("value.dx.clamp(-maxX, maxX)", controller)
        self.assertIn("Alignment.topLeft", viewport)
        self.assertIn("..[12] = (1 - safeScale) * center.dx + pan.dx", viewport)
        self.assertIn("..[13] = (1 - safeScale) * center.dy + pan.dy", viewport)
        self.assertNotIn("next[12] =", viewport)
    def test_video_zoom_keeps_pinch_focal_point_and_supports_drag_and_keyboard_pan(self):
        gesture = SOURCE.split("class _PlayerTouchGestureLayerState", 1)[1].split(
            "class _AutoHidePlayerChrome", 1
        )[0]
        controller = SOURCE.split("void setVideoTransform", 1)[1].split(
            "void persistVideoZoom", 1
        )[0]
        handler = SOURCE.split("KeyEventResult _handlePlayerKey", 1)[1].split(
            "List<double> _videoColorMatrix", 1
        )[0]
        self.assertIn("_pinchStartFocal", gesture)
        self.assertIn("_pinchStartPan", gesture)
        self.assertIn("focal.dx - center.dx - ratio *", gesture)
        self.assertIn("_controller.panVideoBy(delta)", gesture)
        self.assertIn("_singlePointerMode = 'pan'", gesture)
        self.assertIn("void panVideoBy(Offset delta)", controller)
        self.assertIn("final maxX = size.width * (videoZoom - 1) / 2", controller)
        self.assertIn("pan.dx.clamp(-maxPanX, maxPanX)", controller)
        self.assertIn("HardwareKeyboard.instance.isMetaPressed", handler)
        self.assertIn("c.panVideoBy(delta)", handler)

    def test_player_toolbars_expose_video_zoom_reset_and_pan_recovery(self):
        toolbar = SOURCE.split("class _FloatingVideoToolbarState", 1)[1].split(
            "class _FloatingAudioToolbar", 1
        )[0]
        self.assertIn("Zoom video in", toolbar)
        self.assertIn("Zoom video out", toolbar)
        self.assertIn("Reset video zoom and pan", toolbar)
        self.assertIn("c.setVideoZoom(1.0)", toolbar)
        self.assertIn("valueListenable: c.videoZoomNotifier", toolbar)

    def test_album_grid_mode_uses_four_preview_cells(self):
        card = SOURCE.split("class _AlbumCollectionCard", 1)[1].split(
            "Future<void> _showAlbumInformation", 1
        )[0]
        self.assertIn("if (mode == MediaViewMode.grid)", card)
        self.assertIn("row * 2 + column < previews.length", card)
        self.assertIn("album-grid-preview:", card)

    def test_video_pinch_hands_off_to_one_finger_pan_without_seek_or_volume(self):
        gesture = SOURCE.split("class _PlayerTouchGestureLayerState", 1)[1].split(
            "class _AutoHidePlayerChrome", 1
        )[0]
        self.assertIn("(_pinchGestureOccurred && _singlePointerMode != 'pan')", gesture)
        self.assertIn("if (_activePointers.length == 1 &&", gesture)
        self.assertIn("_singlePointerMode = 'pan';", gesture)
        self.assertIn("_controller.videoZoom > 1.02", gesture)
        self.assertIn("_singlePointerMode = 'ignored';", gesture)


if __name__ == "__main__":
    unittest.main()

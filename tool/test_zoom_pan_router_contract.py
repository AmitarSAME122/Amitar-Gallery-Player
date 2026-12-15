"""Regression checks for the manual image transform and platform input router."""
from __future__ import annotations

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "lib/AmitarGalleryPlayer.dart").read_text(encoding="utf-8")


class ZoomPanRouterContractTests(unittest.TestCase):
    def test_image_viewport_paints_the_same_matrix_it_mutates(self) -> None:
        viewport = SOURCE.split("class _ImageViewportState", 1)[1].split(
            "class _ImageNavigationButton", 1
        )[0]
        self.assertIn("TransformationController _transform", viewport)
        self.assertIn("ValueListenableBuilder<Matrix4>", viewport)
        self.assertIn("transform: matrix", viewport)
        self.assertIn("_transform.value = _matrixFor", viewport)
        self.assertIn("_boundedPan", viewport)
        self.assertNotIn("InteractiveViewer(", viewport)

    def test_image_viewport_supports_two_pointer_pinch_and_focal_point_lock(self) -> None:
        viewport = SOURCE.split("class _ImageViewportState", 1)[1].split(
            "class _ImageNavigationButton", 1
        )[0]
        self.assertIn("onPointerDown: _onPointerDown", viewport)
        self.assertIn("onPointerMove: _onPointerMove", viewport)
        self.assertIn("onPointerUp: _onPointerUp", viewport)
        self.assertIn("_startPinch()", viewport)
        self.assertIn("_updatePinch()", viewport)
        self.assertIn("_pinchStartDistance", viewport)
        self.assertIn("_pinchStartScale * distance / _pinchStartDistance", viewport)
        self.assertIn("sceneX = (_pinchStartFocal.dx - base[12]) / _pinchStartScale", viewport)
        self.assertIn("sceneY = (_pinchStartFocal.dy - base[13]) / _pinchStartScale", viewport)

    def test_single_pointer_pan_works_for_touch_and_primary_mouse(self) -> None:
        viewport = SOURCE.split("class _ImageViewportState", 1)[1].split(
            "class _ImageNavigationButton", 1
        )[0]
        self.assertIn("event.kind == PointerDeviceKind.mouse", viewport)
        self.assertIn("event.buttons & kPrimaryButton", viewport)
        self.assertIn("PointerDeviceKind.touch", viewport)
        self.assertIn("if (isDirectDrag && _scale > 1.001)", viewport)
        self.assertIn("_panBy(event.localPosition - previous)", viewport)
        self.assertIn("_gestureHadMultiplePointers", viewport)

    def test_trackpad_and_cursor_zoom_are_supported_without_stealing_page_scroll(self) -> None:
        viewport = SOURCE.split("class _ImageViewportState", 1)[1].split(
            "class _ImageNavigationButton", 1
        )[0]
        self.assertIn("onPointerPanZoomStart: _onTrackpadStart", viewport)
        self.assertIn("onPointerPanZoomUpdate: _onTrackpadUpdate", viewport)
        self.assertIn("onPointerPanZoomEnd: _onTrackpadEnd", viewport)
        self.assertIn("HardwareKeyboard.instance.isControlPressed", viewport)
        self.assertIn("HardwareKeyboard.instance.isMetaPressed", viewport)

    def test_fullscreen_auto_hide_chrome_does_not_steal_underlying_image_pointers(self) -> None:
        chrome = SOURCE.split("class _AutoHidePlayerChromeState", 1)[1].split(
            "class _FloatingVideoToolbar", 1
        )[0]
        self.assertIn("MouseRegion(", chrome)
        self.assertIn("opaque: false", chrome)
        self.assertIn("behavior: HitTestBehavior.opaque", chrome)
        self.assertIn("children: [widget.mediaChild!, chrome]", chrome)
        self.assertIn("IgnorePointer(", chrome)
        self.assertIn("ignoring: !_visible", chrome)
        self.assertNotIn("behavior: HitTestBehavior.translucent", chrome)
        self.assertIn("onPointerDown: _onPointerDown", chrome)
        self.assertIn("onPointerMove: _onPointerMove", chrome)

    def test_hidden_chrome_reveals_on_first_touch_without_stealing_media_input(self):
        chrome = SOURCE.split("class _AutoHidePlayerChromeState", 1)[1].split(
            "class _FloatingVideoToolbar", 1
        )[0]
        self.assertIn("mediaChild", SOURCE.split("class _AutoHidePlayerChrome extends", 1)[1].split("class _AutoHidePlayerChromeState", 1)[0])
        self.assertIn("Stack(", chrome)
        self.assertIn("children: [widget.mediaChild!, chrome]", chrome)
        self.assertIn("IgnorePointer(", chrome)
        self.assertIn("ignoring: !_visible", chrome)
        self.assertIn("_activePointers.add(event.pointer)", chrome)
        self.assertIn("if (_activePointers.isEmpty) _scheduleHide()", chrome)
        self.assertIn("onPointerPanZoomStart: _onPanZoomStart", chrome)

    def test_thumbnail_work_yields_to_player_foreground_and_app_background(self):
        queue = SOURCE.split("class _ThumbnailWorkQueue", 1)[1].split("class _Thumbnail extends", 1)[0]
        shell = SOURCE.split("class _MainShellState", 1)[1].split("class _AmbientBackground", 1)[0]
        self.assertIn("_activePageWorkSession.cancel()", shell)
        self.assertIn("_PageActivityScope(", shell)
        self.assertIn("session: index == selectedIndex", shell)
        self.assertIn("didChangeAppLifecycleState(AppLifecycleState state)", shell)
        self.assertIn("setApplicationInBackground(this, background)", shell)
        self.assertIn("_videoPlaybackOwners.isNotEmpty", queue)
        self.assertIn("_applicationBackgroundOwners.isNotEmpty", queue)
        self.assertIn("static bool _canStart(_PreviewWorkPriority priority, {bool background = false})", queue)
        self.assertIn("if (_applicationInBackground || _bufferingPriority ||\n        _videoPlaybackPriority || _audioPlaybackPriority) {\n      return false;\n    }", queue)
        self.assertIn("priority == _PreviewWorkPriority.lightweightImage", queue)
        self.assertNotIn("_activeLightweight", queue)
        self.assertIn("_activeDecoderHeavy == 0", queue)
        self.assertIn("while (!_isCancelled(isCancelled) &&", queue)
        self.assertIn("_applicationInBackground || _videoPlaybackPriority ||\n            _audioPlaybackPriority || _bufferingPriority", queue)
        self.assertNotIn("setPlayerForeground", queue)
        self.assertIn("await gate.future", queue)
        self.assertIn("waitUntilLowPriorityWindow", queue)
        self.assertIn("_wakePriorityWaiters", queue)
        self.assertIn("await _ThumbnailWorkQueue.waitUntilLowPriorityWindow()", SOURCE)

    def test_mobile_video_uses_safe_hwdec_and_keeps_acceleration_enabled(self):
        configs = SOURCE.split("VideoControllerConfiguration(")[1:]
        self.assertGreaterEqual(len(configs), 2)
        for config in configs[:2]:
            block = config.split("hwdec:", 1)[0]
            self.assertIn("enableHardwareAcceleration: true", block)
            self.assertIn("scale: _videoOutputRenderScaleForPlatform()", block)
        self.assertIn("defaultTargetPlatform == TargetPlatform.android", SOURCE)
        self.assertIn("TargetPlatform.android => 0.86", SOURCE)
        self.assertIn("TargetPlatform.iOS => 0.92", SOURCE)
        self.assertIn("'auto-safe'", SOURCE)
        resize = SOURCE.split("void updateVideoOutputSize", 1)[1].split("Future<void> disposeController", 1)[0]
        self.assertIn("defaultTargetPlatform == TargetPlatform.iOS", resize)

    def test_mobile_player_bypasses_live_blur_and_keeps_unzoomed_video_direct(self):
        surface = SOURCE.split("class _MediaControlSurface", 1)[1].split("class _PlayerTouchGestureLayer", 1)[0]
        self.assertIn("defaultTargetPlatform == TargetPlatform.android", surface)
        self.assertIn("defaultTargetPlatform == TargetPlatform.iOS", surface)
        self.assertIn("final effectiveBlur = compactPlatform ? 0.0 : blur", surface)
        self.assertIn("if (effectiveBlur > 0.01)", surface)
        player = SOURCE.split("class PlayerPage extends StatefulWidget", 1)[1].split("class _PlayerWindowActions", 1)[0]
        self.assertIn("blur: 0", player)
        self.assertIn("if (videoZoom <= 1.001 &&", player)
        self.assertIn("return media;", player)
        self.assertIn("RepaintBoundary(", player)

    def test_workspace_image_viewport_keeps_builtin_multitouch_and_reset(self) -> None:
        pane = SOURCE.split("class _IndependentImagePaneState", 1)[1].split(
            "class _IndependentVideoPane", 1
        )[0]
        self.assertIn("InteractiveViewer(", pane)
        self.assertIn("maxScale: 6", pane)
        self.assertIn("panEnabled: true", pane)
        self.assertIn("scaleEnabled: true", pane)
        self.assertIn("Reset image zoom", pane)

    def test_mdi_image_mouse_pan_bounds_are_symmetric_and_viewport_relative(self):
        pane = SOURCE.split("class _IndependentImagePaneState", 1)[1].split(
            "class _IndependentVideoPane", 1
        )[0]
        self.assertIn("final center = Offset(_paneViewportSize.width / 2, _paneViewportSize.height / 2)", pane)
        self.assertIn("final maxPanX = _paneViewportSize.width * (scale - 1) / 2 + 240", pane)
        self.assertIn("final maxPanY = _paneViewportSize.height * (scale - 1) / 2 + 240", pane)
        self.assertIn("currentPan.dx + delta.dx).clamp(-maxPanX, maxPanX)", pane)
        self.assertIn("currentPan.dy + delta.dy).clamp(-maxPanY, maxPanY)", pane)
        self.assertNotIn("clamp(minX, 240.0)", pane)


if __name__ == "__main__":
    unittest.main()

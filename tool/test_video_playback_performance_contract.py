"""Regression contracts for synchronized A/V playback rate and video output cost."""
from __future__ import annotations

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "lib/AmitarGalleryPlayer.dart").read_text(encoding="utf-8")


class VideoPlaybackPerformanceContractTests(unittest.TestCase):
    def test_shared_player_disables_pitch_coupling_for_real_video_rate(self) -> None:
        constructor = SOURCE.split("AppController() {", 1)[1].split(
            "final SharedPreferencesAsync", 1
        )[0]
        self.assertIn("pitch: false", constructor)
        play_method = SOURCE.split("Future<void> playAt(", 1)[1].split(
            "Future<void> closeCurrentMedia", 1
        )[0]
        self.assertIn("await _applyPlaybackRate(speed, persist: false)", play_method)
        self.assertNotIn("player.setPitch(", play_method)
        self.assertIn("bool get supportsPitch => false", SOURCE)
        self.assertIn("await player.setRate(next)", SOURCE)
        speed_method = SOURCE.split("Future<void> setSpeed(double value)", 1)[1].split(
            "Future<void> setPitch", 1
        )[0]
        self.assertIn("_applyPlaybackRate(value, persist: true)", speed_method)
        apply_method = SOURCE.split("Future<void> _applyPlaybackRate(", 1)[1].split(
            "Future<void> setSpeed(double value)", 1
        )[0]
        self.assertIn("_pendingPlaybackRate = next", apply_method)
        self.assertIn("_speedOperation.then((_) async", apply_method)
        self.assertIn("_speedRequestGeneration", SOURCE)
        dispose = SOURCE.split("Future<void> disposeController()", 1)[1].split(
            "@override\n  void dispose()", 1
        )[0]
        self.assertIn("await _speedOperation", dispose)

    def test_stale_backend_rate_events_cannot_overwrite_a_new_user_selection(self) -> None:
        rate_listener = SOURCE.split("player.stream.rate.listen((value)", 1)[1].split(
            "player.stream.buffering.listen", 1
        )[0]
        self.assertIn("final pending = _pendingPlaybackRate", rate_listener)
        self.assertIn("(observed - pending).abs() > 0.015", rate_listener)
        self.assertIn("_pendingPlaybackRate = null", rate_listener)
        self.assertIn("_pendingPlaybackRate = speed", SOURCE)

    def test_dismissing_status_feedback_does_not_cancel_native_video_resize(self) -> None:
        dismiss = SOURCE.split("void dismissMessage()", 1)[1].split(
            "void _normalizeInitialCollectionMetadata", 1
        )[0]
        self.assertNotIn("_videoOutputResizeTimer", dismiss)
        dispose = SOURCE.split("Future<void> disposeController()", 1)[1].split(
            "void _dispose", 1
        )[0]
        self.assertIn("_videoOutputResizeTimer?.cancel()", dispose)

    def test_all_playback_rate_controls_share_full_preset_range(self) -> None:
        presets = SOURCE.split("const List<double> _playbackRatePresets", 1)[1].split(
            "];", 1
        )[0]
        for value in ("0.25", "0.5", "0.75", "1.0", "1.25", "1.5", "1.75", "2.0", "2.5", "3.0", "4.0"):
            self.assertIn(value, presets)
        menus = [
            block for block in SOURCE.split("PopupMenuButton<double>(")[1:]
            if "Playback speed" in block[:500] or "سرعت پخش" in block[:500]
        ]
        self.assertGreaterEqual(len(menus), 3)
        for menu in menus:
            self.assertIn("_playbackRateOptions", menu[:1800])
        self.assertIn("min: 0.25, max: 4.0", SOURCE)
        self.assertIn("rate.clamp(0.25, 4.0)", SOURCE)

    def test_video_uses_hardware_acceleration_and_adaptive_native_output(self) -> None:
        self.assertGreaterEqual(SOURCE.count("enableHardwareAcceleration: true"), 2)
        resize = SOURCE.split("void updateVideoOutputSize(Size logicalSize", 1)[1].split(
            "Future<void> setPlayerFullscreen", 1
        )[0]
        self.assertIn("videoController.setSize(", resize)
        self.assertIn("width: requestedWidth", resize)
        self.assertIn("height: requestedHeight", resize)
        self.assertIn("Duration(milliseconds: 320)", resize)
        self.assertIn("kIsWeb", resize)
        self.assertIn("TargetPlatform.android", resize)
        self.assertIn("2560", resize)
        self.assertIn("MediaQuery.devicePixelRatioOf(context)", SOURCE)
        self.assertIn("_videoOutputResizeChain", SOURCE)

    def test_video_diagnostics_report_active_decoder_and_dropped_frames(self) -> None:
        diagnostics = SOURCE.split(
            "Future<Map<String, String>> readVideoPlaybackDiagnostics()", 1
        )[1].split("void updateVideoOutputSize", 1)[0]
        io = (ROOT / "lib/services/playback_diagnostics_io.dart").read_text(encoding="utf-8")
        stub = (ROOT / "lib/services/playback_diagnostics_stub.dart").read_text(encoding="utf-8")
        self.assertIn("playback_diagnostics.readVideoPlaybackDiagnostics", diagnostics)
        for property_name in (
            "hwdec-current",
            "video-codec-name",
            "estimated-vf-fps",
            "decoder-frame-drop-count",
            "frame-drop-count",
            "avsync",
        ):
            self.assertIn(property_name, io)
        self.assertIn("native.getProperty(", io)
        self.assertIn("if (native is! NativePlayer)", io)
        self.assertIn("catch (_) {", io)
        self.assertIn("Browser-managed", stub)
        self.assertNotIn("NativePlayer", stub)
        self.assertNotIn("getProperty", SOURCE)
        self.assertIn("_showVideoPlaybackDiagnostics(context, c)", SOURCE)

    def test_release_build_guidance_exists(self) -> None:
        guide = (ROOT / "PERFORMANCE_GUIDE_FA.md").read_text(encoding="utf-8")
        self.assertIn("--release", guide)
        self.assertIn("pitch", guide.lower())


if __name__ == "__main__":
    unittest.main()

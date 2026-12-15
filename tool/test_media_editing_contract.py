"""Static contracts for native media editors, platform limits and safe exports."""
from __future__ import annotations

import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "lib/AmitarGalleryPlayer.dart").read_text(encoding="utf-8")
PUBSPEC = (ROOT / "pubspec.yaml").read_text(encoding="utf-8")


class MediaEditingContractTests(unittest.TestCase):
    def test_editor_packages_are_direct_and_use_the_non_gpl_ffmpeg_variant(self) -> None:
        self.assertIn("pro_image_editor: ^14.32.0", PUBSPEC)
        self.assertIn("material_ui: ^1.13.0", PUBSPEC)
        self.assertIn("stream_thumbnail: ^0.3.0", PUBSPEC)
        self.assertIn("ffmpeg_kit_flutter_new_full: ^3.0.0", PUBSPEC)
        self.assertNotIn("ffmpeg_kit_flutter_new:", PUBSPEC)
        self.assertIn("package:pro_image_editor/pro_image_editor.dart", SOURCE)
        self.assertIn("package:ffmpeg_kit_flutter_new_full/ffmpeg_kit.dart", SOURCE)
        self.assertIn("package:ffmpeg_kit_flutter_new_full/return_code.dart", SOURCE)
        self.assertIn("hide AudioTrack", SOURCE)
        self.assertEqual(SOURCE.count("static bool isPlayable(MediaKind? kind)"), 1)
        self.assertIn("import 'package:material_ui/material_ui.dart';", SOURCE)
        self.assertNotIn("import 'package:flutter/material.dart';", SOURCE)
        self.assertIn("localizationsDelegates: GlobalMaterialLocalizations.delegates", SOURCE)
        self.assertIn("MaterialUiCompatibilityBridge(", SOURCE)
        self.assertIn("builder: (context, child)", SOURCE)
        startup_start = SOURCE.index("class _StartupFailureApp")
        startup_end = SOURCE.index("enum MediaKind", startup_start)
        startup_app = SOURCE[startup_start:startup_end]
        self.assertIn("localizationsDelegates: GlobalMaterialLocalizations.delegates", startup_app)
        self.assertIn("supportedLocales: _supportedAppLocales", startup_app)

    def test_image_editor_is_memory_based_and_never_overwrites_original(self) -> None:
        start = SOURCE.index("Future<void> _openAdvancedImageEditor")
        end = SOURCE.index("Future<void> _showMediaEditor", start)
        editor = SOURCE[start:end]
        self.assertIn("ProImageEditor.memory(", editor)
        self.assertIn("onImageEditingComplete:", editor)
        self.assertIn("saveEditedImageBytes(entry, edited)", editor)
        save_start = SOURCE.index("Future<void> saveEditedImageBytes")
        save_end = SOURCE.index("Future<void> exportEditedImage", save_start)
        save = SOURCE[save_start:save_end]
        self.assertIn("PhotoManager.editor.saveImage", save)
        self.assertIn("FilePicker.saveFile", save)
        self.assertIn("_edited.jpg", save)
        self.assertNotIn("File(entry.source).writeAsBytes", save)

    def test_video_and_audio_export_are_kind_guarded_and_use_safe_managed_copies(self) -> None:
        video_start = SOURCE.index("Future<void> exportVideoEdit")
        audio_start = SOURCE.index("Future<void> exportAudioEdit")
        image_start = SOURCE.index("Future<void> saveEditedImageBytes")
        video = SOURCE[video_start:audio_start]
        audio = SOURCE[audio_start:image_start]
        self.assertIn("if (entry.kind != MediaKind.video) return", video)
        self.assertIn("if (entry.kind != MediaKind.audio) return", audio)
        self.assertIn("FFmpegKit.executeWithArguments(args)", video)
        self.assertIn("FFmpegKit.executeWithArguments(args)", audio)
        self.assertIn("_createManagedExportPath(entry", video)
        self.assertIn("_createManagedExportPath(entry", audio)
        self.assertIn("_registerManagedExport(entry, outputPath", video)
        self.assertIn("_registerManagedExport(entry, outputPath", audio)
        self.assertIn("setpts=PTS/", video)
        self.assertIn('MediaExportPolicy.supportsVideoCodec(', video)
        self.assertIn("'mp4': <(String, String)>[", SOURCE)
        self.assertIn("'mkv': <(String, String)>[", SOURCE)
        self.assertIn("'webm': <(String, String)>[", SOURCE)
        self.assertIn("'libopenh264'", video)
        self.assertIn("'libkvazaar'", video)
        self.assertIn("'libaom-av1'", video)
        self.assertIn("'libvpx-vp9'", video)
        self.assertIn("libopus", video)
        self.assertIn("mpeg4Quantizer", video)
        self.assertIn("selectedVideoCodec", SOURCE)
        self.assertIn("selectedAudioCodec", SOURCE)
        self.assertIn("availableVideoCodecs.isEmpty", SOURCE)
        self.assertIn("!MediaControlPolicy.canSeek(totalMs)", SOURCE)
        self.assertNotIn("MP4/MKV use MPEG-4/AAC; WebM uses VP9/Opus", SOURCE)
        self.assertIn("required String videoCodec", video)
        self.assertIn("quality < 1 || quality > 3", video)
        self.assertIn("atempo=", video)
        self.assertIn("loudnorm=", audio)
        self.assertIn("libmp3lame", audio)
        self.assertIn('MediaExportPolicy.supportsAudioFormat(normalizedFormat)', audio)
        self.assertIn("catch (error)", video)
        self.assertIn("catch (error)", audio)

    def test_transcoding_is_rejected_on_web_and_remote_sources_are_not_silently_fetched(self) -> None:
        start = SOURCE.index("Future<String> _resolveMediaSourceForTranscode")
        end = SOURCE.index("Future<String> _createManagedExportPath", start)
        resolver = SOURCE[start:end]
        self.assertIn("if (kIsWeb)", resolver)
        self.assertIn("scheme == 'content'", resolver)
        self.assertIn("scheme == 'file'", resolver)
        self.assertIn("scheme.isEmpty", resolver)
        self.assertIn("UnsupportedError", resolver)
        self.assertNotIn("http.get", resolver)

    def test_android_and_apple_minimum_targets_match_editor_plugin_requirements(self) -> None:
        android = (ROOT / "android/app/build.gradle.kts").read_text(encoding="utf-8")
        bootstrap = (ROOT / "tool/bootstrap_platforms.py").read_text(encoding="utf-8")
        self.assertRegex(android, r"minSdk\s*=\s*24")
        self.assertIn('set_podfile_platform(ROOT / "ios/Podfile", "ios", "15.0")', bootstrap)
        self.assertIn('set_podfile_platform(ROOT / "macos/Podfile", "osx", "12.0")', bootstrap)
        self.assertIn('"IPHONEOS_DEPLOYMENT_TARGET", "15.0"', bootstrap)
        self.assertIn('"MACOSX_DEPLOYMENT_TARGET", "12.0"', bootstrap)

    def test_video_and_audio_edit_controls_are_not_rendered_for_other_media_kinds(self) -> None:
        self.assertIn("MediaControlAction.imageAdvancedEdit", SOURCE)
        self.assertIn("MediaControlAction.videoEditExport", SOURCE)
        self.assertIn("MediaControlAction.audioEditExport", SOURCE)
        self.assertIn("class _MediaEditSheetState", SOURCE)
        self.assertIn("bool get isVideo => widget.entry.kind == MediaKind.video", SOURCE)
        self.assertIn("if (entry.kind != MediaKind.video && entry.kind != MediaKind.audio) return", SOURCE)

    def test_info_panel_is_closed_by_default_and_about_is_a_sixth_destination(self) -> None:
        self.assertIn("bool _showInfo = false", SOURCE)
        self.assertIn("onInfoTap", SOURCE)
        self.assertIn("if (wide)", SOURCE)
        self.assertIn("ignoring: !_showInfo", SOURCE)
        self.assertEqual(SOURCE.count("class AboutPage extends StatelessWidget"), 1)
        self.assertIn("AboutPage(", SOURCE)
        self.assertIn("PageStorageKey<String>('about-page')", SOURCE)
        main_shell = SOURCE.split("class _MainShellState", 1)[1].split("class _AmbientBackground", 1)[0]
        self.assertIn("child: IndexedStack(", main_shell)
        self.assertIn("PageStorageKey<String>('about-page')", main_shell)

    def test_english_and_persian_editing_docs_exist(self) -> None:
        en = (ROOT / "MEDIA_EDITING_GUIDE.md").read_text(encoding="utf-8")
        fa = (ROOT / "MEDIA_EDITING_GUIDE_FA.md").read_text(encoding="utf-8")
        self.assertIn("ProImageEditor", en)
        self.assertIn("FFmpeg", en)
        self.assertIn("ProImageEditor", fa)
        self.assertIn("FFmpeg", fa)
        self.assertIn("Web", en)
        self.assertIn("Web", fa)


if __name__ == "__main__":
    unittest.main()

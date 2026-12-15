"""Regression tests for native-only APIs and Flutter Web-safe rendering paths."""
from __future__ import annotations

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "lib/AmitarGalleryPlayer.dart").read_text(encoding="utf-8")
IO_DIAGNOSTICS = (ROOT / "lib/services/playback_diagnostics_io.dart").read_text(encoding="utf-8")
WEB_DIAGNOSTICS = (ROOT / "lib/services/playback_diagnostics_stub.dart").read_text(encoding="utf-8")


class WebCompileBoundaryTests(unittest.TestCase):
    def test_native_mpv_inspection_is_imported_only_when_dart_io_exists(self) -> None:
        self.assertIn(
            "import 'services/playback_diagnostics_stub.dart'\n"
            "    if (dart.library.io) 'services/playback_diagnostics_io.dart'",
            SOURCE,
        )
        self.assertNotIn("NativePlayer", SOURCE)
        self.assertNotIn("getProperty(", SOURCE)
        self.assertIn("native is! NativePlayer", IO_DIAGNOSTICS)
        self.assertIn("native.getProperty(", IO_DIAGNOSTICS)
        self.assertIn("Browser-managed", WEB_DIAGNOSTICS)
        self.assertNotIn("NativePlayer", WEB_DIAGNOSTICS)
        self.assertNotIn("getProperty", WEB_DIAGNOSTICS)

    def test_svg_local_file_uses_bounded_bytes_not_flutter_svg_file_api(self) -> None:
        thumbnail = SOURCE.split("class _ThumbnailState", 1)[1].split(
            "class _KindBadge", 1
        )[0]
        self.assertNotIn("SvgPicture.file(", SOURCE)
        self.assertIn("SvgPicture.memory(", thumbnail)
        self.assertIn("static const int _maxLocalSvgBytes = 8 * 1024 * 1024", thumbnail)
        self.assertIn("file.openRead(0, _maxLocalSvgBytes + 1)", thumbnail)
        self.assertIn("totalBytes > _maxLocalSvgBytes", thumbnail)
        build = thumbnail.split("Widget build(BuildContext context)", 1)[1]
        self.assertLess(
            build.index("_pageSession?.isActive != true"),
            build.index("_localSvgBytesFuture = _readLocalSvgBytes"),
        )

    def test_svg_reader_does_not_use_an_unbounded_read_as_its_size_guard(self) -> None:
        thumbnail = SOURCE.split("class _ThumbnailState", 1)[1].split(
            "class _KindBadge", 1
        )[0]
        reader = thumbnail.split("Future<Uint8List?> _readLocalSvgBytes", 1)[1].split(
            "String? _localImagePath", 1
        )[0]
        self.assertIn("file.openRead(0, _maxLocalSvgBytes + 1)", reader)
        self.assertNotIn("file.readAsBytes()", reader)


if __name__ == "__main__":
    unittest.main()

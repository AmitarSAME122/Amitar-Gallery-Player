"""Offline tests for the media-kit Android release-asset prefetch helper."""
from __future__ import annotations

import hashlib
import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import prepare_media_kit_android_jars as prefetch


class MediaKitPrefetchTests(unittest.TestCase):
    def test_all_release_assets_have_well_formed_upstream_md5_values(self) -> None:
        self.assertEqual(len(prefetch.ASSETS), 4)
        for asset in prefetch.ASSETS:
            self.assertTrue(asset.filename.endswith(".jar"))
            self.assertEqual(len(asset.md5), 32)
            int(asset.md5, 16)

    def test_custom_release_mirror_must_use_https_and_falls_back_to_official(self) -> None:
        with mock.patch.dict(os.environ, {"AMITAR_MEDIA_KIT_RELEASE_BASE_URL": "https://mirror.example/releases/v1.1.7"}):
            urls = prefetch._base_urls()
        self.assertEqual(urls[0], "https://mirror.example/releases/v1.1.7")
        self.assertIn(prefetch.DEFAULT_BASE_URL, urls)
        with mock.patch.dict(os.environ, {"AMITAR_MEDIA_KIT_RELEASE_BASE_URL": "http://insecure.example"}):
            with self.assertRaisesRegex(ValueError, "must use HTTPS"):
                prefetch._base_urls()

    def test_checksum_validation_rejects_corrupt_and_empty_assets(self) -> None:
        payload = b"verified media-kit test jar bytes"
        asset = prefetch.ReleaseAsset("fixture.jar", hashlib.md5(payload).hexdigest())
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / asset.filename
            self.assertFalse(prefetch._valid_asset(path, asset))
            path.write_bytes(payload)
            self.assertTrue(prefetch._valid_asset(path, asset))
            path.write_bytes(b"corrupt")
            self.assertFalse(prefetch._valid_asset(path, asset))

    def test_download_installs_only_after_upstream_checksum_passes(self) -> None:
        payload = b"verified media-kit test jar bytes"
        asset = prefetch.ReleaseAsset("fixture.jar", hashlib.md5(payload).hexdigest())
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            cache = root / "cache"
            def fake_download(url: str, destination: Path) -> None:
                destination.write_bytes(payload)
            with mock.patch.object(prefetch, "_download_with_curl", side_effect=fake_download), mock.patch.object(prefetch.time, "sleep"):
                installed = prefetch._fetch_verified(asset, cache, ["https://mirror.example/release"])
            self.assertEqual(installed.read_bytes(), payload)
            self.assertFalse(installed.with_suffix(".jar.download").exists())

    def test_locked_dependency_parser_returns_exact_package_version(self) -> None:
        with tempfile.TemporaryDirectory() as temp:
            lock = Path(temp) / "pubspec.lock"
            lock.write_text(
                "packages:\n"
                "  some_other_package:\n"
                "    version: \"2.0.0\"\n"
                "  media_kit_libs_android_video:\n"
                "    dependency: transitive\n"
                "    description:\n"
                "      name: media_kit_libs_android_video\n"
                "    source: hosted\n"
                "    version: \"1.3.8\"\n",
                encoding="utf-8",
            )
            self.assertEqual(prefetch._locked_package_version(lock), "1.3.8")


if __name__ == "__main__":
    unittest.main()

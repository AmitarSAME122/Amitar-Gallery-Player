"""Ensure media-extension docs mirror the actual library classifiers."""
from __future__ import annotations

import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "lib/AmitarGalleryPlayer.dart").read_text(encoding="utf-8")
DOCS = {
    "en": (ROOT / "SUPPORTED_FORMATS.md").read_text(encoding="utf-8"),
    "fa": (ROOT / "SUPPORTED_FORMATS_FA.md").read_text(encoding="utf-8"),
}


def source_extensions(kind: str) -> list[str]:
    match = re.search(
        rf"const Set<String> _{kind}Extensions = \{{(.*?)\}};", SOURCE, re.S
    )
    if not match:
        raise AssertionError(f"Missing _{kind}Extensions classifier")
    return re.findall(r"'([^']+)'", match.group(1))


def documented_extensions(doc: str, locale: str, kind: str) -> list[str]:
    english_labels = {"image": r"\d+ image extensions?", "video": r"\d+ video extensions?", "audio": r"\d+ audio extensions?"}
    persian_labels = {"image": r"۶۵ پسوند تصویر", "video": r"۳۹ پسوند ویدیویی", "audio": r"۴۰ پسوند صوتی"}
    label = english_labels[kind] if locale == "en" else persian_labels[kind]
    match = re.search(rf"- \*\*{label}[^:]*:\*\*([^\n]+)", doc, re.I)
    if not match:
        raise AssertionError(f"Missing documented {locale}:{kind} extension list")
    return re.findall(r"`([^`]+)`", match.group(1))


class MediaFormatsContractTests(unittest.TestCase):
    def test_exact_extension_sets_match_both_language_documents(self) -> None:
        expected_counts = {"image": 65, "video": 39, "audio": 40}
        for kind, count in expected_counts.items():
            extensions = source_extensions(kind)
            self.assertEqual(len(extensions), count)
            for locale, doc in DOCS.items():
                listed = documented_extensions(doc, locale, kind)
                self.assertEqual(listed, extensions, f"{locale}:{kind}")

    def test_external_subtitle_picker_and_documents_are_exact(self) -> None:
        picker = re.search(r"allowedExtensions:\s*const \[([^]]+)\]", SOURCE)
        self.assertIsNotNone(picker)
        expected = re.findall(r"'([^']+)'", picker.group(1))
        self.assertEqual(expected, ["srt", "ass", "ssa", "vtt", "sub"])
        for locale, doc in DOCS.items():
            for extension in expected:
                self.assertIn(f"`.{extension}`", doc, f"{locale}:{extension}")

    def test_extension_recognition_is_not_claimed_as_universal_decode_support(self) -> None:
        for locale, doc in DOCS.items():
            lower = doc.lower()
            if locale == "en":
                for phrase in ("does not guarantee", "browser", "native", "export"):
                    self.assertIn(phrase, lower)
            else:
                for phrase in ("تضمین نمی‌کند", "مرورگر", "native", "خروجی"):
                    self.assertIn(phrase, lower)

    def test_reference_player_comparison_is_explicitly_not_feature_parity(self) -> None:
        fa = (ROOT / "PLAYER_ZOOM_AND_INPUT_GUIDE_FA.md").read_text(encoding="utf-8")
        en = (ROOT / "PLAYER_ZOOM_AND_INPUT_GUIDE.md").read_text(encoding="utf-8")
        for name in ("Samsung", "KMPlayer", "PotPlayer", "VLC"):
            self.assertIn(name, fa)
            self.assertIn(name, en)
        self.assertIn("parity", en.lower())
        self.assertIn("parity", fa.lower())


if __name__ == "__main__":
    unittest.main()

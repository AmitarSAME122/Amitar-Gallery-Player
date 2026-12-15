"""Static regression guard for rename/playback transaction integrity."""
from __future__ import annotations

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "lib/AmitarGalleryPlayer.dart").read_text(encoding="utf-8")


class RenameTransactionContractTests(unittest.TestCase):
    def test_rename_path_is_null_checked_before_file_access(self) -> None:
        start = SOURCE.index("Future<void> renameLocalFile(")
        end = SOURCE.index("Future<void> exportEntry(", start)
        block = SOURCE[start:end]
        self.assertIn("final oldPath = _directLocalPath(entry.source);", block)
        self.assertIn("if (oldPath == null || oldPath.isEmpty)", block)
        self.assertNotIn("_directLocalPath(entry.source)!", block)
        self.assertNotIn("renamedDestinationPath!", block)

    def test_current_playback_uses_the_renamed_source(self) -> None:
        start = SOURCE.index("Future<void> renameLocalFile(")
        end = SOURCE.index("Future<void> exportEntry(", start)
        block = SOURCE[start:end]
        self.assertIn("await _restorePlaybackAfterCancelledOperation(\n          updated,", block)
        self.assertIn("var libraryUpdated = false;", block)
        self.assertIn("final rollbackPath = renamedDestinationPath;", block)
        self.assertIn("rollbackPath != null && rollbackPath.isNotEmpty", block)
        self.assertIn("originalPathRestored", block)

    def test_rename_keeps_library_path_consistent_when_rollback_fails(self) -> None:
        start = SOURCE.index("Future<void> renameLocalFile(")
        end = SOURCE.index("Future<void> exportEntry(", start)
        block = SOURCE[start:end]
        self.assertIn("else if (renamedEntry != null && libraryUpdated)", block)
        self.assertIn("persist the valid new", block)
        self.assertIn("await _saveCollections();", block)


if __name__ == "__main__":
    unittest.main()

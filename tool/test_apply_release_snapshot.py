"""Safety tests for the Git snapshot replacement helper."""
from __future__ import annotations

import subprocess
import tempfile
import unittest
from pathlib import Path

from tool.apply_release_snapshot import SnapshotError, apply_snapshot, _source_files


def run_git(root: Path, *args: str) -> str:
    result = subprocess.run(
        ["git", *args], cwd=root, text=True, encoding="utf-8",
        stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=False
    )
    if result.returncode:
        raise AssertionError(result.stderr)
    return result.stdout.strip()


class ApplyReleaseSnapshotTests(unittest.TestCase):
    def _fixture(self, base: Path) -> tuple[Path, Path]:
        repo = base / "repo"
        source = base / "release-source"
        repo.mkdir()
        source.mkdir()
        run_git(repo, "init", "-b", "refresh-test")
        run_git(repo, "config", "user.name", "Snapshot Test")
        run_git(repo, "config", "user.email", "snapshot@example.invalid")

        (repo / "README.old.md").write_text("old source", encoding="utf-8")
        (repo / "tracked.txt").write_text("will be replaced", encoding="utf-8")
        (repo / "android").mkdir()
        (repo / "android/local.properties").write_text("sdk.dir=local-only", encoding="utf-8")
        (repo / ".gitignore").write_text("android/local.properties\n", encoding="utf-8")
        run_git(repo, "add", "-A")
        run_git(repo, "add", "-f", "--", "android/local.properties")
        run_git(repo, "commit", "-m", "initial")

        (source / "pubspec.yaml").write_text("version: 1.0.0+1\n", encoding="utf-8")
        (source / "lib").mkdir()
        (source / "lib/AmitarGalleryPlayer.dart").write_text("// app v1.0.0\n", encoding="utf-8")
        (source / "SHA256SUMS.txt").write_text("fixture manifest\n", encoding="utf-8")
        (source / "tool").mkdir()
        (source / "tool/check_release_version.py").write_text("raise SystemExit(0)\n", encoding="utf-8")
        (source / "tool/verify_source_checksums.py").write_text("raise SystemExit(0)\n", encoding="utf-8")
        (source / ".gitignore").write_text("android/local.properties\nandroid/key.properties\nkey.properties\n", encoding="utf-8")
        (source / "README.md").write_text("new source", encoding="utf-8")
        return repo, source

    def test_source_rejects_symlink(self) -> None:
        with tempfile.TemporaryDirectory() as temp:
            repo, source = self._fixture(Path(temp))
            target = source / "outside.txt"
            target.write_text("x", encoding="utf-8")
            (source / "link.txt").symlink_to(target)
            with self.assertRaises(SnapshotError):
                _source_files(source)

    def test_dry_run_does_not_change_working_tree(self) -> None:
        with tempfile.TemporaryDirectory() as temp:
            repo, source = self._fixture(Path(temp))
            result = apply_snapshot(source, repo, dry_run=True)
            self.assertFalse(result["applied"])
            self.assertIn("README.old.md", result["stale_tracked_files"])
            self.assertIn("android/local.properties", result["stale_tracked_files"])
            self.assertTrue((repo / "README.old.md").exists())
            self.assertEqual((repo / "tracked.txt").read_text(encoding="utf-8"), "will be replaced")

    def test_apply_removes_stale_tracked_files_but_preserves_local_config(self) -> None:
        with tempfile.TemporaryDirectory() as temp:
            repo, source = self._fixture(Path(temp))
            result = apply_snapshot(source, repo, dry_run=False)
            self.assertTrue(result["applied"])
            self.assertTrue((repo / ".git").exists())
            self.assertFalse((repo / "README.old.md").exists())
            self.assertFalse((repo / "tracked.txt").exists())
            self.assertEqual((repo / "README.md").read_text(encoding="utf-8"), "new source")
            self.assertEqual((repo / "android/local.properties").read_text(encoding="utf-8"), "sdk.dir=local-only")
            tracked = run_git(repo, "ls-files")
            self.assertNotIn("android/local.properties", tracked)
            self.assertNotIn("README.old.md", tracked)
            self.assertIn("README.md", tracked)
            self.assertIn("README.md", run_git(repo, "status", "--short"))

    def test_dirty_worktree_is_rejected(self) -> None:
        with tempfile.TemporaryDirectory() as temp:
            repo, source = self._fixture(Path(temp))
            (repo / "README.old.md").write_text("uncommitted", encoding="utf-8")
            with self.assertRaisesRegex(SnapshotError, "not clean"):
                apply_snapshot(source, repo, dry_run=True)


if __name__ == "__main__":
    unittest.main()

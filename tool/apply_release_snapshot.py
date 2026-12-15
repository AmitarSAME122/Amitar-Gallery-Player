#!/usr/bin/env python3
"""Safely mirror a verified AmitarGalleryPlayer source snapshot into a clean Git clone.

This utility does not commit, push, force-push, or modify the .git directory.
It is intended for a freshly cloned repository on a dedicated update branch.
"""
from __future__ import annotations

import argparse
import os
import shutil
import subprocess
import sys
from pathlib import Path, PurePosixPath
from typing import Iterable

PRESERVED_LOCAL_FILES = (
    "android/local.properties",
    "android/key.properties",
    "key.properties",
    "keystore.properties",
)
GENERATED_DIRS = (
    ".dart_tool",
    "build",
    "dist",
    ".gradle",
    "android/.gradle",
    "android/build",
    "ios/Pods",
    "ios/.symlinks",
    "macos/Pods",
    "macos/.symlinks",
    ".idea",
)
REQUIRED_FILES = (
    "pubspec.yaml",
    "lib/AmitarGalleryPlayer.dart",
    "SHA256SUMS.txt",
    "tool/check_release_version.py",
    "tool/verify_source_checksums.py",
)


class SnapshotError(RuntimeError):
    """Raised when a source snapshot cannot be applied safely."""


def _git(root: Path, *args: str, check: bool = True) -> subprocess.CompletedProcess[str]:
    result = subprocess.run(
        ["git", *args],
        cwd=root,
        text=True,
        encoding="utf-8",
        errors="replace",
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=False,
    )
    if check and result.returncode != 0:
        raise SnapshotError(result.stderr.strip() or f"git {' '.join(args)} failed")
    return result


def _tracked_paths(root: Path) -> list[str]:
    result = subprocess.run(
        ["git", "ls-files", "-z"],
        cwd=root,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=False,
    )
    if result.returncode != 0:
        raise SnapshotError(result.stderr.decode("utf-8", "replace").strip())
    return [p.decode("utf-8", "surrogateescape") for p in result.stdout.split(b"\0") if p]


def _source_files(source: Path) -> set[str]:
    result: set[str] = set()
    folded: dict[str, str] = {}
    for path in source.rglob("*"):
        if path.is_symlink():
            raise SnapshotError(f"Symbolic links are not allowed in the source snapshot: {path}")
        if not path.is_file():
            continue
        relative = path.relative_to(source).as_posix()
        posix = PurePosixPath(relative)
        if posix.is_absolute() or ".." in posix.parts or not posix.parts:
            raise SnapshotError(f"Unsafe source path: {relative}")
        if posix.parts[0] == ".git":
            raise SnapshotError("The source snapshot must never contain a .git directory.")
        if relative in PRESERVED_LOCAL_FILES:
            raise SnapshotError(f"The source snapshot must not include machine-local secret/config file: {relative}")
        key = relative.casefold()
        prior = folded.get(key)
        if prior is not None and prior != relative:
            raise SnapshotError(f"Case-insensitive path collision: {prior} and {relative}")
        folded[key] = relative
        result.add(relative)
    missing = [name for name in REQUIRED_FILES if name not in result]
    if missing:
        raise SnapshotError("The source directory is incomplete; missing: " + ", ".join(missing))
    return result


def _verify_release_source(source: Path) -> None:
    for script in ("tool/check_release_version.py", "tool/verify_source_checksums.py"):
        result = subprocess.run(
            [sys.executable, script],
            cwd=source,
            text=True,
            encoding="utf-8",
            errors="replace",
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            check=False,
        )
        if result.returncode != 0:
            raise SnapshotError(f"Source validation failed ({script}):\n{result.stdout.strip()}")


def _require_clean_git(root: Path) -> str:
    top = Path(_git(root, "rev-parse", "--show-toplevel").stdout.strip()).resolve()
    if top != root.resolve():
        raise SnapshotError(f"Repository root mismatch: {top}")
    branch = _git(root, "branch", "--show-current").stdout.strip()
    if not branch:
        raise SnapshotError("The repository is in detached-HEAD state; checkout an update branch first.")
    status = _git(root, "status", "--porcelain", "--untracked-files=normal").stdout.strip()
    if status:
        raise SnapshotError(
            "The Git working tree is not clean. Commit or stash existing work before applying the release snapshot.\n"
            + status
        )
    return branch


def _preserve_local_config(root: Path) -> dict[str, bytes]:
    saved: dict[str, bytes] = {}
    for relative in PRESERVED_LOCAL_FILES:
        path = root / Path(relative)
        if path.is_file():
            saved[relative] = path.read_bytes()
    return saved


def _remove_generated_state(root: Path) -> None:
    for relative in GENERATED_DIRS:
        path = root / Path(relative)
        if path.is_dir() and not path.is_symlink():
            shutil.rmtree(path)
        elif path.is_file() or path.is_symlink():
            path.unlink(missing_ok=True)


def _remove_stale_tracked_files(root: Path, tracked: Iterable[str], desired: set[str], dry_run: bool) -> list[str]:
    stale = [p for p in tracked if p not in desired]
    if dry_run or not stale:
        return stale
    # Batch arguments to remain below Windows command-line length limits.
    # Local-only signing/SDK files are removed from the Git index but retained
    # in the working tree for this machine.
    for offset in range(0, len(stale), 40):
        batch = stale[offset : offset + 40]
        local_only = [p for p in batch if p in PRESERVED_LOCAL_FILES]
        ordinary = [p for p in batch if p not in PRESERVED_LOCAL_FILES]
        if ordinary:
            _git(root, "rm", "-f", "--", *ordinary)
        if local_only:
            _git(root, "rm", "--cached", "-f", "--", *local_only)
    return stale


def apply_snapshot(source: Path, repo_root: Path, *, dry_run: bool = True) -> dict[str, object]:
    source = source.expanduser().resolve()
    repo_root = repo_root.expanduser().resolve()
    if not source.is_dir():
        raise SnapshotError(f"Source directory does not exist: {source}")
    if source == repo_root or repo_root in source.parents or source in repo_root.parents:
        raise SnapshotError("Keep the extracted source directory outside the Git working tree.")

    desired = _source_files(source)
    _verify_release_source(source)
    branch = _require_clean_git(repo_root)
    tracked = _tracked_paths(repo_root)
    stale = _remove_stale_tracked_files(repo_root, tracked, desired, dry_run=True)
    incoming = sorted(desired)
    preserved = sorted(
        relative for relative in PRESERVED_LOCAL_FILES if (repo_root / Path(relative)).is_file()
    )

    if dry_run:
        return {
            "branch": branch,
            "incoming_files": len(incoming),
            "stale_tracked_files": stale,
            "preserved_local_files": preserved,
            "applied": False,
        }

    local_config = _preserve_local_config(repo_root)
    _remove_stale_tracked_files(repo_root, tracked, desired, dry_run=False)
    _remove_generated_state(repo_root)

    for relative in incoming:
        source_file = source / Path(relative)
        destination = repo_root / Path(relative)
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source_file, destination)

    # Keep machine-local SDK paths and signing material out of Git while
    # retaining them for the user's next local build.
    for relative, content in local_config.items():
        destination = repo_root / Path(relative)
        destination.parent.mkdir(parents=True, exist_ok=True)
        destination.write_bytes(content)
        ignored = _git(repo_root, "check-ignore", "-q", "--", relative, check=False)
        if ignored.returncode != 0:
            raise SnapshotError(
                f"The new .gitignore does not protect the preserved local file: {relative}. "
                "Do not stage local SDK/signing configuration."
            )

    # Verify the exact copied working tree before staging anything.
    _verify_release_source(repo_root)
    _git(repo_root, "add", "-A")
    return {
        "branch": branch,
        "incoming_files": len(incoming),
        "stale_tracked_files": stale,
        "preserved_local_files": preserved,
        "applied": True,
        "status": _git(repo_root, "status", "--short").stdout.strip(),
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", required=True, help="Extracted release source directory (outside the repo).")
    parser.add_argument("--repo-root", default=".", help="Path to the clean Git clone/update branch.")
    parser.add_argument("--apply", action="store_true", help="Apply the snapshot. Without this flag, only preview the changes.")
    args = parser.parse_args()

    try:
        result = apply_snapshot(Path(args.source), Path(args.repo_root), dry_run=not args.apply)
    except (SnapshotError, OSError, subprocess.SubprocessError) as error:
        print(f"ERROR: {error}", file=sys.stderr)
        return 2

    action = "APPLIED" if result["applied"] else "DRY RUN — no files changed"
    print(f"{action} on branch: {result['branch']}")
    print(f"Source files: {result['incoming_files']}")
    print(f"Stale tracked files to remove: {len(result['stale_tracked_files'])}")
    for path in result["stale_tracked_files"]:
        print(f"  - {path}")
    print(f"Preserved local-only files: {', '.join(result['preserved_local_files']) or 'none'}")
    if result["applied"]:
        print("\nGit status (review before commit):")
        print(result["status"] or "(no changes)")
        print("\nNo commit or push was performed. Review, test, commit, push the update branch and open a PR.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

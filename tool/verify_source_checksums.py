#!/usr/bin/env python3
"""Verify the canonical source SHA-256 manifest.

Text files are compared after the exact LF normalization used by
update_source_checksums.py. Run after staging source changes in a Git checkout
(or from a source ZIP that intentionally has no .git directory).
"""
from __future__ import annotations

import difflib
import sys

from update_source_checksums import MANIFEST, build_manifest


def main() -> int:
    if not MANIFEST.is_file():
        print(f"ERROR: {MANIFEST.name} is missing; regenerate it first.", file=sys.stderr)
        return 1
    expected = MANIFEST.read_text(encoding="utf-8")
    actual = build_manifest()
    if actual != expected:
        print("ERROR: source checksum manifest is stale or a listed file changed.", file=sys.stderr)
        diff = difflib.unified_diff(
            expected.splitlines(),
            actual.splitlines(),
            fromfile=f"{MANIFEST.name} (recorded)",
            tofile=f"{MANIFEST.name} (computed)",
            lineterm="",
        )
        for line in diff:
            print(line, file=sys.stderr)
        return 1
    count = sum(1 for line in expected.splitlines() if line.strip())
    print(f"Verified {count} canonical source SHA-256 entries in {MANIFEST.name}.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

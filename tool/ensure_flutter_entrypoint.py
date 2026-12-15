#!/usr/bin/env python3
"""Repair the standard Flutter main.dart bridge and Web host without regenerating hosts."""
from __future__ import annotations

import sys
from pathlib import Path

TOOL_DIR = Path(__file__).resolve().parent
if str(TOOL_DIR) not in sys.path:
    sys.path.insert(0, str(TOOL_DIR))

from bootstrap_platforms import ensure_app_entrypoint, ensure_web_host  # noqa: E402


def main() -> int:
    try:
        ensure_app_entrypoint()
        ensure_web_host()
        main_file = TOOL_DIR.parent / "lib/main.dart"
        if not main_file.is_file():
            raise FileNotFoundError("lib/main.dart was not created.")
        print("Flutter entrypoint and Web host are ready.")
        return 0
    except Exception as error:
        print(f"Flutter entrypoint repair failed: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())

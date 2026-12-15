#!/usr/bin/env python3
"""Prefetch checksum-verified libmpv Android JARs before Gradle evaluates media_kit.

`media_kit_libs_android_video` 1.3.8 downloads its native JARs with Java
URL.openStream(). Some GitHub/edge routes reject that request or time out even
though a normal HTTP client can retrieve the exact same release asset. This
helper downloads with curl (redirects, a descriptive User-Agent and an
application/octet-stream Accept header), validates the checksums published by
the upstream Gradle script, and places the files in the Gradle module cache.

A mirror can be configured with AMITAR_MEDIA_KIT_RELEASE_BASE_URL. It must be
an HTTPS base URL serving byte-identical release assets. The published MD5
values are retained as compatibility checks; a SHA-256 is also calculated and
reported for local diagnostics. No unverified payload is ever installed.
"""
from __future__ import annotations

import argparse
import hashlib
import os
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.request
from dataclasses import dataclass
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RELEASE_TAG = "v1.1.7"
PACKAGE_LOCK_NAME = "media_kit_libs_android_video"
PACKAGE_LOCK_VERSION = "1.3.8"
DEFAULT_BASE_URL = (
    "https://github.com/media-kit/libmpv-android-video-build/releases/download/"
    + RELEASE_TAG
)
USER_AGENT = "AmitarGalleryPlayer-Android-prefetch/1.0"
MAX_JAR_BYTES = 96 * 1024 * 1024
DOWNLOAD_TIMEOUT_SECONDS = 300
DOWNLOAD_ATTEMPTS = 4


@dataclass(frozen=True)
class ReleaseAsset:
    filename: str
    md5: str


ASSETS = (
    ReleaseAsset("default-arm64-v8a.jar", "83df25b61193af8fa815e373143ac9af"),
    ReleaseAsset("default-armeabi-v7a.jar", "22e21526fefc0a2b8f17adbec9f57590"),
    ReleaseAsset("default-x86_64.jar", "6fa26bf0459b11f1c0b0dbc29e5b940d"),
    ReleaseAsset("default-x86.jar", "0d742b756dc9d1fcd84ea271d8b68f32"),
)


def _locked_package_version(lock_file: Path) -> str | None:
    if not lock_file.is_file():
        return None
    lines = lock_file.read_text(encoding="utf-8").splitlines()
    marker = f"  {PACKAGE_LOCK_NAME}:"
    for index, line in enumerate(lines):
        if line == marker:
            for candidate in lines[index + 1 : index + 15]:
                stripped = candidate.strip()
                if stripped.startswith("version:"):
                    return stripped.split(":", 1)[1].strip().strip("\"'")
                if candidate and not candidate.startswith("    "):
                    break
    return None


def _digest(path: Path, algorithm: str) -> str:
    digest = hashlib.new(algorithm)
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest().lower()


def _valid_asset(path: Path, asset: ReleaseAsset) -> bool:
    if not path.is_file():
        return False
    size = path.stat().st_size
    if size <= 0 or size > MAX_JAR_BYTES:
        return False
    return _digest(path, "md5") == asset.md5


def _base_urls() -> list[str]:
    configured = os.environ.get("AMITAR_MEDIA_KIT_RELEASE_BASE_URL", "").strip()
    urls: list[str] = []
    if configured:
        if not configured.lower().startswith("https://"):
            raise ValueError("AMITAR_MEDIA_KIT_RELEASE_BASE_URL must use HTTPS.")
        urls.append(configured.rstrip("/"))
    if DEFAULT_BASE_URL not in urls:
        urls.append(DEFAULT_BASE_URL)
    return urls


def _download_with_curl(url: str, destination: Path) -> None:
    curl = shutil.which("curl.exe") or shutil.which("curl")
    if curl:
        command = [
            curl,
            "--fail",
            "--location",
            "--silent",
            "--show-error",
            "--retry",
            "3",
            "--retry-all-errors",
            "--retry-delay",
            "2",
            "--connect-timeout",
            "25",
            "--max-time",
            str(DOWNLOAD_TIMEOUT_SECONDS),
            "--header",
            "Accept: application/octet-stream",
            "--user-agent",
            USER_AGENT,
            "--output",
            str(destination),
            url,
        ]
        subprocess.run(command, check=True, timeout=DOWNLOAD_TIMEOUT_SECONDS + 45)
        return

    request = urllib.request.Request(
        url,
        headers={
            "Accept": "application/octet-stream",
            "User-Agent": USER_AGENT,
        },
    )
    with urllib.request.urlopen(request, timeout=DOWNLOAD_TIMEOUT_SECONDS) as response:
        with destination.open("wb") as handle:
            shutil.copyfileobj(response, handle, length=1024 * 1024)


def _fetch_verified(asset: ReleaseAsset, cache_dir: Path, base_urls: list[str]) -> Path:
    destination = cache_dir / asset.filename
    if _valid_asset(destination, asset):
        print(f"[CACHED] {asset.filename} (upstream MD5 verified)")
        return destination

    cache_dir.mkdir(parents=True, exist_ok=True)
    temporary = destination.with_suffix(destination.suffix + ".download")
    errors: list[str] = []
    try:
        for base_url in base_urls:
            url = f"{base_url}/{asset.filename}"
            for attempt in range(1, DOWNLOAD_ATTEMPTS + 1):
                try:
                    temporary.unlink(missing_ok=True)
                    print(f"[GET] {url} (attempt {attempt}/{DOWNLOAD_ATTEMPTS})", flush=True)
                    _download_with_curl(url, temporary)
                    size = temporary.stat().st_size if temporary.exists() else 0
                    if size <= 0 or size > MAX_JAR_BYTES:
                        raise RuntimeError(f"invalid download size: {size} bytes")
                    actual_md5 = _digest(temporary, "md5")
                    if actual_md5 != asset.md5:
                        raise RuntimeError(
                            f"upstream MD5 mismatch: expected {asset.md5}, got {actual_md5}"
                        )
                    actual_sha256 = _digest(temporary, "sha256")
                    temporary.replace(destination)
                    print(
                        f"[OK] {asset.filename}: {size:,} bytes; "
                        f"MD5 {actual_md5}; SHA-256 {actual_sha256}",
                        flush=True,
                    )
                    return destination
                except (OSError, subprocess.SubprocessError, urllib.error.URLError, TimeoutError, RuntimeError) as error:
                    errors.append(f"{base_url}: {error}")
                    temporary.unlink(missing_ok=True)
                    if attempt < DOWNLOAD_ATTEMPTS:
                        delay = min(2 ** (attempt - 1), 8)
                        print(f"[RETRY] {error}; waiting {delay}s", flush=True)
                        time.sleep(delay)
                    else:
                        break
        raise RuntimeError(
            f"Could not download and verify {asset.filename}. Tried configured mirror(s) "
            "and the official GitHub release. Details: " + " | ".join(errors)
        )
    finally:
        temporary.unlink(missing_ok=True)


def prepare(*, root: Path = ROOT) -> list[Path]:
    lock_file = root / "pubspec.lock"
    locked_version = _locked_package_version(lock_file)
    if locked_version != PACKAGE_LOCK_VERSION:
        raise RuntimeError(
            f"Expected {PACKAGE_LOCK_NAME} {PACKAGE_LOCK_VERSION} in pubspec.lock, "
            f"found {locked_version!r}. Review the upstream release asset names and checksums "
            "before changing this prefetch contract."
        )

    cache_dir = root / "build" / PACKAGE_LOCK_NAME / RELEASE_TAG
    bases = _base_urls()
    return [_fetch_verified(asset, cache_dir, bases) for asset in ASSETS]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--verify-only", action="store_true", help="Verify the existing Gradle cache without downloading.")
    args = parser.parse_args()
    try:
        if args.verify_only:
            locked_version = _locked_package_version(ROOT / "pubspec.lock")
            if locked_version != PACKAGE_LOCK_VERSION:
                raise RuntimeError(f"Unexpected {PACKAGE_LOCK_NAME} lock version: {locked_version!r}")
            cache = ROOT / "build" / PACKAGE_LOCK_NAME / RELEASE_TAG
            missing = [asset.filename for asset in ASSETS if not _valid_asset(cache / asset.filename, asset)]
            if missing:
                raise RuntimeError("Missing or invalid cached release assets: " + ", ".join(missing))
            print("All cached media-kit Android JARs passed upstream MD5 verification.")
            return 0
        files = prepare()
        print(f"Prepared {len(files)} verified media-kit Android release assets in build/{PACKAGE_LOCK_NAME}/{RELEASE_TAG}.")
        return 0
    except (OSError, RuntimeError, ValueError, subprocess.SubprocessError) as error:
        print(f"MEDIA-KIT PREFETCH FAILED: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())

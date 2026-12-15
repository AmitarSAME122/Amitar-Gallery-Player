#!/usr/bin/env python3
"""Fail early when analyzer quick-fixes reintroduce incompatible source APIs."""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "lib/AmitarGalleryPlayer.dart"
PUBSPEC = ROOT / "pubspec.yaml"
LOCK = ROOT / "pubspec.lock"
ACTIVITY = ROOT / "android/app/src/main/kotlin/com/amitar/amitar_gallery_player/MainActivity.kt"


def validate(*, require_resolved_editors: bool = False) -> list[str]:
    errors: list[str] = []
    source = SOURCE.read_text(encoding="utf-8")
    pubspec = PUBSPEC.read_text(encoding="utf-8")
    has_lock = LOCK.is_file()
    lock = LOCK.read_text(encoding="utf-8") if has_lock else ""
    activity = ACTIVITY.read_text(encoding="utf-8")

    if re.search(r"(?m)^\s*cross_file\s*:", pubspec):
        errors.append("cross_file must remain a transitive dependency; do not add it directly.")
    if "package:cross_file/" in source:
        errors.append("The application must not import package:cross_file directly.")
    for obsolete in (".fileSystem(", ".scopedStorage("):
        if obsolete in source:
            errors.append(f"The incompatible XFile API {obsolete} is still present.")
    if "onReorderItem: c.reorderQueue" not in source:
        errors.append("The queue must use ReorderableListView.onReorderItem.")
    if re.search(r"\bonReorder\s*:", source):
        errors.append("Deprecated onReorder callback remains in the application source.")

    if has_lock:
        match = re.search(
            r"(?ms)^  cross_file:\n(.*?)(?=^  [A-Za-z0-9_]+:\n|\Z)", lock
        )
        if match is None:
            errors.append("pubspec.lock does not contain the cross_file package record.")
        else:
            block = match.group(1)
            if "dependency: transitive" not in block:
                errors.append("pubspec.lock must record cross_file as transitive.")
            if 'version: "0.3.5+5"' not in block:
                errors.append("pubspec.lock must resolve cross_file 0.3.5+5 for file_picker 13.x.")
    elif require_resolved_editors:
        errors.append("pubspec.lock is missing; run `flutter pub get` before strict lock validation.")

    channel = "com.amitar.amitar_gallery_player/content_uri"
    for label, text in (("Dart", source), ("Android", activity)):
        if channel not in text:
            errors.append(f"{label} content-URI channel does not match the project contract.")
    if "copyToCache" not in source or "copyToCache" not in activity:
        errors.append("Dart and Android must both implement copyToCache.")
    if "_readAndroidContentUriBytes" not in source or "ContentResolver" not in activity:
        errors.append("Legacy Android content:// reads are not wired end-to-end.")
    if "Media.memory(" not in source:
        errors.append("Scoped-storage playback must use the bounded in-memory media path.")

    if "file_picker: ^13.6.1" not in pubspec:
        errors.append("file_picker must stay at ^13.6.1 or newer so the Uri-based directory API and current platform implementations are available.")
    if "FilePicker.pickDirectory()" not in source:
        errors.append("Directory selection must use FilePicker.pickDirectory() and its Uri result.")
    if "FilePicker.getDirectoryPath()" in source:
        errors.append("Deprecated FilePicker.getDirectoryPath() must not be used.")
    if "selectedUri.toFilePath()" not in source or "selectedUri.scheme.toLowerCase() != 'file'" not in source:
        errors.append("Directory picker must reject non-file URIs before converting them to filesystem paths.")

    if "media_kit_libs_video:" not in pubspec or "media_kit_libs_audio:" in pubspec:
        errors.append("The project must use exactly the media_kit video runtime bundle.")

    # Native editing packages must be direct dependencies and their resolved
    # package records must be present after `flutter pub get` has run in CI.
    required_dependencies = {
        "pro_image_editor": ("14.32.0", "package:pro_image_editor/pro_image_editor.dart"),
        "material_ui": ("1.13.0", "package:material_ui/material_ui.dart"),
        "ffmpeg_kit_flutter_new_full": ("3.0.0", "package:ffmpeg_kit_flutter_new_full/ffmpeg_kit.dart"),
        "stream_thumbnail": ("0.3.0", "package:stream_thumbnail/stream_thumbnail.dart"),
        "flutter_media_session": ("3.3.1", "package:flutter_media_session/flutter_media_session.dart"),
    }
    for package, (minimum_version, import_path) in required_dependencies.items():
        if not re.search(rf"(?m)^  {re.escape(package)}:\s*\^", pubspec):
            errors.append(f"{package} must be a direct pubspec dependency.")
        integration_source = source
        if package == "flutter_media_session":
            service_path = ROOT / "lib/services/media_session_coordinator.dart"
            integration_source = service_path.read_text(encoding="utf-8") if service_path.is_file() else ""
        if import_path not in integration_source and package != "material_ui":
            errors.append(f"The application is missing the {package} integration import.")
        block_match = re.search(
            rf"(?ms)^  {re.escape(package)}:\n(.*?)(?=^  [A-Za-z0-9_]+:\n|\Z)",
            lock,
        )
        if block_match is None:
            if require_resolved_editors:
                errors.append(f"pubspec.lock does not contain the resolved {package} package; run `flutter pub get` first.")
        else:
            version_match = re.search(r'(?m)^    version: "([0-9.]+)"$', block_match.group(1))
            if version_match is None:
                errors.append(f"pubspec.lock has no resolvable version for {package}.")
            else:
                actual_parts = tuple(int(part) for part in version_match.group(1).split("."))
                minimum_parts = tuple(int(part) for part in minimum_version.split("."))
                if actual_parts < minimum_parts and require_resolved_editors:
                    errors.append(
                        f"pubspec.lock resolves {package} {version_match.group(1)}, "
                        f"but at least {minimum_version} is required; run `flutter pub get` "
                        "and commit the regenerated lock file."
                    )

    thumbnail_body = source.split("Future<Uint8List?> _generateVideoThumbnail", 1)[1].split(
        "class _ThumbnailWorkQueue", 1
    )[0]
    if "StreamThumbnail.thumbnailData(" not in thumbnail_body or "source: thumbnailSource" not in thumbnail_body:
        errors.append("stream_thumbnail 0.3.0 must use the typed `source: StreamThumbnailSource` API.")
    if "video: source" in thumbnail_body:
        errors.append("The removed stream_thumbnail `video:` argument must not be used with 0.3.0.")
    media_session_service = (ROOT / "lib/services/media_session_coordinator.dart").read_text(encoding="utf-8") if (ROOT / "lib/services/media_session_coordinator.dart").is_file() else ""
    if "setActionHandler(" not in media_session_service or "updatePlaybackState(" not in media_session_service or "generation != _generation" not in media_session_service:
        errors.append("The media-session coordinator must synchronize state, route transport actions and reject stale callbacks.")

    if "package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart" in source:
        errors.append("Do not use the GPL FFmpeg package; keep ffmpeg_kit_flutter_new_full.")
    if "ProImageEditor.memory(" not in source or "onImageEditingComplete:" not in source:
        errors.append("The advanced image editor must return edited bytes through its completion callback.")
    if "import 'package:flutter/material.dart';" in source:
        errors.append(
            "The app shell must not mix legacy flutter/material.dart widgets with material_ui localization delegates."
        )
    if "import 'package:material_ui/material_ui.dart';" not in source:
        errors.append("The app shell must import Material widgets from the standalone material_ui package.")
    if "localizationsDelegates: GlobalMaterialLocalizations.delegates" not in source:
        errors.append("MaterialApp must register the standalone Material, Widgets and Cupertino delegates.")
    if "builder: (context, child)" not in source or "MaterialUiCompatibilityBridge(" not in source:
        errors.append(
            "Wrap the full Navigator subtree in MaterialUiCompatibilityBridge for legacy plugin widgets on every platform."
        )
    if "if (entry.kind != MediaKind.video) return" not in source:
        errors.append("Video export must reject non-video media entries.")
    if "if (entry.kind != MediaKind.audio) return" not in source:
        errors.append("Audio export must reject non-audio media entries.")
    if "if (kIsWeb)" not in source[source.index("Future<String> _resolveMediaSourceForTranscode"):source.index("Future<String> _createManagedExportPath")]:
        errors.append("Native FFmpeg transcoding must be explicitly blocked on Web.")
    if "minSdk = 24" not in (ROOT / "android/app/build.gradle.kts").read_text(encoding="utf-8"):
        errors.append("Android minSdk must be API 24 for the selected native FFmpeg package.")
    bootstrap = (ROOT / "tool/bootstrap_platforms.py").read_text(encoding="utf-8")
    for requirement in ('"ios", "15.0"', '"osx", "12.0"'):
        if requirement not in bootstrap:
            errors.append(f"Native Apple editing deployment target is missing: {requirement}.")
    if "child: IndexedStack(" not in source:
        errors.append("The main shell must retain page instances with IndexedStack navigation.")
    if source.count("class AboutPage extends StatelessWidget") != 1:
        errors.append("Exactly one dedicated AboutPage destination must exist.")
    if "bool _showInfo = false" not in source:
        errors.append("Media information must be hidden by default and opened explicitly.")

    return errors


def main() -> int:
    import argparse

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--require-resolved-editors",
        action="store_true",
        help="Require the current pubspec.lock to contain every newly added editor package; run flutter pub get first.",
    )
    args = parser.parse_args()
    errors = validate(require_resolved_editors=args.require_resolved_editors)
    if errors:
        for error in errors:
            print(f"::error::{error}", file=sys.stderr)
        print(f"Source contract validation failed with {len(errors)} issue(s).", file=sys.stderr)
        return 1
    print("Dart source, file picker, queue, navigation, media editor and platform contracts are consistent.")
    if not args.require_resolved_editors:
        if LOCK.is_file():
            print("New editor lock records are checked only when --require-resolved-editors is supplied after flutter pub get.")
        else:
            print("pubspec.lock is absent in this portable source package; resolve dependencies with `flutter pub get` before strict lock validation.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

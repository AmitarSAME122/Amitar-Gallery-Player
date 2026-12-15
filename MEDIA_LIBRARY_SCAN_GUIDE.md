# Media library and folder scanning

## Platform model

- **Android:** `photo_manager` uses `RequestType.all` for MediaStore images, videos and audio. The runtime permission request explicitly passes `PermissionRequestOption(androidPermission: AndroidPermission(type: RequestType.all, mediaLocation: false))`; PhotoManager's default `RequestType.common` covers images/videos rather than audio. Android 13+ also requires `READ_MEDIA_AUDIO`. Audio entries are indexed by stable MediaStore IDs without reading the full audio file during scanning.
- **iOS/macOS Photos:** PhotoKit exposes the Photos library, not the general system Music library. Audio not exposed as a Photos asset must be imported through the user-facing file picker. Limited Photos permission is respected.
- **Windows/Linux and authorized macOS folders:** users choose a folder/drive through the native picker. Known audio extensions (MP3, M4A, AAC, FLAC, WAV, OGG, OPUS, WMA, MIDI, AIFF and related types) are indexed from those roots.
- **Web:** browser sandbox rules apply. Imported items persist in browser-managed storage for the same profile/Origin; the app cannot silently enumerate the whole computer or drive tree.

## Persistent library and incremental startup

Library records, stable source IDs/paths, source modification timestamps and thumbnails are stored in the local Hive library. Startup restores the saved collection before the background reconciler runs, so unchanged media is not copied or inserted as a new record on every launch. MediaStore/PhotoKit IDs, content URIs and normalized paths are also used to merge legacy duplicates. Migration preserves favorites, hidden state, play counts, last-played timestamps and existing previews.

### Android / iOS / macOS device library

1. The app asks for the platform media permission and reads a lightweight fingerprint from the all-assets path: asset count plus its latest modification timestamp.
2. If the fingerprint matches the last successfully committed fingerprint, automatic startup skips asset pagination entirely.
3. If the fingerprint changed, or PhotoManager reports a media-library change, a debounced pass queries only a short create/update overlap from the last successful watermark.
4. Stable asset IDs are matched before title, bytes or thumbnails are requested. Unchanged assets are skipped; new/changed assets are inserted or updated once.
5. The collection is saved before the scan watermark/fingerprint is advanced. A failed persistence operation therefore remains eligible for retry.

A one-time Android audio reconciliation is retained for libraries created by older builds that may have indexed photos/videos but missed audio. Existing audio IDs are matched before insertion, so the reconciliation does not create duplicates. On iOS/macOS, Photos is not a substitute for the system Music library; select external audio files manually.

### Windows / Linux / macOS selected folders

The app stores user-approved root paths. On first run, the native folder picker is shown; the user can select a parent directory or drive root so nested folders are traversed recursively. While the application is open, it watches those roots and coalesces events before inspecting only the changed file or changed directory. Windows uses recursive directory watchers. Linux uses one non-recursive inotify-backed watcher for each directory because Dart's Linux `Directory.watch` does not provide recursive watching. macOS sandbox access may require a native security-scoped bookmark to restore permission after process restart; when the saved root cannot be accessed, the user must grant it again through the picker in this build. Linux directory watchers are registered during the same startup metadata traversal, and event bursts are reconciled in one batched transaction.

At startup the app still enumerates names and performs lightweight `stat` checks (size and modification time) in saved roots, because changes may have happened while the process was closed. This reconciliation is metadata-only for unchanged files: it does not read their content bytes, re-import their records, or rebuild their thumbnails. Files modified while the app is closed are updated once. Unsupported, missing or revoked roots are reported or silently deferred during background startup; no protected directory is scanned without user selection.

Filesystem notifications are best-effort. Network mounts, virtual filesystems, permission changes and OS watcher limits can drop or coalesce events; the next startup metadata reconciliation and the manual refresh action are the recovery path. See the [Dart `Directory.watch` platform notes](https://api.flutter.dev/flutter/dart-io/FileSystemEntity/watch.html).

### Web browser

Previously imported media persists in browser storage for the same Origin and browser profile and is restored from Hive/IndexedDB on subsequent launches. Browsers do not provide a portable silent whole-disk watcher or unattended folder selection; new or changed files must be selected/imported again through browser UI. The app does not claim automatic access to the entire computer or unselected browser folders.

## Album and group counts

Album cards show the number of visible library entries belonging to that album. Group cards sum the visible entries of their child albums. The count is independent from the current search text and preview filter, so searching inside a collection does not make the saved library count appear to change. An empty group is not fabricated to represent albums without a group; those albums remain in the ordinary album collection when group navigation is enabled, and all albums are shown directly when grouping is disabled.

## Permissions, persistence and recovery

Permission denial, limited access, revoked access, missing source files and inaccessible paths must result in a localized status. The user can re-request permission from Settings or the system settings flow. Trash and restore behavior is platform-specific; use the app trash for managed desktop files and the system media APIs where supported.

## Viewport-scoped preprocessing and resource limits

Device scans use pages of 60 assets and remain metadata-only. Existing media IDs and timestamps are matched before title or thumbnail work. Preview processing is viewport-only: only cards built inside the active list/grid viewport request image/video/audio previews. Scroll cache extent is zero so nearby off-screen cards do not start decoder work. Navigating away cancels the page session; queued work is removed and an in-flight platform call may finish, but its stale result is discarded. During audio/video playback, video opening/buffering or app background, preview jobs do not start. Audio playback uses cached cover art; only if no cover is cached does the active player perform one bounded lookup. Foreground worker limits while idle remain Web=1, Android/iOS=2 and desktop=3.

When any primary or independent video opens, plays or buffers, queued preview work pauses and resumes when playback priority is released. Buffering/application background pauses the whole queue. Native work already inside a decoder or filesystem API does not have a universal forced-cancel interface; its result is rejected by the session token when the call returns.

Preprocessing means attempting to generate a thumbnail/frame/embedded cover, not transcoding or reading every complete media file. Local raster images and browser-imported images are attempted within a 32 MiB source cap; SVG and remote URLs remain lazy. Browser video Blob imports are attempted up to 48 MiB. Native audio artwork comes from media metadata; Web extraction supports embedded MP3/FLAC pictures with a 32 MiB source cap and 8 MiB artwork cap. Unsupported codecs/formats, unavailable permissions, missing embedded artwork and oversized sources can retain a placeholder; the media record is never deleted because preview generation failed. Generated previews are persisted with a five-second debounce and do not trigger full album/sort recomputation for each result.

Desktop folder traversal is streamed and can skip unchanged subtrees using persisted directory snapshots, with a deeper metadata audit at most every 24 hours and on manual refresh. Folder indexing remains metadata-only. Full-disk access is never assumed.


## Windows protected directories and partial access

Desktop directory indexing walks one directory at a time with `followLinks: false`; it does not use a single recursive `Directory.list` call. Known protected Windows volume/system directories (including `System Volume Information` and `$RECYCLE.BIN`) are excluded when found below the selected root. An access-denied or disappeared child directory is counted and skipped locally so sibling folders continue to scan. When any subtree could not be inspected, the directory snapshot is not committed; a later run can retry that subtree instead of treating a partial scan as complete. The user-selected root itself is still validated normally.

On Windows, protected system directories such as `System Volume Information` and `$RECYCLE.BIN` are excluded from recursive indexing. A folder- or file-level access error is isolated to that entry and does not stop sibling traversal. Any access error prevents committing that run's directory snapshot, so a later scan can retry the incomplete subtree.

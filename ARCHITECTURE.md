# Architecture and local backend

## Architecture at a glance

AmitarGalleryPlayer is a **local-first Flutter application**, not a hosted client/server product. The word *backend* in this repository refers to the on-device data, storage, file, and media-engine services. No cloud API, user account, remote database, or multi-device sync service is included.

```text
Flutter UI (Gallery / Media / Albums / Player / Trash / Settings / About)
                              |
                       AppController
                (state, commands, validation)
                   /          |          \
                  /           |           \
          Persistence     Media services   Platform adapters
          Hive CE         media_kit         photo_manager
          SharedPrefs     VideoController  file_picker
          Browser store   FFmpeg Kit        path_provider / IO
                  \           |           /
                   \          |          /
                     Platform capability gates
           Android | iOS | Windows | macOS | Linux | Web
```

## Presentation layer

- `AmitarGalleryPlayerApp` owns application startup, theme/localization and the shared controller.
- `MainShell` owns the destination shell and keeps destination state alive while switching pages.
- Gallery, Media and Albums are separate views over one shared library; they do not maintain competing copies of the collection.
- `PlayerPage` presents the active media with controls selected by media kind. The independent workspace owns separate players/controllers for its panes.
- User-visible strings are bilingual and follow the current locale direction (Persian RTL, English LTR).

The main implementation is intentionally kept in `lib/AmitarGalleryPlayer.dart` for this release. Platform-only browser interop is isolated in `web_media_source_web.dart` and `web_media_source_stub.dart`. Native MPV property inspection is isolated in `services/playback_diagnostics_io.dart` and selected through `dart.library.io`; Web selects `services/playback_diagnostics_stub.dart` and reports only browser-managed playback state because private browser decoder metrics are not exposed. Local SVG paths are read as bounded bytes only after the owning page is active and rendered with `SvgPicture.memory`, avoiding the incompatible native/Web `File` types used by `SvgPicture.file`.

## Application/controller layer

`AppController` is the shared command and state coordinator. It owns the media library, trash, albums/groups, playback queue, search/sort preferences, playback state, scan roots, settings and status/error reporting. It subscribes to playback-engine streams and serializes collection/settings writes to avoid out-of-order asynchronous saves.

Important model boundaries:

- `MediaEntry` stores stable identity, source reference, kind, metadata, timestamps, playback counters, favorites and bounded thumbnail data.
- `AlbumRecord` and `AlbumGroupRecord` store organizational metadata independently from the media file.
- `MediaControlPolicy` gates actions according to `MediaKind`; image-only, video-only and audio-only controls are not mixed.
- `WorkspaceWindowLayout` computes normalized pane geometry and clamps windows to the workspace bounds.

## Persistence and recovery

| Data | Store | Behavior |
|---|---|---|
| Library and trash records | Hive CE box `amitar_gallery_player_library` | JSON-compatible records; per-entry decode failures are skipped without discarding healthy entries |
| Albums and album groups | Same Hive CE box | Saved with the collection state |
| Playback queue | Same Hive CE box | Stable media IDs; invalid/deleted IDs are pruned on restore |
| Browser-selected media bytes | Hive CE browser store / IndexedDB-backed implementation | Stored bytes are referenced by app-managed IDs; temporary Blob URLs are recreated for playback and released when no longer needed |
| Theme, locale, sort and player settings | `SharedPreferencesAsync` | Lightweight values with bounded/defaulted parsing |
| Desktop scan roots | SharedPreferences | Only paths explicitly selected through the system picker are stored |

On native targets Hive CE uses the application-support directory returned by `path_provider`. On Web it initializes the browser-backed store and does not attempt to use a filesystem path. A one-time compatibility migration reads legacy collection values from SharedPreferences and writes them to the Hive CE collection box.

The data layer is local to the current installation. It is not a backup/sync product: deleting the app's private storage or clearing browser site data can remove local records. Users should keep their own file backups for important media.

## Media services

- **Native playback:** `media_kit`, `media_kit_video` and the `media_kit_libs_video` bundle. The project deliberately avoids adding a second audio-only native library bundle.
- **Browser playback:** browser media APIs, object URLs and browser codec support. A local filesystem path is never treated as a valid browser media URL. Browser decoder internals are not queried from Dart; the diagnostics stub reports the browser-managed boundary rather than inventing hardware-decoder statistics.
- **Library access:** `photo_manager` for OS media libraries where supported; `file_picker` for user-mediated file/directory selection; `path_provider` and filesystem adapters for app-managed files.
- **Image editing:** `pro_image_editor`, plus raster/SVG libraries for supporting operations.
- **Native audio/video export:** `ffmpeg_kit_flutter_new_full` on supported native targets. Output is written as a new managed file, verified to exist and be non-empty, then registered in the library; the original source remains unchanged.
- **Metadata:** `media_metadata` where the platform, source and container format permit reading/writing tags. When embedded writing is unavailable, metadata changes remain in the app's library record and the UI reports the distinction.

## Import, scan and delete safety

Imports are staged on platforms that require a temporary local file, cleaned in `finally`, and committed to the library only after the required read/metadata steps complete. Thumbnail/preview budgets and scan item caps bound memory use. Folder scanning is user-authorized and does not follow symbolic links. Android/iOS media enumeration is permission-aware. Browser file access stays within browser selection and storage APIs.

Trash and deletion operations distinguish an app-managed file from a reference to a media item owned by the OS. Cross-volume moves use copy-then-delete with rollback if the copy fails. OS-managed Android trash is not represented as if it had been permanently deleted by the application.

## Platform capability boundaries

| Capability | Android | iOS | Windows | macOS | Linux | Web |
|---|---:|---:|---:|---:|---:|---:|
| OS media library scanning | Yes, permission-based | Yes, permission-based | No; selected folders | Photos/user-selected folders | No; selected folders | No |
| User-selected file import | Yes | Yes | Yes | Yes | Yes | Yes |
| Native media_kit playback | Yes | Target build dependent | Yes | Yes | Yes | No; browser media stack |
| Browser media element playback | No | No | No | No | No | Yes |
| Native FFmpeg audio/video export | Package/ABI dependent | Package/ABI dependent | Package/ABI dependent | Package/ABI dependent | Package/ABI dependent | No |
| Advanced image editor | Package-supported | Package-supported | Package-supported | Package-supported | Package-supported | Package-supported, browser limits apply |

A platform host being generated by Flutter does not itself prove that all plugin binaries are available for it. CI builds each target on its supported operating-system runner. Browser codec support, hardware decoding, native FFmpeg encoders and OS media permissions remain target-specific.

## Error handling and diagnostics

Startup exceptions are forwarded to Flutter's error reporting and shown through a startup failure surface. Uncaught asynchronous failures are emitted to debug diagnostics. Feature operations report localized errors/status through the controller. A damaged collection item is isolated where possible; operations that cannot safely continue fail without pretending that the underlying file was changed.

## Extension points

The current app intentionally has no remote backend. A future cloud-sync feature should be designed as a separate, opt-in service with authenticated APIs, conflict resolution, encryption/key management, deletion semantics, user export and an explicit data-retention policy. It must not silently upload media or reinterpret the local Hive store as a cloud database.

## System media session

`MediaSessionCoordinator` publishes one process-wide media session. It follows the primary player or the MDI pane with audio focus, serializes platform updates, rejects stale metadata/actions by generation, and tears down subscriptions when ownership changes. This is an adapter layer, not a remote server or cloud backend. OS/browser surfaces and background lifecycle remain host-controlled; see [System media controls](MEDIA_SESSION_GUIDE.md).

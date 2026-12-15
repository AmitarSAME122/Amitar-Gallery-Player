<p align="center">
  <img src="assets/AmitarGalleryPlayer.png" alt="AmitarGalleryPlayer logo" width="112" />
</p>

<h1 align="center">AmitarGalleryPlayer</h1>
<p align="center"><strong>One library. Every memory. A fluid media workspace.</strong></p>
<p align="center">An offline-first, cross-platform photo, video and audio library built with Flutter.</p>

<p align="center">
  <img src="https://img.shields.io/badge/Cross--Platform-Windows%20%7C%20macOS%20%7C%20Linux%20%7C%20Android%20%7C%20iOS%20%7C%20Web-2ea44f?style=for-the-badge&logo=flutter&logoColor=white" alt="Cross-Platform" />
</p>

[English](README.md) · [فارسی](README.fa.md) · [Latest maintenance report](RELEASE_REPORT_FA_2026-12-12.md) · [UI and personalization patch report](POLISH_REPORT_FA_2026-12-12.md)

<p align="center">
  <a href="presentation/AmitarGalleryPlayer_Poster_FA_A3.pdf">A3 project poster</a> ·
  <a href="ICON_POLICY.md">Icon policy</a> ·
  <a href="LICENSE">MIT source license</a>
</p>

### Project poster previews

<table>
  <tr>
    <td width="50%"><img src="presentation/AmitarGalleryPlayer_Poster_FA-EN_A3_300dpi_Preview_1.png" alt="Bilingual project poster preview 1" /></td>
    <td width="50%"><img src="presentation/AmitarGalleryPlayer_Poster_FA-EN_A3_300dpi_Preview_2.png" alt="Bilingual project poster preview 2" /></td>
  </tr>
</table>

Created by **Seyed Amir Mohammad Emami**.

AmitarGalleryPlayer brings image, video and audio collections into one responsive application. It combines a permission-aware media library, albums and groups, search, editing and export tools, playback queues, and a dedicated large media workspace. The app is designed to keep the library and its metadata on the user's device; it does not require an account or a hosted application server.

## Features

- **One shared library:** Gallery and Media views operate on the same collection and stay synchronized after imports, edits, moves and deletes.
- **Organization:** albums, album groups, hidden collections, favorites, recent items, sorting and a stable playback queue.
- **Search:** normalized Persian/Arabic text, regular search, filters and advanced criteria.
- **Collection layouts:** persistent List, Grid, Tiles and Masonry modes for Gallery albums/groups, the flat Media collection and album details.
- **Image workspace:** large image viewing, focal-point zoom (1×–6×), bounded pan, fit/reset, rotation, effects, export and advanced editing. Toolbar, touch and keyboard zoom share one transform so changing scale does not discard the current image position.
- **Image navigation:** previous/next actions share the player auto-hide layer and reappear with other controls on touch or pointer activity.
- **Video player:** native media playback, timeline, seeking, speed, volume, subtitle/audio track selection, frame capture and native export tools.
- **Audio player:** artwork, timeline, queue, speed, volume, pitch where supported, track/output options and native export tools. Audio MDI panes each own a player, seek timeline, playback speed and volume; only the focused pane is audible and owns the system media session.
- **Player workspace:** large responsive playback surface, fullscreen and an in-app multi-pane workspace for images, videos and audio with independent player lifecycles, per-pane audio focus and independent audio volume.
- **Library maintenance:** import, metadata updates where supported, rename, move, trash, restore and export.
- **Persistent, incremental discovery:** Hive library records are restored before scanning. Stable PhotoManager/MediaStore IDs and normalized file paths reconcile existing entries and merge legacy duplicates without losing favorites, hidden state, play counts or cached previews. Android system-library startup checks a lightweight all-media fingerprint and skips paging when unchanged; change notifications and bounded create/update queries process only new or changed records. Desktop roots selected by the user are recursively reconciled, including deeply nested subfolders. The last-check time and added/updated/skipped summary are persisted locally and available from the Library status action in the navigation menu.
- **Album counts and source paths:** every album card reports its visible media total plus photo/video/audio breakdown; the album title is the containing folder name, while its full source path and totals are available from Album information.
- **Background folder monitoring:** Windows/macOS recursive watchers and Linux per-directory watchers reconcile changes while the app is open. Startup compares path, size and modification metadata; unchanged file bytes and thumbnails are not re-imported or rebuilt.
- **Localization and themes:** Persian RTL and English LTR, system/light/dark themes from the header appearance menu, contextual Settings/sun, Settings/moon or Settings/day-night indicators, a clear `FA`/`EN` language switch, selectable color palettes, adaptive surfaces and adjustable platform-aware application text sizing. Transport controls, menus, sliders, dialogs, settings, edit sheets and image-editor UI follow the active ColorScheme.
- **Viewport-only preview preprocessing:** image/video/audio preview jobs are created only by cards built in the active page viewport; the hidden whole-library warmup is removed and list/grid/Masonry scroll cache extent is zero. Navigating away cancels queued work for the previous page and discards stale results after an in-flight native/browser API returns. New preview work pauses during video or audio playback, buffering and app background. Audio playback uses the persisted cover when ready; only a missing cover triggers one bounded extraction for the selected audio item at playback start. Preview generation remains best-effort within documented file-size and codec limits; unsupported files keep their media records and use placeholders.
- **Large-library performance:** sorted media and album groupings are cached and invalidated only at actual library/album mutation sites. Ordinary playback, volume and transient UI notifications do not trigger a full sort/group pass. Preview cache writes are debounced and image decoding is kept off the folder-indexing path.
- **Keyboard shortcuts:** Ctrl/Command + Shift + 1…6 navigates the six main pages. Player shortcuts include Space/K, J/L, arrows, N/P, M, brackets, F/F11, Esc, R, +/−/0 and Home/End; image/video zoom support +/− and reset with 0; Ctrl/Command + Arrow pans a zoomed image or video (Shift increases the step); F1 opens the help sheet. Text inputs keep normal key behavior.
- **Resilient local state:** serialized settings and collection state, safe defaults for malformed records, staged imports and user-visible error reporting.

## Application architecture

The multi-pane workspace is an in-app MDI surface, not a promise of separate native desktop windows.

The application uses a local-first architecture. The Flutter presentation layer is backed by a shared `AppController`, which coordinates domain state, persistence, file operations and playback. Hive CE stores library records, albums, groups, trash and the playback queue; SharedPreferences stores lightweight settings. Native targets use the application-support directory, while Web uses browser storage. `media_kit`/libmpv provides native playback; Web playback is delegated to the browser media stack. Native audio/video transcoding uses FFmpeg Kit and is intentionally unavailable on Web.

There is **no remote API server, account service or multi-device cloud synchronization** in this release. See [Architecture](ARCHITECTURE.md), [Performance guide](PERFORMANCE_GUIDE.md), [Player zoom and input guide](PLAYER_ZOOM_AND_INPUT_GUIDE.md) and [Platform compatibility](COMPATIBILITY_FA.md) before assuming a capability exists on every target.

## Library startup and incremental refresh

The library is local-first: persisted records are loaded from Hive before background reconciliation begins. Reopening the app does not intentionally import the same media again.

| Source | Startup/change strategy | Scope and limitation |
|---|---|---|
| Android MediaStore | If the all-assets count and latest modification fingerprint are unchanged, the app skips asset pagination. Otherwise it queries a short create/update overlap and matches stable MediaStore IDs before title or thumbnail work. A one-time audio reconciliation handles libraries imported by older app versions. | Requires the Photos/Videos/Audio permissions granted by Android. The app does not bypass scoped-storage rules. |
| iOS/macOS Photos | PhotoKit assets are matched by stable IDs and modification metadata; PhotoManager change notifications request a debounced incremental pass. | Photos permission may be limited. PhotoKit is not a general Music-library API; use the file picker for audio outside Photos. |
| Windows/Linux/macOS folders | The app watches user-approved roots while running, then reconciles path/size/mtime metadata at startup to find changes made while closed. Unchanged bytes are not read and existing records are not inserted again. | Only folders explicitly selected by the user are included. Network/virtual filesystems may not deliver reliable watcher events; the next metadata pass or a manual refresh is the fallback. |
| Web | Imported entries persist in browser-managed storage for the same browser profile and Origin. | Browsers do not grant silent whole-disk access. Files/directories must be selected or re-authorized through browser controls. |

This follows the user experience of an incremental gallery rather than repeating a full content import. Desktop startup may still enumerate names and lightweight file metadata so it can discover changes that happened while the process was closed; this is not a byte-level re-import or thumbnail rebuild of unchanged files. The exact native notification and filesystem-watch behavior depends on the operating system. See [Media library scanning](MEDIA_LIBRARY_SCAN_GUIDE.md) and [اسکن کتابخانه](MEDIA_LIBRARY_SCAN_GUIDE_FA.md).

## System media controls and background playback

When enabled in Settings, one system media session follows the primary player or the MDI pane with audio focus. The app publishes media metadata, playback state, seek and transport actions; system controls are routed back to that player. Android uses the plugin foreground media service and requests notification permission on Android 13+ when the session is activated. iOS uses the playback audio session and the `audio` background mode; Windows exposes SMTC in the system media/volume surface, macOS exposes Now Playing controls, Linux exports MPRIS 2 over the session bus, and supported browsers use the Web Media Session API.

The app cannot force a universal popup, banner, taskbar flyout or exact screen position: Android notification policy, OS/user settings and browser behavior select the presentation. Browser sessions are limited by page lifecycle and supported browser APIs; force-quitting an app or closing a browser can end playback. See [System media controls guide](MEDIA_SESSION_GUIDE.md) and [راهنمای کنترل رسانهٔ سیستم](MEDIA_SESSION_GUIDE_FA.md).

## Browser media storage and playback

Web imports are selected through the browser file picker and stored in browser-managed storage, subject to the configured 256 MiB per-file application limit and the browser quota. Playback uses temporary Blob URLs and the browser media element; codec availability depends on the browser/OS combination. Native FFmpeg audio/video transcoding is not available on Web.

## Supported targets and boundaries

| Target | Library access | Playback | Media editing/export |
|---|---|---|---|
| Android | Permission-aware system media library and file picker | Native media engine | Image editing and native audio/video export, subject to codecs and permissions |
| iOS | Permission-aware Photos library and file picker | Native media engine when the iOS target is built | Image editing and native export subject to iOS framework/package support |
| Windows | User-selected folders/files | Native media engine | Image editing and native audio/video export when packaged binaries support the format; bundled FFmpeg target is x64 |
| macOS | Photos/files selected by the user | Native media engine | Image editing and native export subject to OS and binary support |
| Linux | User-selected folders/files | Native media engine; host libmpv runtime required | Image editing and native export when required libraries/codecs are available; bundled FFmpeg target is x86_64 |
| Web | Browser file picker and browser storage | Browser media element and browser codecs | Image editing; native FFmpeg audio/video transcoding is not available |

A recognized filename extension is not a guarantee that a particular OS/browser can decode its codec. Web access is limited by the browser sandbox, file-picker permissions, storage quota and CORS rules. The application does not silently scan a user's entire filesystem. Full details are in [Supported formats](SUPPORTED_FORMATS.md) and [Platform compatibility](COMPATIBILITY_FA.md).

## Windows installer and portable release

Install the Visual Studio C++ ATL component required by the Windows secure-storage plugin, then run `flutter build windows`. The CMake install phase first creates `dist/AmitarGalleryPlayer-1.0.0-Windows-x64-Portable.zip` containing the complete Flutter Release bundle. When Inno Setup 6/7 `ISCC.exe` is available, it also creates `dist/AmitarGalleryPlayer-1.0.0-Windows-x64-Setup.exe`; a missing compiler or failed installer compile does not prevent the portable ZIP or Flutter build from succeeding. The installer deploys the same complete bundle and creates a Start Menu shortcut, with an optional desktop shortcut. The Runner and installer use the same multi-resolution Windows ICO. Installer diagnostics are written to `build/windows/installer/installer-build.log`.

## Requirements

- Flutter stable **3.50.2 / Dart 3.14.2** or newer; CI currently pins Flutter **3.50.3 / Dart 3.14.3**.
- Python 3 for platform bootstrap and build tooling.
- **Android builds:** JDK 21, Android SDK and the Android command-line/build tools.
- **Windows desktop builds:** x64, Visual Studio with the C++ desktop workload, Windows SDK, CMake tools and the optional C++ ATL component required by Windows secure storage.
- **Linux desktop builds:** x86_64 only; Clang, CMake, Ninja, GTK, libmpv, JSON-GLib and libsecret development/runtime packages. A Secret Service provider (GNOME Keyring/KWallet) must be available in the desktop session for secure app-lock storage.
- **Apple builds:** a supported macOS host with Xcode and CocoaPods; iOS signing requires the publisher's Apple credentials.

Android toolchain pins: AGP 9.3.1, Gradle 9.5.0 and JVM target 21. The app uses AGP 9 built-in Kotlin rather than applying the legacy app-level Kotlin Gradle Plugin. Project build scripts do not change the developer's global Java or shell settings. Select JDK 21 for Flutter/Gradle using your own environment or Flutter's `flutter config --jdk-dir <jdk-21-home>` setting.

## Get started

```bash
git clone https://github.com/AmitarSAME122/Amitar-Gallery-Player.git
cd Amitar-Gallery-Player
python3 tool/bootstrap_platforms.py
flutter pub get
dart run flutter_launcher_icons
python3 tool/verify_platform_icons.py
flutter run
```

On Windows, use `python` instead of `python3` if that is the installed command. The stable `lib/main.dart` entrypoint delegates to `lib/AmitarGalleryPlayer.dart`; the named application source is never replaced by a Flutter template. Use `flutter run -d chrome` and `flutter build web --release` for Web. If a previous `flutter create .` replaced `lib/main.dart` with Flutter's counter demo, repair the bridge before running or building:

```bash
python tool/ensure_flutter_entrypoint.py
flutter pub get
flutter run -d chrome
flutter build web --release
```

`tool/run_web_chrome_windows.bat` and `tool/build_web_windows.bat` perform the entrypoint repair automatically. Re-run `python tool/bootstrap_platforms.py` to generate any missing platform host folders; this creates host scaffolding but does not install the platform SDKs or signing tools.

The repository deliberately contains no absolute VS Code settings or machine-specific SDK paths. Open the project in VS Code with the Dart and Flutter extensions installed; the checked-in launch/tasks files use SDK commands available on `PATH`.

## Validate locally

```bash
python3 -m unittest discover -s tool -p 'test_*.py' -v
python3 tool/check_release_version.py
flutter pub get
python3 tool/validate_source_contracts.py --require-resolved-editors
dart format --output=none --set-exit-if-changed lib test
flutter analyze --fatal-infos
flutter test --reporter expanded
```

Commit the resulting `pubspec.lock` after local dependency changes. On branch CI, a guarded bot job persists the exact lockfile resolved by the successful build run. Do not hand-edit package versions or lockfile checksums. Every target build uses that exact tested lock and strict source/dependency validation.

## Build

Build commands run from the repository root:

```bash
python3 tool/build.py android
python3 tool/build.py web
flutter build windows
python3 tool/build.py linux
python3 tool/build.py macos
python3 tool/build.py ios
```

A native target can only be built on a supported host (for example, Apple targets require macOS/Xcode). Android builds verify the Gradle Wrapper and the selected JDK 21 before invoking Gradle. `tool/build.py all` builds the targets supported by the current host. Outputs and per-artifact SHA-256 manifests are written to `dist/`.

## Package mirrors

There is no single public mirror URL that speaks every package manager's protocol. Use a repository manager with a separate remote/virtual repository per ecosystem, or configure each client individually. For Flutter values and examples for Python, Node, Go, Rust and Maven, see [Package mirrors](PACKAGE_MIRRORS.md) and [آینه‌های بسته](PACKAGE_MIRRORS_FA.md). Mirror URLs are optional and should be set only in the current shell or the developer's own environment—not committed as machine settings.

## Documentation

- [System media controls](MEDIA_SESSION_GUIDE.md) / [راهنمای کنترل رسانهٔ سیستم](MEDIA_SESSION_GUIDE_FA.md)

- [Architecture and local backend](ARCHITECTURE.md)
- [Repository structure and source-retention policy](REPOSITORY_STRUCTURE.md)
- [GitHub publishing guide](GITHUB_PUBLISHING_GUIDE.md) / [راهنمای انتشار فارسی](GITHUB_PUSH_GUIDE_FA.md)
- [Package mirrors](PACKAGE_MIRRORS.md) / [آینه‌های بسته](PACKAGE_MIRRORS_FA.md)
- [Build guide](BUILD_GUIDE.md) / [راهنمای ساخت](BUILD_GUIDE_FA.md)
- [Dependencies](DEPENDENCIES.md)
- [Media editing](MEDIA_EDITING_GUIDE.md) / [راهنمای ویرایش رسانه](MEDIA_EDITING_GUIDE_FA.md)
- [Media library scanning](MEDIA_LIBRARY_SCAN_GUIDE.md) / [راهنمای اسکن کتابخانه](MEDIA_LIBRARY_SCAN_GUIDE_FA.md)
- [Localization](LOCALIZATION_GUIDE.md) / [راهنمای بومی‌سازی](LOCALIZATION_GUIDE_FA.md)
- [UI/UX guide](UI_UX_GUIDE.md) / [راهنمای رابط کاربری](UI_UX_GUIDE_FA.md)
- [Supported formats](SUPPORTED_FORMATS.md) / [فارسی: قالب‌های پشتیبانی‌شده](SUPPORTED_FORMATS_FA.md)
- [Compatibility matrix](COMPATIBILITY_FA.md)
- [Security](SECURITY.md), [Contributing](CONTRIBUTING.md) and [Release checklist](RELEASE_CHECKLIST.md)

## Release and signing

The application version is `1.0.0+1`. GitHub Actions runs check-only Dart formatting, static analysis, Python tooling tests, Flutter tests and target builds. After every target build succeeds on a branch push, a guarded bot job persists the exact resolved `pubspec.lock` and refreshes `SHA256SUMS.txt`; it does not apply Dart formatting or analyzer fixes to application source. Android publisher signing is optional for branch/PR QA builds, which may use the ephemeral debug key. Version-tag releases are blocked unless all four `AMITAR_ANDROID_*` repository secrets are configured; a debug-signed package is never published as a version release. Apple signing and notarization require publisher-managed certificates and provisioning; the current CI Apple outputs are explicitly unsigned validation artifacts, not installable App Store releases.

## License

The application source is released under the MIT License. Third-party packages retain their own licenses; review [LICENSE](LICENSE) and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).


### Collection layouts and shortcuts

Albums, media collections and album details support persisted List, Grid, Tiles and Masonry layouts. The player exposes keyboard shortcuts with `F1`; the shortcut reference is documented in `UI_UX_GUIDE.md`. Player overlays and the image editor follow the active light/dark/system theme.

Codec support depends on the target backend: native playback uses the packaged libmpv stack; Web relies on browser codecs. See `SUPPORTED_FORMATS.md` before claiming a particular profile or encoder is available on every platform.

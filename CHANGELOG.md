## 2026-12-15 — Windows Release installer/MSBuild repair

- Quote Inno Setup preprocessor path definitions as string literals, so project, Release bundle and output paths containing spaces (including `D:\New folder6\...`) remain intact.
- Harden the CMake install hook: validate installer inputs and Release bundle candidates, discover Inno Setup 6/7 across PATH and standard install locations, print actionable diagnostics and check the generated Setup EXE.
- Set `CMAKE_POLICY_DEFAULT_CMP0175=OLD` before Flutter/plugin subdirectories so plugin-local `cmake_minimum_required(VERSION 3.14)` does not unset the legacy behavior; verified with a CMake 3.31 nested-plugin regression probe.
- Add a path-with-spaces integration test that runs the real CMake install script against a compiler stub and validates each preprocessor define as one quoted argument.

## 1.0.0+1 — 2026-12-15

- Isolated recursive folder scanning per directory; protected Windows volume folders are skipped and access-denied subtrees no longer abort sibling traversal. Incomplete folder snapshots are retained for retry.
- Rebuilt the Windows ICO from the project logo with 16/24/32/48/64/128/256 px frames and verify the Runner copy byte-for-byte.
- Wired Inno Setup compilation into CMake's Release install phase so `flutter build windows` produces the installable Setup EXE as part of the same command (Inno Setup 6 or 7 remains a host prerequisite).

## 2026-12-15 — persistent library reconciliation, whole-library preview warmup and Windows installer

- Restore the Hive library before discovery; merge legacy duplicate records by stable PhotoManager ID, content URI or normalized local path while preserving user metadata and cached previews. Device-library reconciliation remains fingerprint/watermark based and folder roots use persisted directory snapshots.
- Reconcile OS permission state on resume, including limited Photos selection changes. Android MediaStore indexes image/video/audio collections when the corresponding permissions are granted; Apple Photos APIs and browser sandbox rules remain platform-bounded.
- Add a bounded whole-library image/video/audio preview warmup. It interleaves media types, batches work and yields between batches; background preprocessing uses one idle worker and is suspended during video opening/playback/buffering and app background. Cancelled page runners wake even when parked behind playback priority and cannot mutate a replacement collection.
- Correct ID3v2.2 PIC artwork extraction to skip the encoding-specific description terminator and restrict the embedded image to its frame boundary.
- Windows Runner now uses the same project ICO as the installer. The Windows packaging command emits only a versioned Inno Setup installer; missing Inno Setup is an explicit build error rather than silently falling back to a portable bundle. ATL preflight includes the missing `atlstr.h` dependency.
- Update bilingual media-scan, performance and build guides with platform permission boundaries, preprocessing caps and installer requirements.
- Validation: Python tooling, static contracts, checksum and version checks are run for this source bundle. Dart/Flutter analysis, widget tests, macOS/iOS builds and Windows installer compilation require their native SDK/toolchains and are not claimed as executed in this Linux packaging environment.

## 2026-12-14 — Flutter Web compile-boundary and documentation consistency repair

- Moved MPV-specific `NativePlayer.getProperty` inspection out of the shared application entrypoint into `playback_diagnostics_io.dart`, selected only when `dart.library.io` is available. Web selects a browser-safe stub and reports the browser-managed decoder boundary without referencing native-only types or inventing decoder statistics.
- Replaced `SvgPicture.file(universal_io File)` with a maximum-8-MiB bounded streaming read and `SvgPicture.memory(Uint8List)`. The file read is created only after the owning page session is active; Web uses its browser image pipeline and does not resolve a local `dart:io` path.
- Tightened preview Future maps to in-flight de-duplication only. Completed Futures are removed on both success and failure while bounded preview bytes remain in the library record/cache, avoiding a redundant retained copy.
- Updated exact image/video/audio extension documentation and subtitle-picker lists in Persian and English, including the distinction between extension recognition, preview decoding, playback, editing and export. Added regression tests that compare both language lists directly with the source classifiers.
- Unified current About-link typography at 9.5 logical pixels; corrected historical navigation text so the Player-only auto-hide contract remains authoritative.
- Validation: 359 Python tooling tests, 354 passed, 5 skipped, 0 failed; Python byte-compilation, source-contract validation, release-version validation and 227 canonical SHA-256 entries passed. Flutter/Dart CLI is not installed in the packaging environment, so actual Chrome compilation, Flutter analyzer/widget tests and six-target builds remain unverified.

## 2026-12-14 — final Player-only navigation and page-scoped lazy preprocessing correction

- Final navigation contract: only the Player destination compacts/fades shell navigation. Mobile uses the bottom bar (50 logical pixels of content, 52 including its margin; 42 in compact landscape) with a 9-pixel reveal handle. Wide desktop/Web uses a 62-pixel side rail that slides and fades off-canvas. Interaction reveals the relevant navigation; it hides after 7 seconds on compact/mobile and 5 seconds on desktop/Web. Albums, Gallery, Trash, Settings and About retain their normal navigation. Fullscreen hides shell navigation.
- `MainShell` now assigns an activation session to only the selected `IndexedStack` destination. Navigation invalidates the old session, removes its queued thumbnail waiters and causes late in-flight I/O/decoder results to be discarded. Inactive thumbnail, image-viewer and audio-artwork builds do not construct image providers or decode cached bytes.
- Library indexing stays metadata-only. Local raster previews use Flutter's lazy file ImageProvider with `cacheWidth: 420`; PhotoManager, remote and SVG paths are loaded only for cards in the active page viewport/cache extent. Preview results update the live library, sorted list and album projection in place, and are persisted in a debounced batch.
- Queue policy now gives every opening, playing or buffering video strict ownership of the media pipeline: queued thumbnail decodes, frame extraction and embedded-audio-artwork jobs pause on all targets. Visible local raster images still render lazily through the direct ImageProvider path. Buffering or app background pauses every queued preview job. Metadata scan batches yield during video playback. Idle concurrency remains Web=1, Android/iOS=2, desktop=3, with decoder-heavy jobs serialized to one.
- The About repository URL uses 9.5 logical pixels and line height 1.12. The section heading and surrounding text styles are unchanged.
- The documented Samsung Galaxy / KMPlayer workflows are treated as interaction references only; this app keeps its own cross-platform controls and backend/codec boundaries. See `PLAYER_ZOOM_AND_INPUT_GUIDE.md` and `SUPPORTED_FORMATS.md`.
- Validation after this correction: 344 Python tooling tests, 339 passed, 5 skipped, 0 failed; 219 canonical SHA-256 source entries verified. Flutter/Dart CLI is not installed in this packaging environment, so Dart formatting/analyzer, Flutter widget tests, native builds and physical-device FPS tests are not claimed as completed.

## 2026-12-14 — mobile playback priority and reliable auto-hide interaction repair
- Keep player chrome pinned for open speed/volume/advanced PopupMenu routes and mobile information sheets using independent pin reasons; compact/mobile controls now receive a 7-second idle grace (5 seconds on desktop).
- Add best-effort native playback diagnostics (active hardware decoder, codec, estimated FPS, decoder/render dropped frames and A/V sync); Web explicitly reports browser-managed decoder status instead of inventing unavailable metrics.

- Historical intermediate state: the primary mobile navigation temporarily remained visible. This behavior was superseded by the later Player-only shell-navigation contract at the top of this changelog: the mobile bottom bar and desktop/Web side rail compact and auto-hide only on the Player destination; all other pages retain normal navigation. The media-control chrome has its own independent timer and pin reasons.
- Hidden controls are wrapped in `IgnorePointer` as well as `AnimatedOpacity`. A zero-opacity control tree is not left hit-testable. Active pointer IDs keep the chrome visible through a drag, pinch or trackpad pan/zoom; the idle timer starts only after all active pointers end. Paused video controls remain visible.
- Added explicit reveal tracking for trackpad pan/zoom events. The first touch on a fully hidden player control layer reveals it; a subsequent touch activates a button, avoiding invisible-button activation. This rule no longer applies to the primary navigation, which stays visible.
- Added foreground/background priority to the thumbnail queue and library scanners. New preview extraction pauses while the player page is foreground, video is opening/playing, or the app is backgrounded; PhotoManager and folder scans yield at every asset/file boundary and resume after the priority gate clears. The queue permits one active low-priority worker on Android/iOS/Web and two on desktop, and safely reserves queue slots when waking waiters. Already-running extraction is not force-cancelled; it is allowed to finish while new work stays queued.
- Set Android's native video decoder preference explicitly to MPV `auto-safe` while keeping hardware acceleration enabled. Unsupported codec/profile combinations may still fall back to software decoding.
- Reduced mobile playback compositing cost: the player stage bypasses backdrop blur; media-control glass surfaces skip `BackdropFilter` on Android/iOS and compact viewports; the native video texture remains on a direct `RepaintBoundary` path at 1×. The mobile output scale is 0.86 on Android and 0.92 on iOS (a small sharpness/performance trade-off); hardware decoding remains enabled and transforms are added only when zoom/pan is active.
- Added regression contracts for hit-test ownership, invisible-control pointer exclusion, active-pointer timer handling, app lifecycle priority, foreground Player priority and queue reservation.
- Validation in this packaging environment: see the release audit report. Python source-contract tests are not Flutter widget tests or physical-device playback benchmarks. Flutter/Dart SDK and Android/iOS devices are unavailable here; mobile frame pacing and native builds remain unverified.

## 2026-12-14 — Player navigation, lazy previews and playback scheduling

- Restored Player-only compact/fading shell navigation: mobile bottom NavigationBar is 50 logical pixels (52 including its margin, 42 in compact landscape); desktop/Web side rail is 62 pixels. Both reveal on interaction and hide after 7 seconds on compact/mobile or 5 seconds on desktop. Non-Player pages keep their normal navigation.
- Added inactive-route build guards to gallery thumbnails, full-resolution image viewer and audio artwork so IndexedStack retention does not decode offstage image/audio resources. Page work sessions cancel queued tasks on navigation and stale native results are discarded.
- Local raster gallery images now use Flutter's file ImageProvider with `cacheWidth: 420`, avoiding full-file byte copies and an extra custom image decode for visible cards.
- Preview scheduling now prioritizes visible still-image jobs, serializes decoder-heavy thumbnail jobs and pauses all new preprocessing plus metadata-scan batch boundaries while any primary or independent video is active, buffering or the app is backgrounded.
- Preview persistence remains debounced at 5 seconds; completing a preview patches sorted and album projections in place instead of invalidating/rebuilding all library projections.
- Updated the About repository link to 9.5 logical pixels with a compact line height. Documentation now describes the exact navigation dimensions, lazy-load lifecycle, codec boundaries and Samsung/KMPlayer reference behavior.

## 2026-12-14 — video rate, playback performance and image input routing repair

- Historical intermediate attempt: changing a full-screen sibling Listener to `HitTestBehavior.deferToChild` did not reliably solve all pointer ownership cases. This was superseded by the later shared-ancestor design in the current top changelog section: the Listener now wraps both the viewport and control tree and uses `HitTestBehavior.opaque`; it is no longer an overlay sibling above the image.
- Preserved the live matrix renderer and single raw-pointer transform model: two-finger focal pinch, one-finger pan after zoom, trackpad pan/zoom, modifier-wheel zoom and primary-button mouse drag all update the same `TransformationController`.
- Fixed the shared A/V playback-rate path by disabling `media_kit` pitch-coupled mode. The previous mode routed `setRate` to an audio tempo filter and `setPitch` to MPV global speed, so the UI could show a new rate while video playback stayed at the engine's old speed. The shared player now uses `setRate` for the synchronized A/V clock; independent pitch shift is deliberately unavailable in this mode.
- Unified all playback-speed menus and settings to 11 presets from 0.25× through 4×. A pending-rate guard now ignores late `1.0` events from the previously opened source, and user feedback dismissal no longer cancels the debounced native video-output sizing request.
- Kept hardware video acceleration enabled and added adaptive, debounced output sizing for native targets that support it. Android and Web retain their platform-managed output path.
- Updated bilingual input and performance guides, including Release-mode benchmarking instructions and platform-specific output-sizing constraints.
- Validation in this packaging environment: **315 Python tooling tests, 310 passed, 5 skipped, 0 failed**; 215 canonical SHA-256 source entries verified. `python tool/validate_source_contracts.py`, `python tool/check_release_version.py` and Python byte-compilation passed. Flutter/Dart are not installed, so `dart format`, `flutter analyze --fatal-infos`, `flutter test`, actual video playback benchmarks, physical input tests and native release builds remain unverified here.

## 2026-12-14 — desktop/Web image mouse-pan and popup icon contrast fix

- Corrected the missing desktop/Web pan path: while an image is zoomed, a primary-button mouse drag now updates the same `TransformationController` used by the image `InteractiveViewer`. Translation is clamped to the viewport and committed to the application controller when the drag ends.
- Kept mobile pinch and one-finger drag under `InteractiveViewer`; the mouse bridge does not replace or compete with the touch gesture recognizer. Touch swipe navigation remains available at 1×.
- Added the equivalent primary-button mouse-drag bridge to MDI image panes; touch pinch/pan continues to use `InteractiveViewer` there as well.
- Fixed the navigation `PopupMenuButton` contrast by setting `ColorScheme.onSurface` on its glyph, `iconColor`, and Material 3 `ButtonStyle.foregroundColor`. The global `PopupMenuThemeData` remains color-scheme-aware, including light, dark and system modes. The existing Fluent glyph was verified through Fluenticons as `Navigation24Regular` / `FluentIcons.navigation_24_regular`.
- Rewrote the bilingual image input guide to distinguish Flutter's native touch/pinch path from the explicit mouse-drag Pointer Event bridge. Added regression tests for mouse button filtering, shared transform ownership, MDI pan, and menu icon styling.
- Validation in this packaging environment: **306 Python tooling tests, 301 passed, 5 skipped, 0 failed**; 214 canonical SHA-256 source entries verified. Flutter/Dart executables are not installed here, so `dart format`, `flutter analyze --fatal-infos`, `flutter test` and native builds still need to run on a configured Flutter host and physical target devices.

## 2026-12-14 — pointer event imports and analyzer diagnostics repair

- Imported `package:flutter/gestures.dart` explicitly in the main application source. This library exports the pointer event types and constants used by the cross-platform image viewport and MDI image panes, including `PointerDeviceKind`, `kPrimaryButton`, `PointerPanZoomStartEvent`, `PointerPanZoomUpdateEvent`, `PointerPanZoomEndEvent`, `PointerSignalEvent` and `PointerScrollEvent`.
- Resolved the reported `undefined_identifier`, `undefined_class` and `type_test_with_undefined_name` diagnostics. The `dead_code` warning at the `PointerScrollEvent` type guard was a cascading diagnostic caused by the missing type import; the guard is preserved.
- Added explicit blocks around early-return guards in the primary player media-session binder, video pointer router and both serialized media-session platform update closures. This resolves the reported `curly_braces_in_flow_control_structures` lints without changing runtime branching.
- Added regression tests requiring the gestures import and the explicit early-return blocks. Updated the canonical SHA-256 manifest.
- Validation in this packaging environment: **305 Python tooling tests, 300 passed, 5 skipped, 0 failed**; 212 source checksums verified. Flutter/Dart are not installed here, so `dart format`, `flutter analyze --fatal-infos`, `flutter test` and native platform builds must be run using the local Flutter SDK.

## 2026-12-14 — image viewport repaint, cross-platform drag/pinch and navigation theme repair

- Fixed the image zoom/pan rendering defect at its source: the main image viewport now listens to its `TransformationController` through `ValueListenableBuilder<Matrix4>`. The previous plain `Transform` read the matrix only during widget build, so pointer-driven matrix changes could be calculated without repainting the image.
- Kept a single raw-pointer router for the main image viewport: two-pointer pinch scales around the moving focal point, one-pointer touch drag pans on mobile, primary-button mouse drag pans on desktop and Web, and trackpad pan/zoom events use the same bounded transform. Toolbar, keyboard and double-tap zoom remain synchronized with the same controller.
- Reset stale pointer tracking when an MDI image pane switches to a different media item. The MDI pane keeps `InteractiveViewer` as the pinch-scale owner and uses the raw listener only for one-pointer pan, avoiding competing translation paths.
- Made navigation rail/bar selected and unselected icon and label colours derive from the active `ColorScheme`; removed the fixed accent override from the side navigation. The typography `TextScaler` is inherited by icons with `applyTextScaling: true`.
- Updated the bilingual zoom guide and added regression contracts that require a live matrix listener, mouse primary-button filtering, pinch focal tracking, pan clamping, and MDI pointer-state reset.
- Validation is limited to source-contract tooling in this environment. Flutter/Dart executables and physical mobile/desktop/browser devices are unavailable here, so `dart format`, `flutter analyze`, `flutter test`, native platform builds and real pointer interaction tests remain required on a configured Flutter host.

## 2026-12-14 — Flutter dependency API and analyzer diagnostics repair

## 2026-12-14 — Media input, MDI audio and system media session

- Unified video pointer routing for two-finger pinch, focal-point-preserving zoom, two-axis pan, 1× seek and edge volume gestures without competing continuous drag recognizers.
- Kept image pinch/pan in a single `InteractiveViewer` gesture owner and widened its bounded pan range.
- Added per-audio-pane volume and focus ownership; only the focused pane is audible and publishes the OS/browser media session.
- Integrated `flutter_media_session` metadata, transport actions, playback-state/position updates and lifecycle cleanup for supported OS/browser surfaces; Web is no longer excluded.
- Made media-session lifecycle updates serialized and generation-guarded; documented platform-owned notification placement and background-execution limits.
- Updated About, guides and cross-platform CI/build documentation.


- Migrated lazy video thumbnails to `stream_thumbnail` 0.3.0's typed `StreamThumbnailSource` API. HTTP(S), local files, `file:` URLs, browser Blob URLs and Android `content:` inputs now follow the correct source path; synthetic PhotoManager URIs still use PhotoManager and fail softly if no OS thumbnail is available.
- Updated the direct dependency constraint to `stream_thumbnail: ^0.3.0`, matching the user's successful `flutter pub upgrade --major-versions` resolution.
- Kept `MaterialUiCompatibilityBridge` only at the two legacy integration boundaries and applied targeted `deprecated_member_use` suppressions. Flutter marks this bridge deprecated by design and recommends this temporary suppression until dependencies such as the image editor migrate away from `package:flutter/material.dart`.
- Removed the unnecessary braces from the playback-speed interpolation.
- Added regression checks for the 0.3.0 source factories, bridge suppressions and interpolation diagnostic.
- Validation in the packaging environment: **292 Python tooling tests, 289 passed, 3 skipped, 0 failed**; 206 canonical source checksums verified. Flutter/Dart analyzer, Flutter tests and native builds still require the developer toolchains.
- The source bundle deliberately does not replace `pubspec.lock`: the user's newly resolved lockfile was shown in terminal output but its actual file bytes were not attached. Preserve the locally generated lockfile; do not use the older lock snapshot from the prior bundle.
- Python source-contract validation is available in this environment. `dart format`, `flutter analyze`, `flutter test` and target builds still require the user's Flutter 3.50.2 / Dart 3.14.2 SDK and native toolchains.

## 2026-12-13 — focal-anchored zoom and viewport panning

- Fix image zoom controls so toolbar, keyboard and double-tap changes update the existing transformation matrix instead of recreating a scale-only matrix at the origin. Double-tap zoom is anchored at the tapped point; toolbar/keyboard zoom is anchored at the viewport centre and preserves the current pan.
- Set the image viewport to a 1×–6× range with zero boundary margin so the full zoomed image can be panned inside the clipped viewport. Clamp programmatic and gesture pan to viewport bounds, and avoid applying a second centre alignment to the already-centred transform matrix. Persist scale while keeping pan local to the active media session.
- Add image pan state that is updated independently from the application shell. `Ctrl/Command + Arrow` and Shift-modified arrows move the visible region of a zoomed image.
- Add video pan state alongside the isolated zoom notifier. Pinch zoom uses the gesture focal point, one-finger horizontal/vertical drags pan a zoomed video, and the rightmost fifth remains available for volume gestures.
- Add visible video zoom-in, zoom-out and reset controls to the expanded video tools. Reset clears both scale and pan; the displayed percentage now follows the dedicated zoom notifier. Add keyboard pan support and update F1/help documentation.
- Add regression tests for focal-point preservation, transform translation, bounded image/video pan, video gesture panning, live toolbar zoom percentage, zoom reset controls and keyboard pan.
- Validation: **288 Python tests, 285 passed, 3 skipped, 0 failed**; 203 canonical source checksums verified. Dart formatting, `flutter analyze`, `flutter test` and native builds could not be run because the Flutter/Dart SDK is not installed in this packaging environment.

## 2026-12-13 — Touch, landscape and preview recovery

- Added touch gestures for video/audio seek, volume, centre play/pause, edge skip and temporary speed boost; added image double-tap zoom and fitted swipe navigation.
- Added/expanded keyboard navigation for previous/next images and documented desktop/player shortcuts.
- Recovered device-library video thumbnails through PhotoManager asset IDs and allowed failed/empty preview jobs to retry; old restored images can request lazy thumbnails without a library re-import.
- Kept album display labels to the final folder name while retaining full source paths in album information.
- Tightened collection density and documented collapsing landscape headers and navigation-based scan status.
- Source-level Python suite: 278 tests, 275 passed, 3 skipped. Flutter/Dart analysis and native platform builds were not run in this environment.

## 2026-12-13 — landscape density, media previews and touch-first navigation

- Fix restored device-video placeholders by resolving PhotoManager asset IDs and requesting the OS-provided thumbnail before passing a synthetic `photo-manager://` source to a filesystem video-thumbnail decoder.
- Retry missing/failed image, video and audio-artwork preview jobs instead of keeping a failed future pinned in the in-memory job registry. Cache successful generated previews without re-importing the original media record.
- Add image double-tap zoom and single-finger horizontal previous/next navigation when the image is fitted; preserve pinch zoom and pan. Add right-edge vertical volume gestures for video/audio and clear transient seek feedback when a drag is cancelled or too short.
- Extend keyboard support so Left/Right navigate images as well as seek playable media. Update the F1 help reference and bilingual interaction documentation.
- Use album-record source paths in the Album Information view even when a collection is empty. Keep album display names as folder basenames and preserve full source paths as metadata.
- Reduce grid card height on compact screens and remove the artificial 340px wrap cap that could force fewer columns than the responsive grid calculation.
- Validation remains limited to Python contract/tool tests and ZIP/checksum verification: this environment has no Flutter/Dart executables, so Dart formatting, `flutter analyze`, `flutter test` and native builds must still run on a configured Flutter host.

## 2026-12-12 — media list controller scope and shared player interaction repair

- Fix the media-list thumbnail controller reference: `_MediaListTile` now passes its `controller` field rather than the out-of-scope local name `c`. Add a focused regression assertion for the exact undefined-identifier pattern.
- Keep image Previous/Next navigation on the same visible, sorted image sequence and make the faded shared player chrome respond to pointer/touch activity without disabling hit testing.
- Compose the header appearance control from the Fluent Settings glyph and an active-mode badge: sun for Light, moon for Dark and a split day/night pair for System. Keep the language control as `FA`/`EN` text.
- Clarify the bilingual README and retain generic palette wording. Existing album media counts and incremental library persistence are preserved.
- Validation: **269 Python tooling tests, 266 passed, 3 skipped, 0 failed**; 195 canonical SHA-256 source entries verified. Flutter/Dart executables are unavailable in this environment, so Flutter analyzer/tests and native builds still require a configured Flutter host.

## 2026-12-12 — explicit Flutter rendering import for compact-landscape scroll handling

- Imported `ScrollDirection` explicitly from `package:flutter/rendering.dart` in the main application source. This resolves the Dart analyzer `undefined_identifier` diagnostics at the compact-landscape header scroll handler without changing its forward/reverse behavior.
- Added a regression contract that checks the explicit import and both scroll-direction branches remain present.
- The source-contract test can run without Flutter; `flutter analyze --fatal-infos` and platform builds still require the pinned Flutter SDK and platform toolchains.

## 2026-12-12 — Dart analyzer and Linux watcher stream repair

- Corrected the scoped folder watcher stream: changed path strings are now expanded by an `async*` generator into actual `FileSystemEntity` streams before reconciliation. This resolves the `Iterable<String>` versus `Iterable<FileSystemEntity>` and `Function(String)` versus `Function(FileSystemEntity)` analyzer errors.
- Removed `const` from slider shapes and the variable-height spacer whose constructor arguments depend on the runtime `dense` layout flag.
- Removed duplicate `padding` and `iconSize` arguments from the playback-speed menu.
- Removed an unused scan counter, the impossible null comparison for the non-null player item, and the closure-variable callback pattern; added the missing control-flow block and null-aware list element.
- Updated regression contracts for scoped folder reconciliation, responsive player controls, minimize visibility and change-notification registration.
- Full Python tooling suite: **259 tests run, 256 passed, 3 skipped, 0 failed**. Canonical source manifest: **192 entries verified**. Flutter/Dart CLI is not installed in the packaging environment; run `flutter analyze --fatal-infos` and `flutter test` with the pinned SDK before creating platform binaries.

## 1.0.0 — Incremental library and album-route consistency (2026-12-12)

- Apply persisted locale direction and surface-material context above the app Navigator so album details, dialogs and pushed routes inherit RTL/LTR and Mica/Acrylic/Aero Glass consistently.
- Give album detail routes their own matching ambient surface while preserving the separately configured album-card and in-album media layouts.
- Display the current visible media count in the album detail header and keep album-card counts based on visible entries.
- Persist source modification fingerprints and use creation/update filters for device-library delta scans; unchanged desktop files are identified by size and modification time without rereading their contents.
- Perform a one-time metadata-only reconciliation when upgrading older libraries without a scan watermark. Existing asset IDs are retained and not re-imported; missing audio/other records can be discovered. Preserve existing thumbnails when only a legacy fingerprint or favorite flag is being migrated.
- Make scanner persistence strict: a failed Hive collection write now propagates back to the scan transaction, so the incremental watermark is not advanced after a failed save; the serialized save queue recovers for subsequent retries.
- Explicitly document audio discovery boundaries: Android MediaStore audio is permission-gated; iOS Photos is not a general Music library; Windows/Linux/macOS audio indexing uses user-authorized directory roots.
- Extend album route tests to assert matching theme mode, locale direction, surface material and persisted in-album media mode. Add a regression assertion that scan collection saves and commits its watermark inside the guarded try block.
- Resolve extensionless PhotoManager assets from MIME type when possible, including common audio formats. Android audio discovery explicitly requests `RequestType.all` at runtime (not only in asset queries), so `READ_MEDIA_AUDIO` is requested together with the other media permissions.
- Replace theme-mode and surface-material dropdowns with visual segmented/chip selectors.
- Use a coherent set of verified Fluent System Icons for the primary Gallery, Media, Player, Trash, Settings and About navigation destinations.
- Make Web Run/Build batch scripts fail with the original command exit status and always target the stable `lib/main.dart` bridge.

## 2026-12-12 — Gallery usability and personalization polish

- Expand the range of selectable accent palettes and centralize palette color/name definitions to keep the theme selector and active ColorScheme consistent.
- Persist an adjustable platform-aware application text scale while retaining the operating system's accessibility scaling.
- Use a stable header Settings control with a mode-specific Fluent day/night badge and an explicit `FA`/`EN` language switch.
- Show a per-album photo/video/audio breakdown in addition to the complete visible-media count.
- Keep previous/next image controls visible on compact touch layouts and reveal them again on pointer movement, touch and scroll interaction on larger layouts.
- Keep mobile bottom navigation fixed while browsing collections; only auto-hide it on the Player page. In compact landscape, the collection header collapses while scrolling down and returns while scrolling up or at the top.
- Update bilingual README and compatibility notes. Explicitly document that OS-level media-session/notification controls are not yet integrated or guaranteed across targets.
- Validation in this package environment is limited to Python contract/tool tests and archive/checksum verification: Flutter/Dart executables are unavailable, so Dart formatting, `flutter analyze`, `flutter test` and native target builds remain to be run on a configured Flutter host.

# Changelog

## 2026-12-14 — Web compile boundary and memory cleanup

- Moved MPV `NativePlayer.getProperty` diagnostics into an IO-only conditional-import implementation. Flutter Web now compiles a browser-safe stub and does not resolve native MPV-only methods.
- Replaced local `SvgPicture.file(universal_io File)` with bounded (8 MiB maximum) streaming reads and `SvgPicture.memory`, avoiding the distinct flutter_svg Web `File` stub type and limiting memory use.
- Preview-job maps now retain only in-flight futures. Completed successful thumbnail/artwork futures are removed so byte arrays are not retained in a redundant second cache; durable preview bytes remain in the bounded library cache.
- Removed a duplicate page-navigation hide-timer scheduling call and an accidental duplicate widget identity comparison.
- Added regression contracts for Web/native conditional compilation, SVG memory bounds, and the in-flight-only job registry.
- Updated exact media-extension inventories, platform/codec boundaries, navigation behavior and Samsung/KMPlayer/PotPlayer/VLC reference documentation.


## 2026-12-14 — Cross-platform release audit and final build gates

- Audited host architecture and native dependency boundaries against the actual FFmpeg Kit 3.0.0 package matrix; Linux and Windows desktop release builds now reject unsupported non-x64 hosts rather than emitting misleading artifacts.
- Linux DEB runtime dependencies include GTK, libmpv, JSON-GLib and libsecret; the desktop session still needs a Secret Service provider for secure app-lock storage.
- Windows build preflight now verifies the optional Visual Studio C++ ATL component required by `flutter_secure_storage_windows`; `build.py all` skips this target with an explicit reason when the prerequisite is unavailable.
- Windows SMTC registers a stable AppUserModelID for portable/installer builds before activating the media session, without blocking playback if OS identity registration fails.
- Video gesture routing supports one-finger pan handoff after a pinch; MDI image pan bounds are symmetric and relative to the actual viewport.
- CI is pinned to Flutter 3.50.3 / Dart 3.14.3 (minimum source requirement remains Flutter 3.50.2 / Dart 3.14.2); Dart formatting is check-only and build scripts do not apply automatic analyzer quick-fixes.
- Android release tags now require all publisher-signing secrets; ephemeral debug signing is limited to non-release QA builds.
- Source/tooling validation after this audit: 324 Python tests, 5 skipped, 0 failures; 217 source checksum entries verified. Native Flutter builds and Dart analyzer were not executable in the packaging environment and remain required before distribution.


## 2026-12-12 — incremental media discovery and responsive player refinement

- Replace the cycling theme glyph with a stable Fluent Settings button that opens System/Light/Dark choices; replace the language glyph with a clear `FA`/`EN` switch.
- Keep image previous/next actions inside the shared auto-hide player chrome so pointer and touch activity reveals the complete control set together.
- Persist and display the last media-library check summary, including source, timestamp, additions, updates and unchanged/skipped items; the unchanged-device fingerprint path reports restored local item counts without paging the library.
- Clarify album-wide media counts and keep colour-palette naming generic in user-facing documentation.

- Restored the persisted Hive library before starting background reconciliation; Android now uses the all-assets count/latest-modified fingerprint to skip paging when the library is unchanged.
- Added debounced PhotoManager asset-change notifications and bounded create/update queries. Stable source IDs are checked before title/thumbnail work; persistence must succeed before the scan watermark is advanced.
- Kept a one-time Android audio backfill for older libraries and explicitly request `RequestType.all` permission so MediaStore audio is not silently omitted.
- Added best-effort folder watching while the application is open: recursive watchers on Windows/macOS and one non-recursive directory watcher per folder on Linux. Startup performs metadata-only reconciliation for saved roots to detect changes made while closed.
- Coalesced bursts of desktop file events into one reconciliation/save transaction, collapsed nested directory events under their shortest parent, and registered Linux inotify watchers during that same metadata pass rather than performing a separate recursive directory walk.
- Preserved album/group item counts independently of search/preview filters and filtered out synthetic “Ungrouped” group records; albums without a group remain ordinary album cards.
- Reduced and auto-hid the compact mobile navigation surface in portrait and landscape, while preserving primary media controls. Kept the header to the theme toggle, language, About dialog and icon-led navigation menu.
- Refreshed the bilingual README hero, poster gallery and library-scan documentation; added the Persian UI/UX companion guide.

The public version remains `1.0.0+1`. Source-contract tests do not replace Dart analysis, Flutter tests or target-platform builds; run the validation commands in the README with the repository's Flutter SDK before publishing binaries.


## 2026-12-11 — Stable app entrypoint, security lock and startup performance

- Added `lib/main.dart` as a stable Flutter runner/build bridge to the unchanged `lib/AmitarGalleryPlayer.dart` implementation. Added a repair helper that detects/replaces only Flutter's stock counter demo and creates the missing Web host without overwriting a custom Web host.
- Standardized the Python build pipeline and Windows Web/Android helper scripts on `lib/main.dart`; dependency updates in helper scripts now refresh the canonical source checksum manifest. Android repair builds use the default entrypoint as well.
- Centered small album-detail media collections independently of RTL card text direction, addressing the right-pinned group of cards seen in the supplied browser screenshot. Album-card mode and inner-media mode remain separately persisted and selectable.
- Added a global two-job video-thumbnail work queue to avoid launching many native/browser decoders at once during the initial gallery render.
- Moved JSON library restoration to `compute` where isolates are available and yielded between 128-record conversion batches; deferred startup media scanning until the app is unlocked.
- Added PIN/password/pattern app lock with salted PBKDF2-HMAC-SHA-256 verifiers in platform secure storage, rate limiting and fail-closed handling for incomplete/corrupted lock records. Hidden group/album/media restore requires a vault unlock in the current session.
- Documented that hidden flags protect only the in-app UI and do not encrypt or move original media, and that Web secure storage requires a secure context.
- Updated Android configuration to AGP 9 built-in Kotlin and aligned `photo_manager` 3.12.0 with that mode; retained the legacy Android DSL compatibility switch while plugins migrate.
- Added app-lock policy tests plus regression checks for the stable bridge, Web runner repair, centered album-detail layout and thumbnail throttling. Python tooling suite: **227 tests run, 224 passed, 3 skipped, 0 failed**. Current environment has no Flutter/Dart CLI; Flutter analyzer/tests and native/Web builds remain unverified for this source snapshot.

The public application version remains `1.0.0+1`.

---

## 2026-12-11 — Album layout, widget lifecycle and fullscreen stability

- Made album cards themselves respond to List, Grid, Tiles and Masonry modes; non-list cards now show a compact preview collage of their own media instead of remaining as list rows while only the album contents change layout.
- Replaced the album-page `ExpansionTile` path with a stable-key accordion that keeps its subtree mounted while collapsing, and removed nested scrollable album collections. This is a targeted mitigation for element lifecycle/deactivation assertions; the exact root cause still requires the complete Flutter stack trace if it recurs.
- Added stable identities to album cards, group sections and preview thumbnails, and kept masonry columns as non-scrollable layout columns.
- Decoupled fullscreen state from `PlayerPage` disposal, guarded repeated toggles, made keyboard toggles edge-triggered, and added the browser Fullscreen API with an in-app fallback when the browser refuses native fullscreen.
- Moved minimize to a separate top-right control, hidden while fullscreen is active. Fullscreen is left through its explicit exit control/shortcut, player close or navigation away from the Player destination.
- Refined the Settings hero/status chips and About branding/repository affordance while preserving current settings and project information.
- Python source/tooling suite: **207 tests run, 204 passed, 3 skipped, 0 failed**. Flutter `pub get`, Dart format/analyze, Flutter tests and native/Web build matrix remain unverified without the matching Flutter SDK and platform toolchains.


## 2026-12-11 — Media experience, accessibility and cross-platform refinement

- Unified light/dark/system color semantics across media transport controls, menus, sliders, popups, editor entry points, queue surfaces, dialogs, sheets, chips and form controls. Player control surfaces use an opaque adaptive ColorScheme surface so icons remain readable over bright or dark media.
- Corrected the About page's responsive width calculation so outer list padding and card insets are included; technology and feature cards now wrap within their actual available width rather than overflowing or collapsing into narrow columns.
- Added persisted List, Grid, Tiles and Masonry presentation modes to media collections, album collections and album details.
- Added application navigation shortcuts and a contextual player shortcut set; text-entry controls retain normal typing behavior.
- Expanded image, video and audio transport/tool actions and aligned codec/container export choices with a shared policy that is revalidated before native FFmpeg execution.
- Kept the browser idle empty-source diagnostic from appearing when no item is loading, while retaining active source/decoder errors and retry states.
- Documented the distinction between native decoder support, browser codec support, container identification and actual encoder availability; native FFmpeg export remains unavailable on Web.
- Added regression coverage for adaptive player controls, About layout, view-mode persistence, shortcuts, idle browser errors and valid/invalid export profiles.
- Python source-contract suite: 194 tests passed, 3 skipped after the follow-up analyzer regression repair. Flutter Pub resolution, Dart analysis/tests and native platform builds still require a Flutter SDK environment.

### 2026-12-11 — Dart analyzer regression repair

- Removed an extra closing `),` from `_MiniPlayerDock.build`; the closing structure now matches the `Column` and `GlassPanel` constructors and eliminates the parser cascade (`Expected to find ';'`, `Expected an identifier`, `Unexpected text ';'`, and downstream dead-code/empty-statement diagnostics).
- Replaced top-level functions in the non-Web conditional import stub with the same `MediaObjectUrlBridge` static-class API used by the Web implementation. The application now calls the shared conditional API through `browser_media.MediaObjectUrlBridge`, avoiding false unused-function warnings for the non-Web fallback declarations while retaining the explicit `UnsupportedError` on an invalid native call.
- Removed the duplicate inline `deprecated_member_use` suppression from `material_localizations_test.dart`; the single file-level suppression remains because the regression test intentionally exercises the legacy Material compatibility bridge.
- Added regression tests for the MiniPlayerDock closing structure, conditional media bridge API parity, and duplicate analyzer-ignore prevention.
- Python source/tooling suite after these changes: **197 tests run, 194 passed, 3 skipped, 0 failed**. Dart SDK validation still requires the configured Flutter 3.50.2 toolchain.

The public application version remains `1.0.0+1`.

---

## 2026-12-10 — Flutter 3.50 / analyzer and Android toolchain repair

- Fixed the missing closing bracket in `_MiniPlayerDock.build` that produced the Dart `Expected to find ']'` parser error reported near line 6444.
- Connected `_openMultiMediaWorkspace` to the shared media title bar for image/video sessions, removing the unused-element warning while making the in-app workspace action reachable.
- Kept the legacy `package:flutter/material.dart` import only in the compatibility regression test and scoped the deprecation suppression to that test file; the app shell remains migrated to standalone `material_ui`.
- Updated the source and CI baseline to Flutter 3.50.2 / Dart 3.14.2, AGP 9.3.1, Gradle 9.5.0, Kotlin Gradle Plugin 2.4.20 and JDK/JVM 21. These AGP/Gradle/KGP versions match the Flutter 3.50 template defaults; JDK 21 is the project's explicit bytecode/toolchain baseline.
- Aligned Android bootstrap templates, build preflight and CI with the JDK 21/JVM 21 project baseline.
- Added Microsoft Fluent UI System Icons for player window actions and added a Windows verification script for dependency resolution, strict analysis, tests and selected release builds.
- Dependency resolution and native platform builds must be run with the Flutter SDK documented in `BUILD_GUIDE.md` before publishing a binary release.

The public version remains exactly `1.0.0+1`; this is a maintenance/toolchain repair, not a feature-version bump.

---

## 1.0.0 — quality, stability and experience refinement


### Cross-platform Material localization correction

- Migrated the application shell and first-party Material widgets to the standalone `material_ui` package so `MaterialApp`, `PopupMenuButton` and `MaterialLocalizations` resolve from the same library.
- Added an app-wide `MaterialUiCompatibilityBridge` in `MaterialApp.builder` for legacy Material widgets still used by media/editor plugins.
- Registered the same supported Persian/English locales and Material delegates on the startup-failure screen.
- Replaced the previous localization test that repeated the mixed-library bug with regression tests for modern widgets and bridged legacy plugin widgets.

The public version remains 1.0.0 (`pubspec.yaml` 1.0.0+1) as requested. This entry records maintenance and refinement of the existing 1.0.0 release line; it is not a version increase.

- Reworked tab composition to keep six stable destination widgets, preserve page-local state and render only the selected `IndexedStack` destination. Inactive tabs no longer keep focus or active tickers.
- Replaced the ineffective delegate-only localization patch with a full standalone Material import migration; added an app-wide compatibility bridge for legacy plugins and regression tests for modern/legacy popup menus.
- Kept the player controller and playback engine independent from tab selection; media playback can continue while other tabs are viewed.
- Retained media-kind-specific tools for image, video and audio, with shared library/queue actions shown only where appropriate.
- Preserved animated aurora background, System/Light/Dark themes, Fluent-inspired Mica Alt/Acrylic/Aero Glass surfaces, floating controls and reduced-motion behavior.
- Hardened physical file rename: validate direct path, re-resolve library index after async stop, update playback to the new source, and coordinate physical rollback with the in-memory/persisted library record.
- Documented Android libmpv JAR prefetch and checksum verification separately from Google Maven mirrors; added commands that must run before direct Gradle builds.
- Kept advanced image editing separate from native FFmpeg video/audio export and documented platform-specific codec boundaries.
- Unified English/Persian README and build/editing/scanning/localization/compatibility documents under the unchanged 1.0.0 release identity.

### Browser playback and empty-source regression correction

- Browser file selection now requests file bytes explicitly and stores durable Web imports in the Hive browser database with a bounded 256 MiB/file limit.
- A fresh browser `blob:` URL is created on demand from persisted bytes and revoked when playback changes or the controller is disposed; incomplete imports are rolled back and stale unreferenced browser blobs are pruned on startup.
- Browser playback rejects empty URLs and native desktop/mobile filesystem paths before they can reach the HTML media element. Existing native-path records must be re-selected in the browser.
- The video surface is not mounted until `player.open()` succeeds for the current media ID. This avoids creating a browser media element before a non-empty source is ready and gives failed loads a localized retry state.
- Every playback request navigates to the dedicated Player destination. The mini-player remains a floating bottom overlay rather than occupying the navigation bar, and the Web player keeps a single `Video` widget for its controller.
- Browser MIME types are selected per container, while codec decode support remains browser/OS-dependent; native FFmpeg editing remains disabled on Web.
- Added independent multi-view playback: up to four image/video panes, separate Player/VideoController instances, muted-by-default video previews, one audio-focus slot and deterministic cleanup of per-pane Blob URLs. This is an in-app multi-pane workspace, not native OS windows.
- Added explicit player close/minimize/restore controls, an always-visible restore action in the mini dock, optional edge-reveal Player sidebar and startup routing to Player when a current media session exists.
- Explicitly expanded the root Scaffold to the viewport to keep floating player elements anchored to the actual browser/app window.
- Serialized per-pane player open/stop commands to avoid rapid item changes racing against the same playback backend.
- Extended Python source-contract tests to cover multi-view, audio isolation, panel lifecycle, initial Player routing and viewport layout.
- Re-tile all open MDI panes whenever a new item is added; preserve selection order; release audio focus when the focused video window is minimized.
- Center and constrain both About surfaces, and route the Settings About action to the persistent About tab rather than a duplicate Navigator route.
- Replace the localization regression test with Persian/English modern and legacy Material menu coverage; add geometry unit tests for one-to-four-window Tile/Cascade/clamp behavior.
- Add an authenticated Windows PowerShell release helper that stages a clean update branch, validates it before optional commit/push, and opens a PR without force-pushing the base branch.

### 2026-12-09 — media navigation, image recovery and player state alignment

- Clarified and aligned the two library views: **Gallery** is the folder/album hierarchy; **Media** is the flat ungrouped view. Both read and mutate the same `AppController` library; no duplicate media store is introduced.
- Added folder-level image/video/audio filters to Gallery alongside ordinary text search and the existing advanced search. Media retains All/Image/Video/Audio/Favorites/Recent/Other filters and both normal and advanced search.
- Ensured retained `IndexedStack` destinations rebuild from the shared controller after imports, favorites, edits, trash operations and playback-state changes; video transport state follows the engine's playing stream.
- Made image decode recovery bounded: a saved thumbnail is attempted at most once, corrupt thumbnails lead to a stable localized error card, and Retry explicitly resets the image load state. This prevents an errorBuilder/setState rebuild loop.
- Kept image zoom, rotation, Fit/reset, previous/next, export and advanced edit actions connected to the active image session; switching to another image resets the previous transform.
- Tightened Web source-switch error filtering: only the specific obsolete `play()` promise rejected because a new source load superseded it is ignored. Empty or missing `src` remains a visible error; no short time-based suppression window is used.
- Refined About page alignment and the documentation for Gallery/Media semantics, search, folder hierarchy, browser permission limits and platform-dependent decoding.
- Added static regression contracts for bounded image decode recovery, exact browser source-switch classification, and folder/flat library search/filter behavior.

The public version remains exactly `1.0.0` (`1.0.0+1` in pubspec). Flutter widget/runtime tests and platform builds still require the Flutter SDK and are reported separately from the Python source-contract checks.

### 2026-12-10 — earlier analyzer regression and AGP 9 toolchain alignment (superseded)

- Fixed `_FloatingAudioControls.build` using an undeclared `kind` identifier by deriving it from the current media item and falling back to `MediaKind.unknown` when the player has no active item.
- Added a source-contract regression test that verifies the media-kind declaration occurs before the audio capability check.
- Aligned Android build configuration and bootstrap output to AGP 9.6.0, Gradle 9.8.2, Kotlin Gradle Plugin 2.4.20 and JVM 17 bytecode.
- Kept `android.builtInKotlin=false` and `android.newDsl=false` as the documented AGP 9 transition mode while third-party Flutter plugins still need the legacy Kotlin plugin or Android DSL.
- Pinned and verifies the Gradle 9.8.2 distribution and Wrapper JAR checksums; synchronized the bootstrapper, local build preflight, Maven diagnostic, CI artifact handoff and regression tests.
- Extended the Gradle runtime preflight to accept Java 17–27, with JDK 17 remaining the recommended reproducible baseline.
- Regenerated the canonical source checksum manifest and added an AGP 9 migration/validation report.

The public version remains `1.0.0+1`. The Python source-contract suite passes; Flutter/Dart analysis, dependency resolution and Android native compilation must still be run with the project Flutter SDK and JDK 17 before runtime/build compatibility can be declared verified.

### 2026-12-14 — Dart analyzer diagnostics and current Flutter/plugin API alignment

- Made post-await page-session checks nullable-safe in embedded audio artwork loading, retaining the identity/token checks that prevent stale work from updating a replaced player.
- Removed an invalid `const` around a theme-dependent icon, the unnecessary gesture-start null assertion, and unused preprocessing/slider members.
- Migrated all three scroll views from deprecated `cacheExtent` to `ScrollCacheExtent.pixels`, preserving the existing pixel budgets.
- Migrated desktop media identity registration to `setAppId`, the unified Windows AUMID/Linux MPRIS identity API, replacing the deprecated Windows-only call.
- Added regression contracts for each diagnostic reported on 14 December.

## Earlier implementation history

Initial project design and release history are retained in the repository's Git commit history. This changelog intentionally avoids labeling internal refinements as higher public application versions.


## 1.0.0+1 — earlier JDK 21 player controls snapshot (superseded toolchain pins)

- Added a persistent fullscreen toggle to the shared media title bar for image, video and audio sessions.
- Fullscreen expands the media stage in-app on all targets and uses immersive system UI on Android/iOS with graceful fallback.
- Kept minimize and close actions in the same always-on-top title bar for all supported media kinds.
- Updated Android Java/Kotlin bytecode targets to JDK/JVM 21.
- Updated Gradle Wrapper to 9.8.2 with its pinned SHA-256; AGP 9.6.0 and KGP 2.4.20 remain aligned.
- Canonical Google Maven is checked before an optional trusted mirror.


### 2026-12-12 — Dart analyzer diagnostics from app-lock/audio-scan snapshot

- Fixed the mobile header's collection-if syntax by closing the spread collection before its `else` branch. This removes the parser errors at the reported header lines and the cascading closing-bracket diagnostic.
- Narrowed the legacy secure-store method value to `String` after validating the supported method, fixing `map_value_type_not_assignable` without weakening malformed-record checks.
- Used PhotoManager's non-null `modifiedDateTime` directly and removed an unreachable null-aware fallback.
- Removed the impossible null comparison after the non-nullable browser object-URL bridge call; the `blob:` scheme validation and `finally` URL revocation remain.
- Removed the unused private accordion helper that had no call sites and produced unused constructor-parameter diagnostics.
- Added `BuildContext.mounted` checks after asynchronous app-lock verification and normalized ignored callback parameters to Dart wildcard identifiers.
- Added regression contracts for each reported analyzer diagnostic.

The Python tooling/source-contract suite is used for packaging regression checks only. Flutter analysis, widget tests and native/Web builds must still be run with the project's Flutter SDK.


## 1.0.0 — 2026-12-13 (performance and interaction maintenance)

- Cache sorted media and album grouping; invalidate only at media/album mutation sites instead of every controller notification.
- Keep folder indexing metadata-only and defer image decode to visible-card preview generation.
- Persist lazy previews using a bounded two-worker queue and debounced collection saves.
- Add saved per-directory startup snapshots, safe subtree skipping, a 24-hour metadata audit and debounced folder watcher reconciliation.
- Add video pinch zoom with an isolated notifier and throttled gesture feedback; keep single-finger scrubbing and volume gestures separate.
- Apply compact landscape collapse to the shell header and page tools below 720 logical pixels; tighten gallery/albums insets.
- Clarify credential hashing versus media-file encryption and document native notification/media-session integration as pending platform work.

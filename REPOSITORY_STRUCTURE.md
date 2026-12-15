# Repository structure and source-retention policy

This document distinguishes reusable product source from developer-machine state. It is part of the public repository so future cleanup work does not remove application branding, documentation, tests or platform build definitions by mistake.

## Product source that must remain tracked

| Path | Purpose | Public repository policy |
|---|---|---|
| `lib/` | Flutter application entrypoint and platform media bridges | Keep all source files |
| `assets/` | App logo, approved brand source image, launcher artwork and platform icon variants | Keep all source assets |
| `presentation/` | Public-facing application icon previews, bilingual A3 poster previews and print-ready PDF | Keep all presentation/branding deliverables |
| `test/` | Flutter regression tests for serialization, localization, media controls, surfaces and workspace layout | Keep all tests |
| `tool/test_*.py` | Build, branding, media, platform, workflow and release-tool regression tests | Keep reusable tests |
| `tool/build.py` | Host-aware Android, Web, Windows, Linux, macOS and iOS build orchestration | Keep |
| `tool/bootstrap_platforms.py` | Generate missing Flutter host projects, apply platform metadata/permissions and verify Android Gradle Wrapper | Keep |
| `tool/installer/` | Windows installer definition | Keep |
| `tool/generate_brand_assets.py` | Recreate derived brand/icon/poster deliverables from the approved source artwork | Keep with `tool/requirements-branding.txt` |
| `.github/workflows/` | Pull-request quality checks, cross-platform build matrix, release artifacts and source manifest maintenance | Keep all workflows |
| `.vscode/tasks.json`, `.vscode/launch.json`, `.vscode/extensions.json` | Portable project tasks, debug launch targets and recommended extensions | Keep |
| `android/`, `windows/` | Checked-in Android and Windows host projects and build definitions | Keep |
| `pubspec.yaml`, `pubspec.lock`, `analysis_options.yaml`, `.metadata` | Flutter package, dependency and analyzer metadata | Keep |
| `README*`, `BUILD_GUIDE*`, architecture, localization, media, compatibility, security and release documents | Product and contributor documentation | Keep |
| `MEDIA_LIBRARY_SCAN_GUIDE*`, `UI_UX_GUIDE*` | Incremental scan semantics, platform limits, responsive layout and accessibility guidance in English and Persian | Keep both language variants |

## Cross-platform build coverage

The project build orchestrator and GitHub Actions workflow cover Android, Web, Windows, Linux, macOS and iOS. Android and Windows host definitions are included in the source tree. The repository bootstrap script generates the remaining Flutter host folders (Web, Linux and Apple targets) with the Flutter SDK version selected by CI. Native builds still require their corresponding host operating system and toolchain: Apple builds require macOS/Xcode, Windows desktop requires the Visual C++ workload, and Linux desktop requires GTK/Clang/CMake/Ninja/libmpv development packages.

The CI matrix is authoritative for the targets and runner operating systems. Keeping `tool/bootstrap_platforms.py`, `tool/build.py`, `.github/workflows/build.yml`, `android/`, `windows/`, platform icon sources and their tests together is required for reproducible builds.

## Developer-machine files that should not be committed

Do not add user-level VS Code settings, absolute SDK/JDK paths, shell profiles, local PATH repair scripts, Flutter SDK installation/reset scripts, `android/local.properties`, signing keys, registry credentials, `.env` files, caches or compiled output. JDK 21 is the Android build requirement, but the repository only documents/validates that requirement; it must not rewrite a contributor's Windows PATH, global `JAVA_HOME`, VS Code user settings or PowerShell/CMD profiles.

Use `android/key.properties.example` as a template only. Real `android/key.properties`, keystores and certificates remain local or are supplied through protected CI secrets.

## Cleanup rule

Before removing a directory or file, check whether it is referenced by `pubspec.yaml`, README/build documentation, `.vscode/tasks.json`, `.vscode/launch.json`, `.github/workflows/`, `tool/build.py`, `tool/bootstrap_platforms.py`, installer definitions or automated tests. A generated file may be omitted only when a tracked generator and documented build step recreate it deterministically. Product branding, presentation assets, documentation and test suites are not temporary build output.

| `RELEASE_REPORT_FA_2026-12-12.md` | Latest Persian release and validation report. |

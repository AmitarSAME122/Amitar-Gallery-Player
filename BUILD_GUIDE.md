# Build and development guide

## Toolchain

The minimum supported SDK is Flutter 3.50.2 / Dart 3.14.2; CI pins the latest verified stable patch, Flutter 3.50.3 / Dart 3.14.3. Android builds use JDK 21, Android Gradle Plugin 9.3.1, Gradle 9.5.0 and JVM target 21. AGP 9 built-in Kotlin is enabled (`android.builtInKotlin=true`); the app does not apply the legacy app-level Kotlin Gradle Plugin. Project files do not set the developer's global `JAVA_HOME`, Windows PATH or VS Code user settings.

For Android, install a JDK 21 distribution and select it for Flutter if Flutter detects another Java runtime:

```bash
flutter config --jdk-dir "/path/to/jdk-21"
flutter doctor -v
```

On Windows, use the installed JDK directory as the value. This command configures Flutter's Android JDK selection; it does not create a Java-specific terminal or replace PowerShell/Command Prompt.

## First run

```bash
python3 tool/bootstrap_platforms.py
flutter pub get
dart run flutter_launcher_icons
python3 tool/verify_platform_icons.py
```

On Windows, use `python` if `python3` is not registered. `bootstrap_platforms.py` creates the host folders needed for supported Flutter targets, applies the repository's platform metadata/permissions and obtains the checksum-verified Gradle Wrapper JAR. Generated local SDK paths are ignored by Git.

## Validation

```bash
python3 -m unittest discover -s tool -p 'test_*.py' -v
python3 tool/check_release_version.py
python3 tool/validate_source_contracts.py --require-resolved-editors
dart format --output=none --set-exit-if-changed lib test
flutter analyze --fatal-infos
flutter test --reporter expanded
```

Run `flutter pub get` before strict source-contract validation. Commit the resulting `pubspec.lock` when updating dependencies. Formatting checks and build commands never apply automatic source fixes. `tool/build.py` now treats formatting as a check-only gate and fails rather than rewriting Dart files.

## Build targets

```bash
python3 tool/build.py android
python3 tool/build.py web
flutter build windows
python3 tool/build.py linux
python3 tool/build.py macos
python3 tool/build.py ios
```

`python3 tool/build.py all` selects the targets available on the current host. Android builds require JDK 21. Windows desktop builds require an x86_64 host, the Visual Studio C++ workload, Windows SDK and the C++ ATL component required by Windows secure storage (`atlstr.h`, `atlbase.h` and x64 `atls.lib`); run `powershell -NoProfile -ExecutionPolicy Bypass -File .\tool\ensure_windows_atl.ps1 -InstallATL` to request the Visual Studio component. The bundled FFmpeg native binary is x64. Linux desktop builds are x86_64 only and require Clang, CMake, Ninja, GTK, D-Bus, libmpv, JSON-GLib and libsecret development/runtime packages. The installed Linux session must provide a Secret Service implementation (for example GNOME Keyring or KWallet) for secure app-lock storage. Apple targets require macOS and Xcode. iOS distribution also requires an appropriate signing identity and provisioning profile.

Every standard run/build uses `lib/main.dart`, a small stable bridge to the unchanged application implementation in `lib/AmitarGalleryPlayer.dart`. The build tool repairs a Flutter counter-demo `main.dart` before compiling, verifies the Android Java major version and Gradle Wrapper JAR checksum before invoking Gradle, and places output bundles and SHA-256 manifests in `dist/`.

If a prior `flutter create .` replaced the bridge, run `python tool/ensure_flutter_entrypoint.py` before the normal Flutter commands. For Web, use `python tool/ensure_flutter_entrypoint.py`, `flutter pub get`, `flutter run -d chrome` and `flutter build web --release`.

For the one-command Windows Release, install the Visual Studio C++ ATL component required by `flutter_secure_storage_windows`, then run `flutter build windows` from the project root. The CMake install hook first creates `dist/AmitarGalleryPlayer-1.0.0-Windows-x64-Portable.zip` from the complete Flutter Release bundle. It then attempts to create `dist/AmitarGalleryPlayer-1.0.0-Windows-x64-Setup.exe` with Inno Setup 6/7 when `ISCC.exe` is available. Missing Inno Setup or an installer compilation error is non-fatal: the portable ZIP remains the required output and the Flutter build can still succeed. The installer log is `build/windows/installer/installer-build.log`. The Runner and installer use the same real multi-resolution Windows ICO derived from `assets/icons/app-icon-1024.png`.

## Network and package mirrors

If a registry is unreachable, use a trusted endpoint specific to that package ecosystem. Flutter/Dart require two separate endpoints: `PUB_HOSTED_URL` for Pub and `FLUTTER_STORAGE_BASE_URL` for Flutter SDK/engine artifacts. See [Package mirrors](PACKAGE_MIRRORS.md) and [آینه‌های بسته](PACKAGE_MIRRORS_FA.md). Do not commit per-user mirror variables or registry tokens.

For Android dependency resolution, Maven Central, Google's Maven repository and the Gradle Plugin Portal are distinct repositories. The project retains canonical repository fallbacks and supports an optional HTTPS override for Google's Maven mirror via `AMITAR_GOOGLE_MAVEN_MIRROR`.

## CI

GitHub Actions checks formatting without rewriting Dart files, Python tooling, source contracts, Flutter analysis and tests, then builds Linux/Android/Web, Windows and Apple targets on their corresponding runners. Each platform job uses the exact dependency lockfile produced by the quality job. After all platform jobs succeed on a branch push, a guarded bot job persists that lockfile and refreshes the canonical source checksum manifest; it does not auto-format Dart sources or apply analyzer fixes. Version-tag releases require publisher Android signing secrets; Apple artifacts remain unsigned validation outputs until publisher signing/notarization is configured.


## Windows installer from the standard Flutter command

The Release install hook creates and verifies the portable ZIP before attempting the optional Inno Setup package. Inno Setup 7 is detected at `C:/Program Files/Inno Setup 7/ISCC.exe` (the IDE `ISIDE.exe` is not the command-line compiler). A developer override is also supported with `-DAGP_ISCC_EXECUTABLE=<full path>`. Run only `flutter build windows`; the portable ZIP is always the baseline deliverable and a Setup EXE is added when compilation succeeds. Diagnostics are persisted to `build/windows/installer/installer-build.log`.

## Native preview prerequisites

`stream_thumbnail` supports Android, iOS, macOS, Windows, Linux and Web. Windows video decoding depends on the Windows Media Feature Pack (not included in some N/KN editions). Linux native builds require FFmpeg and libwebp development packages; video thumbnail generation also depends on the local FFmpeg/runtime availability. `media_metadata` uses platform-native metadata APIs; Linux embedded audio tags require TagLib (`libtag1-dev` on Debian/Ubuntu), while video-frame extraction uses FFmpeg. Web audio artwork parsing is limited to embedded MP3 ID3 APIC and FLAC PICTURE blocks; remote media is not downloaded just to create previews.

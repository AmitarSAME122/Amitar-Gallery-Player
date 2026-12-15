@echo off
setlocal EnableExtensions
set "BUILD_MODE=release"
if /I "%~1"=="-Build" if not "%~2"=="" set "BUILD_MODE=%~2"
if /I not "%BUILD_MODE%"=="release" if /I not "%BUILD_MODE%"=="debug" (
  echo Usage: tool\repair_android_build.bat [-Build release^|debug]
  exit /b 2
)
pushd "%~dp0.." || exit /b 1

echo [1/8] Generating/repairing platform hosts...
python tool\bootstrap_platforms.py
if errorlevel 1 goto :failed

echo [2/8] Resolving Flutter packages...
call flutter pub get
if errorlevel 1 goto :failed

echo [3/8] Applying safe Dart fixes and formatting...
call dart fix --apply
if errorlevel 1 goto :failed
call dart format lib test
if errorlevel 1 goto :failed

echo [4/8] Static analysis...
call flutter analyze --fatal-infos
if errorlevel 1 goto :failed

echo [5/8] Running Flutter tests...
call flutter test
if errorlevel 1 goto :failed

echo [6/8] Rebuilding only local generated outputs/caches...
if exist android\gradlew.bat call android\gradlew.bat --stop
call flutter clean
if errorlevel 1 goto :failed
if exist android\.gradle rmdir /s /q android\.gradle
if exist android\app\build rmdir /s /q android\app\build
call flutter pub get
if errorlevel 1 goto :failed

echo [7/8] Regenerating and validating source checksums...
python tool\update_source_checksums.py
if errorlevel 1 goto :failed
python tool\verify_source_checksums.py
if errorlevel 1 goto :failed

echo [8/8] Building Android APK (%BUILD_MODE%)...
if /I "%BUILD_MODE%"=="debug" (
  call flutter build apk --debug
) else (
  call flutter build apk --release
)
if errorlevel 1 goto :failed

echo.
echo SUCCESS: Android APK build completed.
popd
exit /b 0

:failed
set "RESULT=%ERRORLEVEL%"
echo.
echo FAILED with exit code %RESULT%. Review the first failing step above.
echo Project-local outputs may have been cleaned; user files and global Gradle caches were not touched.
popd
exit /b %RESULT%

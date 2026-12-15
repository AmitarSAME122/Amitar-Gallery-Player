@echo off
setlocal
cd /d "%~dp0\.."
python tool/ensure_flutter_entrypoint.py
if errorlevel 1 exit /b %ERRORLEVEL%
if not exist "android\app\build.gradle.kts" (
  echo [AmitarGalleryPlayer] Android host is missing; generating Flutter platform hosts...
  python tool/bootstrap_platforms.py
  if errorlevel 1 exit /b %ERRORLEVEL%
)
flutter pub get
if errorlevel 1 exit /b %ERRORLEVEL%
python tool/update_source_checksums.py
if errorlevel 1 exit /b %ERRORLEVEL%
flutter build apk --release --split-per-abi %*
if errorlevel 1 exit /b %ERRORLEVEL%
echo Split APK files are in build\app\outputs\flutter-apk
exit /b 0

@echo off
setlocal EnableExtensions
pushd "%~dp0.." || exit /b 1
if exist "web\index.html" goto :web_host_ready
echo Creating Flutter platform hosts, including the Web runner...
python tool\bootstrap_platforms.py
if errorlevel 1 goto :failed
:web_host_ready
python tool\ensure_flutter_entrypoint.py
if errorlevel 1 goto :failed
flutter pub get
if errorlevel 1 goto :failed
python tool\update_source_checksums.py
if errorlevel 1 goto :failed
flutter build web --release --target lib/main.dart %*
if errorlevel 1 goto :failed
echo Web release output: build\web
set "RESULT=0"
popd
exit /b %RESULT%

:failed
set "RESULT=%ERRORLEVEL%"
popd
exit /b %RESULT%

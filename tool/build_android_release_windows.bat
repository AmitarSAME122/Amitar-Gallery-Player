@echo off
setlocal
cd /d "%~dp0\.."

rem Google Maven hosts Android Gradle Plugin / AndroidX artifacts only.
rem media_kit's libmpv JARs are GitHub Release assets and are separately
rem prefetched with curl + upstream checksum verification by tool/build.py.
call tool\check_android_maven_windows.bat
if errorlevel 1 exit /b %ERRORLEVEL%

echo Building and validating Android release APKs and App Bundle...
python tool\build.py android
if errorlevel 1 exit /b %ERRORLEVEL%

echo Verified Android outputs and SHA-256 manifest are available in dist\.
exit /b 0

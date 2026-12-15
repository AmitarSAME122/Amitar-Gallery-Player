@echo off
setlocal
cd /d "%~dp0\.."
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0check_android_maven_windows.ps1" %*
exit /b %ERRORLEVEL%

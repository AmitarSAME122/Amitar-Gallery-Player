@echo off
setlocal EnableExtensions
pushd "%~dp0.." || exit /b 1
python "%~dp0bootstrap_platforms.py" %*
set "RESULT=%ERRORLEVEL%"
popd
exit /b %RESULT%

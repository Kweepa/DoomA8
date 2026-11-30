@echo off
setlocal
cd /d "%~dp0"

REM build-bbc.bat         -> doombbc.ssd (runs the A8 build first; intermediates in build\bbc)
REM build-bbc.bat --no-a8 -> reuse the existing A8 outputs

if exist "%~dp0setup-env.bat" call "%~dp0setup-env.bat"

python tools\build_bbc.py %*
exit /b %errorlevel%

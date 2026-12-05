@echo off
setlocal
cd /d "%~dp0"

REM build-a2.bat          -> build\a2\doomapple.dsk (runs the BBC and A8 builds first)
REM build-a2.bat --no-bbc -> reuse the existing BBC and A8 outputs

if exist "%~dp0setup-env.bat" call "%~dp0setup-env.bat"

tasklist /fi "imagename eq AppleWin.exe" | "%SystemRoot%\System32\find.exe" /i "AppleWin.exe" >nul
if not errorlevel 1 (
  echo AppleWin is running and holds the disk image open. Close it, then run this again.
  exit /b 1
)

if /i "%~1"=="--no-bbc" goto a2
call "%~dp0build-bbc.bat"
if errorlevel 1 exit /b 1

:a2
python tools\build_a2.py
exit /b %errorlevel%

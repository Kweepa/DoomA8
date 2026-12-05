@echo off
setlocal
cd /d "%~dp0"

REM Boots build\a2\doomapple.dsk in AppleWin as an enhanced IIe.
REM Builds the disk first if it is missing (tools\build_a2.py, after build-bbc.bat).
if exist "%~dp0setup-env.bat" call "%~dp0setup-env.bat"
if not defined APPLEWIN set "APPLEWIN=C:\app\AppleWin\AppleWin.exe"

set "DSK=%~dp0build\a2\doomapple.dsk"
if not exist "%DSK%" python tools\build_a2.py
if not exist "%DSK%" (
  echo %DSK% was not built
  exit /b 1
)
if not exist "%APPLEWIN%" (
  echo AppleWin not found at %APPLEWIN% - set APPLEWIN in setup-env.bat
  exit /b 1
)
tasklist /fi "imagename eq AppleWin.exe" | "%SystemRoot%\System32\find.exe" /i "AppleWin.exe" >nul
if not errorlevel 1 (
  echo AppleWin is already running. Close it, then run this again.
  pause
  exit /b 1
)
start "" "%APPLEWIN%" -model apple2ee -d1 "%DSK%"

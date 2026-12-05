@echo off
setlocal
cd /d "%~dp0"

REM Boots build\a2\colour.dsk (the colour scheme test) in AppleWin as an enhanced IIe.
REM Builds the disk first if it is missing (tools\a2_colour.py).
if exist "%~dp0setup-env.bat" call "%~dp0setup-env.bat"
if not defined APPLEWIN set "APPLEWIN=C:\app\AppleWin\AppleWin.exe"

set "DSK=%~dp0build\a2\colour.dsk"
if not exist "%DSK%" python tools\a2_colour.py
if not exist "%DSK%" (
  echo %DSK% was not built
  exit /b 1
)
if not exist "%APPLEWIN%" (
  echo AppleWin not found at %APPLEWIN% - set APPLEWIN in setup-env.bat
  exit /b 1
)
start "" "%APPLEWIN%" -model apple2ee -d1 "%DSK%"

@echo off
setlocal
cd /d "%~dp0"

REM Boots cpc/build/game/doomcpc.dsk in WinAPE and types RUN"DOOM.
if exist "%~dp0setup-env.bat" call "%~dp0setup-env.bat"
if not defined WINAPE set "WINAPE=C:\app\WinApe\WinApe.exe"

set "DSK=%~dp0cpc\build\game\doomcpc.dsk"
if not exist "%DSK%" (
  echo %DSK% missing - run build-cpcgame.bat first
  exit /b 1
)
if not exist "%WINAPE%" (
  echo WinAPE not found at %WINAPE% - set WINAPE in setup-env.bat
  exit /b 1
)
start "" "%WINAPE%" "%DSK%" /A:DOOM

@echo off
setlocal
cd /d "%~dp0"

REM Boots doomzx.dsk in Fuse as a +3 (Loader).  run-zx.bat snap: the menu + E1M1 snapshot instead.
if exist "%~dp0setup-env.bat" call "%~dp0setup-env.bat"
if not defined FUSE set "FUSE=C:\app\fuse\fuse.exe"
if not exist "%FUSE%" (
  echo Fuse not found at %FUSE% - set FUSE in setup-env.bat
  exit /b 1
)

if /i "%~1"=="snap" (
  set "IMG=%~dp0zx\build\game\doomzx.z80"
) else (
  set "IMG=%~dp0doomzx.dsk"
)
if not exist "%IMG%" (
  echo %IMG% missing - run build-zx.bat first
  exit /b 1
)
if /i "%~1"=="snap" (
  start "" "%FUSE%" --machine plus3 "%IMG%"
) else (
  start "" "%FUSE%" --machine plus3 --plus3disk "%IMG%"
)

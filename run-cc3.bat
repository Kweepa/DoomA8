@echo off
setlocal
cd /d "%~dp0"

REM Boots doomcc3.dsk in XRoar as a 128K CoCo 3 with an RGB monitor.  run-cc3.bat composite: a TV instead
REM (then choose Composite in the game's Options).
if exist "%~dp0setup-env.bat" call "%~dp0setup-env.bat"
if not defined XROAR set "XROAR=C:\app\xroar\xroar.exe"
if not exist "%XROAR%" (
  echo XRoar not found at %XROAR% - set XROAR in setup-env.bat
  exit /b 1
)
if not exist "%~dp0doomcc3.dsk" (
  echo doomcc3.dsk missing - run build-cc3.bat first
  exit /b 1
)
python "%~dp0tools\cc3_xroar.py" play %*

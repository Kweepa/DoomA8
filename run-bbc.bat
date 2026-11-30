@echo off
setlocal
cd /d "%~dp0"

REM Boots doombbc.ssd in BeebEm as a Master 128 (private data dir, see tools\bbc_run.py).
if exist "%~dp0setup-env.bat" call "%~dp0setup-env.bat"

python tools\bbc_run.py --play "%~dp0doombbc.ssd"
exit /b %errorlevel%

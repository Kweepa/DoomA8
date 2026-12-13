@echo off
rem CoCo 3 game: doomcc3.dsk (all levels; also cc3\build\doomcc3.dsk). See cc3\README.md.
rem Needs Python with Pillow and numpy, and lwtools (env LWTOOLS, else C:\dev\tools\lwtools).
if exist "%~dp0setup-env.bat" call "%~dp0setup-env.bat"
python "%~dp0tools\cc3_dsk.py" || exit /b 1

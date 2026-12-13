@echo off
rem ZX Spectrum +3 game: doomzx.dsk (all levels; also zx\build\disk\doomzx.dsk) and
rem zx\build\game\doomzx.z80 (menu + E1M1 snapshot). See zx\README.md.
rem Needs Python with Pillow and numpy, and RGBDS (env RGBDS, else C:\dev\tools\rgbds).
python "%~dp0tools\zx_game.py" || exit /b 1
python "%~dp0tools\zx_dsk.py" || exit /b 1

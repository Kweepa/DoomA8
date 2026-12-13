@echo off
rem CPC 6128 game: cpc\build\game\doomcpc.dsk (all levels) and doomcpc.sna (menu + E1M1).
rem Needs Python with Pillow and numpy, and RGBDS (env RGBDS, else C:\dev\tools\rgbds).
python "%~dp0tools\cpc_game.py" || exit /b 1
python "%~dp0tools\cpc_dsk.py" || exit /b 1

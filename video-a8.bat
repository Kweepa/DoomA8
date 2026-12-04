@echo off
setlocal
cd /d "%~dp0"

REM video-a8.bat -> dooma8_video.atr from video\scenarios.json (tools\video_build.py), then Altirra.
REM Extra arguments go to tools\video_build.py, e.g. --scenarios video\other.json
if exist "%~dp0setup-env.bat" call "%~dp0setup-env.bat"

python tools\video_build.py a8 --run %*
exit /b %errorlevel%

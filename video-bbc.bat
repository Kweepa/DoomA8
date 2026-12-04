@echo off
setlocal
cd /d "%~dp0"

REM video-bbc.bat -> doombbc_video.ssd from video\scenarios.json (tools\video_build.py), then BeebEm.
REM Extra arguments go to tools\video_build.py, e.g. --scenarios video\other.json
if exist "%~dp0setup-env.bat" call "%~dp0setup-env.bat"

python tools\video_build.py bbc --run %*
exit /b %errorlevel%

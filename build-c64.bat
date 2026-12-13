@echo off
call "%~dp0setup-env.bat"
python "%~dp0tools\build_c64.py" %*
if errorlevel 1 exit /b 1

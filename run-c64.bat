@echo off
call "%~dp0setup-env.bat"
set "DISK=%~dp0doomc64-krill.d64"
set "TDE=-drive8truedrive"
if /I "%~1"=="kernal" (
    set "DISK=%~dp0doomc64.d64"
    set "TDE=+drive8truedrive"
    shift
) else if /I "%~1"=="krill" (
    shift
)
if not exist "%DISK%" (
    echo Missing "%DISK%" - run build-c64.bat first.
    exit /b 1
)
"%VICE%" -autostart "%DISK%" %TDE% -mouse -controlport1device 3 %1 %2 %3 %4 %5 %6 %7 %8 %9

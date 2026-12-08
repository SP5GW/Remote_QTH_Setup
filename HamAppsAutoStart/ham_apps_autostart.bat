@echo off
title Ham Radio Startup

powershell.exe ^
    -NoProfile ^
    -ExecutionPolicy Bypass ^
    -NoExit ^
    -File "%~dp0ham_apps_autostart.ps1"

echo.
echo Script finished with exit code %ERRORLEVEL%
pause
@echo off
title Ham Radio Shutdown

powershell.exe ^
    -NoProfile ^
    -ExecutionPolicy Bypass ^
    -File "%~dp0ham_apps_shutdown.ps1"

pause >nul

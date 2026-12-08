@echo off
setlocal

:: ------------------------------------------------------------
:: Windows Crash Analysis launcher
:: Automatically requests Administrator privileges.
:: Runs analysis for the current calendar day only.
:: ------------------------------------------------------------

:: Check for Administrator privileges.
net session >nul 2>&1

if %errorlevel% neq 0 (
    echo Requesting Administrator privileges...

    powershell.exe -NoProfile -ExecutionPolicy Bypass ^
        -Command "Start-Process -FilePath '%~f0' -Verb RunAs"

    exit /b
)

:: We are now running elevated.
cd /d "%~dp0"

cls
echo ============================================================
echo                 WINDOWS CRASH ANALYSIS
echo ============================================================
echo.
echo Running as Administrator.
echo.
echo Script: %~dp0AbnormalEvents.ps1
echo.
echo ------------------------------------------------------------
echo.

:: Run the PowerShell crash-analysis script.

powershell.exe -NoProfile -ExecutionPolicy Bypass ^
    -File "%~dp0AbnormalEvents.ps1"

:: Limit analysis to one day interval.
:: IMPORTANT: -Days 1 must be outside the quoted script filename.
::powershell.exe -NoProfile -ExecutionPolicy Bypass ^
::    -File "%~dp0AbnormalEvents.ps1" -Days 1

:: Print more detailed information.
:: IMPORTANT: -VerboseMessages must be outside the quoted script filename.
::powershell.exe -NoProfile -ExecutionPolicy Bypass ^
::    -File "%~dp0AbnormalEvents.ps1" -VerboseMessages

set "PS_EXIT_CODE=%errorlevel%"

echo.
echo ------------------------------------------------------------

if "%PS_EXIT_CODE%"=="0" (
    echo Analysis finished.
) else (
    echo PowerShell script returned error code %PS_EXIT_CODE%.
)

echo ------------------------------------------------------------
echo.
pause

endlocal
exit /b %PS_EXIT_CODE%
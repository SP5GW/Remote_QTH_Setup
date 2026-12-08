```bat
@echo off
setlocal EnableExtensions EnableDelayedExpansion
title Windows Time Synchronization Utility

REM ============================================================
REM WINDOWS TIME SYNCHRONIZATION UTILITY
REM
REM Manual-use script for Windows 10.
REM
REM Features:
REM   - Checks for Administrator privileges
REM   - Requests elevation through UAC if required
REM   - Checks Windows Time service
REM   - Starts Windows Time service if necessary
REM   - Shows synchronization status before resync
REM   - Forces immediate time synchronization
REM   - Shows synchronization status after resync
REM   - Displays a clear final result
REM   - Waits for a key press before closing
REM
REM Logging levels:
REM   [INFO]    Normal operation and status
REM   [WARNING] Non-critical issue
REM   [ERROR]   Operation failed
REM ============================================================


REM ============================================================
REM CHECK ADMINISTRATOR PRIVILEGES
REM ============================================================

net session >nul 2>&1

if errorlevel 1 (
    cls
    echo ============================================================
    echo          WINDOWS TIME SYNCHRONIZATION UTILITY
    echo ============================================================
    echo.
    echo [%DATE% %TIME%] [WARNING] Administrator privileges are required.
    echo [%DATE% %TIME%] [INFO] Requesting elevation through UAC...
    echo.

    powershell.exe -NoProfile -ExecutionPolicy Bypass ^
        -Command "Start-Process -FilePath '%~f0' -Verb RunAs"

    if errorlevel 1 (
        echo.
        echo [%DATE% %TIME%] [ERROR] Failed to request Administrator privileges.
        echo.
        echo Press any key to close...
        pause >nul
        exit /b 1
    )

    REM Elevated instance started successfully.
    REM Close the current non-elevated instance.
    exit /b 0
)


REM ============================================================
REM START
REM ============================================================

cls

echo ============================================================
echo          WINDOWS TIME SYNCHRONIZATION UTILITY
echo ============================================================
echo.
echo [%DATE% %TIME%] [INFO] Administrator privileges confirmed.
echo.


REM ============================================================
REM STEP 1 - CHECK WINDOWS TIME SERVICE
REM ============================================================

echo ------------------------------------------------------------
echo [%DATE% %TIME%] [INFO] Checking Windows Time service...
echo ------------------------------------------------------------

sc query w32time | find "RUNNING" >nul

if errorlevel 1 (
    echo [%DATE% %TIME%] [WARNING] Windows Time service is not running.
    echo [%DATE% %TIME%] [INFO] Attempting to start Windows Time service...

    net start w32time >nul 2>&1

    if errorlevel 1 (
        echo [%DATE% %TIME%] [ERROR] Failed to start Windows Time service.
        set "FINAL_RESULT=FAILED"
        goto FINAL
    )

    echo [%DATE% %TIME%] [INFO] Windows Time service started successfully.
) else (
    echo [%DATE% %TIME%] [INFO] Windows Time service is running.
)

echo.


REM ============================================================
REM STEP 2 - STATUS BEFORE RESYNC
REM ============================================================

echo ------------------------------------------------------------
echo [%DATE% %TIME%] [INFO] Synchronization status BEFORE resync
echo ------------------------------------------------------------

w32tm /query /status

if errorlevel 1 (
    echo.
    echo [%DATE% %TIME%] [WARNING] Unable to retrieve synchronization status.
)

echo.

echo ------------------------------------------------------------
echo [%DATE% %TIME%] [INFO] Current Windows Time source
echo ------------------------------------------------------------

w32tm /query /source

if errorlevel 1 (
    echo.
    echo [%DATE% %TIME%] [WARNING] Unable to retrieve current time source.
)

echo.


REM ============================================================
REM STEP 3 - FORCE RESYNC
REM ============================================================

echo ------------------------------------------------------------
echo [%DATE% %TIME%] [INFO] Requesting immediate time synchronization...
echo ------------------------------------------------------------

w32tm /resync /force

if errorlevel 1 (
    echo.
    echo [%DATE% %TIME%] [ERROR] Time synchronization request failed.
    set "FINAL_RESULT=FAILED"
    goto FINAL_STATUS
)

echo.
echo [%DATE% %TIME%] [INFO] Resync request completed successfully.
echo [%DATE% %TIME%] [INFO] Waiting 5 seconds for synchronization to settle...

timeout /t 5 /nobreak >nul

echo.


REM ============================================================
REM STEP 4 - STATUS AFTER RESYNC
REM ============================================================

:FINAL_STATUS

echo ------------------------------------------------------------
echo [%DATE% %TIME%] [INFO] Synchronization status AFTER resync
echo ------------------------------------------------------------

w32tm /query /status

if errorlevel 1 (
    echo.
    echo [%DATE% %TIME%] [ERROR] Unable to retrieve final synchronization status.
    set "FINAL_RESULT=FAILED"
    goto FINAL
)

echo.

echo ------------------------------------------------------------
echo [%DATE% %TIME%] [INFO] Time source AFTER resync
echo ------------------------------------------------------------

w32tm /query /source

if errorlevel 1 (
    echo.
    echo [%DATE% %TIME%] [WARNING] Unable to retrieve current time source.
)

echo.


REM ============================================================
REM STEP 5 - DETERMINE FINAL RESULT
REM ============================================================

w32tm /query /status | findstr /C:"Leap Indicator: 0" >nul

if errorlevel 1 (
    set "FINAL_RESULT=FAILED"
) else (
    set "FINAL_RESULT=OK"
)


REM ============================================================
REM FINAL RESULT
REM ============================================================

:FINAL

echo ============================================================

if /I "%FINAL_RESULT%"=="OK" (
    echo [%DATE% %TIME%] [INFO] TIME SYNCHRONIZATION OK
) else (
    echo [%DATE% %TIME%] [ERROR] TIME SYNCHRONIZATION FAILED
)

echo ============================================================
echo.
echo [%DATE% %TIME%] [INFO] Verify these fields above:
echo.
echo        Leap Indicator
echo        Stratum
echo        Last Successful Sync Time
echo        Source
echo.
echo [%DATE% %TIME%] [INFO] A healthy synchronized system normally shows:
echo.
echo        Leap Indicator : 0 ^(no warning^)
echo        Stratum        : greater than 0
echo        Source         : valid NTP server
echo.
echo ============================================================
echo.
echo Press any key to close...
pause >nul

endlocal
exit /b
```

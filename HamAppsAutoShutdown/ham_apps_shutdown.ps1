#requires -Version 5.1

# ============================================================
# Automatyczne zamykanie:
# VLC camera -> Relay Control GUI -> WSJT-X -> GridTracker2 -> Log4OM v2
#
# Skrypt:
# 1. Utrzymuje okno konsoli zawsze na wierzchu podczas zamykania.
# 2. Zamyka aplikacje w odwrotnej kolejnosci do skryptu startowego.
# 3. Najpierw wysyla standardowe zadanie zamkniecia okna.
# 4. Czeka na calkowite zakonczenie wszystkich procesow aplikacji.
# 5. Po przekroczeniu limitu czasu wymusza zakonczenie procesu.
# 6. Wyswietla przebieg w oknie konsoli.
# ============================================================


# -------------------- KONFIGURACJA --------------------

$Log4OMPath = "C:\Program Files (x86)\IW3HMH\Log4OM NextGen\L4ONG.exe"

$DXTrackerPath = "C:\Program Files\GridTracker2\GridTracker2\GridTracker2.exe"

$WSJTXPath = "C:\WSJT\wsjtx\bin\wsjtx.exe"

$RelayControlPath = "C:\1x4_Antenna_Selector\relay_ctrl_gui.exe"

$VLCPath = "C:\Program Files\VideoLAN\VLC\vlc.exe"


# Maksymalny czas na lagodne zamkniecie jednej aplikacji.
$ShutdownTimeoutSeconds = 30

# WSJT-X moze potrzebowac wiecej czasu na zapis ustawien i zamkniecie.
$WSJTXShutdownTimeoutSeconds = 90

# Maksymalny czas oczekiwania po wymuszonym zakonczeniu.
$ForcedShutdownTimeoutSeconds = 10


# -------------------- FUNKCJE --------------------

# Sterowanie stanem "zawsze na wierzchu" okna konsoli.
Add-Type @"
using System;
using System.Runtime.InteropServices;

public static class ShutdownConsoleWindowTopMost
{
    [DllImport("kernel32.dll")]
    public static extern IntPtr GetConsoleWindow();

    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool SetWindowPos(
        IntPtr hWnd,
        IntPtr hWndInsertAfter,
        int X,
        int Y,
        int cx,
        int cy,
        uint uFlags);

    public static readonly IntPtr HWND_TOPMOST = new IntPtr(-1);
    public static readonly IntPtr HWND_NOTOPMOST = new IntPtr(-2);

    public const uint SWP_NOSIZE = 0x0001;
    public const uint SWP_NOMOVE = 0x0002;
    public const uint SWP_SHOWWINDOW = 0x0040;
}
"@

function Set-ConsoleTopMost {
    $consoleWindow = [ShutdownConsoleWindowTopMost]::GetConsoleWindow()

    if ($consoleWindow -ne [IntPtr]::Zero) {
        [ShutdownConsoleWindowTopMost]::SetWindowPos(
            $consoleWindow,
            [ShutdownConsoleWindowTopMost]::HWND_TOPMOST,
            0,
            0,
            0,
            0,
            [ShutdownConsoleWindowTopMost]::SWP_NOMOVE -bor
            [ShutdownConsoleWindowTopMost]::SWP_NOSIZE -bor
            [ShutdownConsoleWindowTopMost]::SWP_SHOWWINDOW
        ) | Out-Null
    }
}

function Reset-ConsoleTopMost {
    $consoleWindow = [ShutdownConsoleWindowTopMost]::GetConsoleWindow()

    if ($consoleWindow -ne [IntPtr]::Zero) {
        [ShutdownConsoleWindowTopMost]::SetWindowPos(
            $consoleWindow,
            [ShutdownConsoleWindowTopMost]::HWND_NOTOPMOST,
            0,
            0,
            0,
            0,
            [ShutdownConsoleWindowTopMost]::SWP_NOMOVE -bor
            [ShutdownConsoleWindowTopMost]::SWP_NOSIZE -bor
            [ShutdownConsoleWindowTopMost]::SWP_SHOWWINDOW
        ) | Out-Null
    }
}

function Write-Log {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Message,

        [ValidateSet("INFO", "OK", "WARNING", "ERROR")]
        [string]$Level = "INFO"
    )

    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $line = "$timestamp [$Level] $Message"

    Write-Host $line
}

function Get-ProcessesByExecutable {
    param(
        [Parameter(Mandatory = $true)]
        [string]$ExecutablePath
    )

    $expectedPath = [System.IO.Path]::GetFullPath($ExecutablePath)
    $matchingProcesses = @()

    foreach ($process in (Get-Process -ErrorAction SilentlyContinue)) {
        try {
            if (
                -not $process.HasExited -and
                $process.Path -and
                ([System.IO.Path]::GetFullPath($process.Path) -ieq $expectedPath)
            ) {
                $matchingProcesses += $process
            }
        }
        catch {
            # Proces mogl zakonczyc sie podczas pobierania informacji.
        }
    }

    return @($matchingProcesses)
}

function Confirm-Log4OMCloseDialog {
    param(
        [Parameter(Mandatory = $true)]
        [int[]]$ProcessIds,

        [int]$TimeoutSeconds = 10
    )

    Write-Log `
        -Message "Czekam na okno potwierdzenia zamkniecia Log4OM i automatycznie wybieram domyslna odpowiedz." `
        -Level "INFO"

    try {
        $shell = New-Object -ComObject WScript.Shell
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

        while ($stopwatch.Elapsed.TotalSeconds -lt $TimeoutSeconds) {
            foreach ($processId in $ProcessIds) {
                try {
                    if ($shell.AppActivate($processId)) {
                        Start-Sleep -Milliseconds 500
                        $shell.SendKeys("{ENTER}")

                        Write-Log `
                            -Message "Wyslano potwierdzenie zamkniecia do Log4OM (PID: $processId)." `
                            -Level "INFO"

                        return $true
                    }
                }
                catch {
                    # Proces lub okno moglo zniknac podczas aktywacji.
                }
            }

            Start-Sleep -Milliseconds 500
        }
    }
    catch {
        Write-Log `
            -Message "Nie mozna uruchomic automatycznego potwierdzenia okna Log4OM. $($_.Exception.Message)" `
            -Level "WARNING"

        return $false
    }

    Write-Log `
        -Message "Nie znaleziono okna potwierdzenia Log4OM w wyznaczonym czasie." `
        -Level "WARNING"

    return $false
}

function Wait-ForApplicationClosed {
    param(
        [Parameter(Mandatory = $true)]
        [string]$ExecutablePath,

        [Parameter(Mandatory = $true)]
        [string]$ProgramName,

        [Parameter(Mandatory = $true)]
        [int]$TimeoutSeconds
    )

    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

    while ($stopwatch.Elapsed.TotalSeconds -lt $TimeoutSeconds) {
        $remainingProcesses = @(Get-ProcessesByExecutable -ExecutablePath $ExecutablePath)

        if ($remainingProcesses.Count -eq 0) {
            Write-Log `
                -Message "$ProgramName zostal calkowicie zamkniety." `
                -Level "OK"

            return $true
        }

        Start-Sleep -Milliseconds 500
    }

    return $false
}

function Stop-ApplicationSafe {
    param(
        [Parameter(Mandatory = $true)]
        [string]$ExecutablePath,

        [Parameter(Mandatory = $true)]
        [string]$ProgramName,

        [int]$TimeoutSeconds = 30,

        [int]$ForcedTimeoutSeconds = 10,

        [switch]$ConfirmLog4OMDialog
    )

    $processes = @(Get-ProcessesByExecutable -ExecutablePath $ExecutablePath)

    if ($processes.Count -eq 0) {
        Write-Log `
            -Message "$ProgramName nie jest uruchomiony. Przechodze do nastepnej aplikacji." `
            -Level "OK"

        return $true
    }

    $processIds = ($processes | ForEach-Object { $_.Id }) -join ", "
    Write-Log `
        -Message "Rozpoczynam zamykanie $ProgramName. PID: $processIds." `
        -Level "INFO"

    $closeRequestSent = $false

    # Najpierw zamykamy proces lub procesy posiadajace glowne okno.
    foreach ($process in $processes) {
        try {
            $process.Refresh()

            if (-not $process.HasExited -and $process.MainWindowHandle -ne 0) {
                if ($process.CloseMainWindow()) {
                    Write-Log `
                        -Message "Wyslano standardowe zadanie zamkniecia do $ProgramName (PID: $($process.Id))." `
                        -Level "INFO"

                    $closeRequestSent = $true
                }
            }
        }
        catch {
            Write-Log `
                -Message "Nie mozna wyslac zadania zamkniecia do procesu $ProgramName PID $($process.Id)." `
                -Level "WARNING"
        }
    }

    if ($closeRequestSent -and $ConfirmLog4OMDialog) {
        Confirm-Log4OMCloseDialog `
            -ProcessIds @($processes | ForEach-Object { $_.Id }) `
            -TimeoutSeconds 10 | Out-Null
    }

    if (-not $closeRequestSent) {
        Write-Log `
            -Message "$ProgramName nie udostepnia glownego okna do lagodnego zamkniecia. Proces zostanie zatrzymany." `
            -Level "WARNING"

        foreach ($process in $processes) {
            try {
                Stop-Process -Id $process.Id -ErrorAction Stop
            }
            catch {
                # Proces mogl juz sie zakonczyc.
            }
        }
    }

    Write-Log `
        -Message "Czekam na zakonczenie programu $ProgramName (maksymalnie $TimeoutSeconds sekund)." `
        -Level "INFO"

    if (
        Wait-ForApplicationClosed `
            -ExecutablePath $ExecutablePath `
            -ProgramName $ProgramName `
            -TimeoutSeconds $TimeoutSeconds
    ) {
        return $true
    }

    $remainingProcesses = @(Get-ProcessesByExecutable -ExecutablePath $ExecutablePath)

    if ($remainingProcesses.Count -gt 0) {
        $remainingIds = ($remainingProcesses | ForEach-Object { $_.Id }) -join ", "

        Write-Log `
            -Message "$ProgramName nie zamknal sie w wymaganym czasie. Wymuszam zakonczenie PID: $remainingIds." `
            -Level "WARNING"

        foreach ($process in $remainingProcesses) {
            try {
                Stop-Process -Id $process.Id -Force -ErrorAction Stop
            }
            catch {
                Write-Log `
                    -Message "Nie udalo sie wymusic zakonczenia $ProgramName PID $($process.Id). $($_.Exception.Message)" `
                    -Level "ERROR"
            }
        }
    }

    Write-Log `
        -Message "Czekam na potwierdzenie wymuszonego zamkniecia programu $ProgramName." `
        -Level "INFO"

    if (
        Wait-ForApplicationClosed `
            -ExecutablePath $ExecutablePath `
            -ProgramName $ProgramName `
            -TimeoutSeconds $ForcedTimeoutSeconds
    ) {
        return $true
    }

    Write-Log `
        -Message "$ProgramName nadal posiada aktywny proces po probie wymuszonego zamkniecia." `
        -Level "ERROR"

    return $false
}


# -------------------- START PROCEDURY ZAMYKANIA --------------------

Set-ConsoleTopMost

Write-Log -Message "Rozpoczecie automatycznego zamykania programow."

Write-Log -Message "======================================================================" -Level "WARNING"
Write-Log -Message "  UWAGA: TRWA SEKWENCJA ZAMYKANIA APLIKACJI HAM RADIO!" -Level "WARNING"
Write-Log -Message "  NIE URUCHAMIAJ ANI NIE ZAMYKAJ RECZNIE APLIKACJI PODCZAS PROCEDURY." -Level "WARNING"
Write-Log -Message "  ZACZEKAJ NA KONCOWY KOMUNIKAT POTWIERDZAJACY PELNE ZAMKNIECIE." -Level "WARNING"
Write-Log -Message "======================================================================" -Level "WARNING"

$shutdownSuccessful = $true


# -------------------- VLC CAMERA --------------------

if (-not (
    Stop-ApplicationSafe `
        -ExecutablePath $VLCPath `
        -ProgramName "VLC camera" `
        -TimeoutSeconds $ShutdownTimeoutSeconds `
        -ForcedTimeoutSeconds $ForcedShutdownTimeoutSeconds
)) {
    $shutdownSuccessful = $false
}


# -------------------- RELAY CONTROL GUI --------------------

if (-not (
    Stop-ApplicationSafe `
        -ExecutablePath $RelayControlPath `
        -ProgramName "Relay Control GUI" `
        -TimeoutSeconds $ShutdownTimeoutSeconds `
        -ForcedTimeoutSeconds $ForcedShutdownTimeoutSeconds
)) {
    $shutdownSuccessful = $false
}


# -------------------- WSJT-X --------------------

if (-not (
    Stop-ApplicationSafe `
        -ExecutablePath $WSJTXPath `
        -ProgramName "WSJT-X" `
        -TimeoutSeconds $WSJTXShutdownTimeoutSeconds `
        -ForcedTimeoutSeconds $ForcedShutdownTimeoutSeconds
)) {
    $shutdownSuccessful = $false
}


# -------------------- GRIDTRACKER2 --------------------

if (-not (
    Stop-ApplicationSafe `
        -ExecutablePath $DXTrackerPath `
        -ProgramName "GridTracker2" `
        -TimeoutSeconds $ShutdownTimeoutSeconds `
        -ForcedTimeoutSeconds $ForcedShutdownTimeoutSeconds
)) {
    $shutdownSuccessful = $false
}


# -------------------- LOG4OM V2 --------------------

if (-not (
    Stop-ApplicationSafe `
        -ExecutablePath $Log4OMPath `
        -ProgramName "Log4OM v2" `
        -TimeoutSeconds $ShutdownTimeoutSeconds `
        -ForcedTimeoutSeconds $ForcedShutdownTimeoutSeconds `
        -ConfirmLog4OMDialog
)) {
    $shutdownSuccessful = $false
}


# -------------------- KONIEC PROCEDURY --------------------

if ($shutdownSuccessful) {
    Write-Log `
        -Message "Wszystkie skonfigurowane aplikacje zostaly zamkniete w wymaganej kolejnosci." `
        -Level "OK"

    Write-Log -Level "OK" -Message "======================================================================"
    Write-Log -Level "OK" -Message "  SHUTDOWN SEQUENCE COMPLETED SUCCESSFULLY."
    Write-Log -Level "OK" -Message "  ALL CONFIGURED APPLICATIONS ARE NOW CLOSED."
    Write-Log -Level "OK" -Message "  THE HAM RADIO SYSTEM CAN NOW BE SAFELY SHUT DOWN."
    Write-Log -Level "OK" -Message "======================================================================"

    Reset-ConsoleTopMost
    exit 0
}
else {
    Write-Log `
        -Message "Sekwencja zamykania zakonczyla sie z co najmniej jednym bledem." `
        -Level "ERROR"

    Write-Log -Level "ERROR" -Message "======================================================================"
    Write-Log -Level "ERROR" -Message "  SHUTDOWN SEQUENCE FINISHED WITH ERRORS."
    Write-Log -Level "ERROR" -Message "  CHECK THE LOG ABOVE AND VERIFY RUNNING APPLICATIONS."
    Write-Log -Level "ERROR" -Message "======================================================================"

    Reset-ConsoleTopMost
    exit 1
}

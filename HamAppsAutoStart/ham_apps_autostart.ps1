#requires -Version 5.1

# ============================================================
# Automatyczny start:
# Log4OM v2 -> GridTracker2 -> WSJT-X -> Relay Control GUI -> VLC camera
#
# Skrypt:
# 1. Uruchamia Log4OM.
# 2. Czeka na okno Log4OM.
# 3. Czeka, az obciazenie CPU procesu spadnie.
# 4. Opcjonalnie sprawdza port UDP Log4OM.
# 5. Uruchamia DXTracker.
# 6. Czeka na gotowosc DXTracker.
# 7. Uruchamia WSJT-X.
# 8. Uruchamia Relay Control GUI i czeka na gotowosc.
# 9. Uruchamia VLC z kamera, czeka na gotowosc i ustawia rozmiar okna.
# ============================================================


# -------------------- KONFIGURACJA --------------------

# Sprawdz i popraw sciezki do programow.
$Log4OMPath = "C:\Program Files (x86)\IW3HMH\Log4OM NextGen\L4ONG.exe"

$DXTrackerPath = "C:\Program Files\GridTracker2\GridTracker2\GridTracker2.exe"

$WSJTXPath = "C:\WSJT\wsjtx\bin\wsjtx.exe"

$RelayControlPath = "C:\1x4_Antenna_Selector\relay_ctrl_gui.exe"

# VLC i parametry kamery (przeniesione z vlc_preconfigured.bat).
$VLCPath = "C:\Program Files\VideoLAN\VLC\vlc.exe"
$CameraDevice = "CNE-HWC2N"
$CameraSize = "1920x1080"
$CameraChroma = "MJPG"
$CameraFps = 30
$CameraCachingMs = 50

# Pozycja i rozmiar okna VLC.
$VLCWindowX = 100
$VLCWindowY = 100
$VLCWindowWidth = 500
$VLCWindowHeight = 484


# Port UDP uzywany przez Log4OM.
# Najczesciej jest to 2237, ale musi odpowiadac konfiguracji Log4OM.
$Log4OMUdpPort = 2236


# Ustaw $true, aby sprawdzac port UDP.
# Ustaw $false, jezeli Log4OM nie otwiera tego portu przed startem WSJT-X
# albo uzywasz innego sposobu komunikacji.
$CheckLog4OMUdpPort = $true


# Maksymalny czas oczekiwania na kazdy program.
$StartupTimeoutSeconds = 120


# Przez ile kolejnych pomiarow proces ma miec niskie uzycie CPU.
$RequiredStableMeasurements = 4


# Prog uznania procesu za ustabilizowany.
# Wartosc oznacza przyblizone uzycie jednego rdzenia CPU w procentach.
$CpuThresholdPercent = 5


# Dodatkowa przerwa po gotowosci Log4OM.
$DelayAfterLog4OMSeconds = 3


# Dodatkowa przerwa po gotowosci DXTracker.
$DelayAfterDXTrackerSeconds = 3


# Plik dziennika.
$LogFile = "C:\HamRadio\Start-HamRadio.log"


# -------------------- FUNKCJE --------------------

# Sterowanie stanem "zawsze na wierzchu" okna konsoli.
Add-Type @"
using System;
using System.Runtime.InteropServices;

public static class ConsoleWindowTopMost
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
    $consoleWindow = [ConsoleWindowTopMost]::GetConsoleWindow()

    if ($consoleWindow -ne [IntPtr]::Zero) {
        [ConsoleWindowTopMost]::SetWindowPos(
            $consoleWindow,
            [ConsoleWindowTopMost]::HWND_TOPMOST,
            0,
            0,
            0,
            0,
            [ConsoleWindowTopMost]::SWP_NOMOVE -bor
            [ConsoleWindowTopMost]::SWP_NOSIZE -bor
            [ConsoleWindowTopMost]::SWP_SHOWWINDOW
        ) | Out-Null
    }
}

function Reset-ConsoleTopMost {
    $consoleWindow = [ConsoleWindowTopMost]::GetConsoleWindow()

    if ($consoleWindow -ne [IntPtr]::Zero) {
        [ConsoleWindowTopMost]::SetWindowPos(
            $consoleWindow,
            [ConsoleWindowTopMost]::HWND_NOTOPMOST,
            0,
            0,
            0,
            0,
            [ConsoleWindowTopMost]::SWP_NOMOVE -bor
            [ConsoleWindowTopMost]::SWP_NOSIZE -bor
            [ConsoleWindowTopMost]::SWP_SHOWWINDOW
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

    try {
        Add-Content `
            -LiteralPath $LogFile `
            -Value $line `
            -Encoding UTF8 `
            -ErrorAction Stop
    }
    catch {
        # Brak zapisu dziennika nie powinien zatrzymywac programow.
    }
}


function Test-ProgramPath {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [string]$ProgramName
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        Write-Log `
            -Message "Nie znaleziono programu $ProgramName pod sciezka: $Path" `
            -Level "ERROR"

        return $false
    }

    return $true
}


function Get-RunningProcessByExecutable {
    param(
        [Parameter(Mandatory = $true)]
        [string]$ExecutablePath
    )

    $expectedPath = [System.IO.Path]::GetFullPath($ExecutablePath)

    $processes = Get-Process -ErrorAction SilentlyContinue

    foreach ($process in $processes) {
        try {
            if (
                $process.Path -and
                ([System.IO.Path]::GetFullPath($process.Path) -ieq $expectedPath)
            ) {
                return $process
            }
        }
        catch {
            # Niektore procesy systemowe nie udostepniaja wlasciwosci Path.
        }
    }

    return $null
}


function Start-ProgramSafe {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [string]$ProgramName
    )

    $existingProcess = Get-RunningProcessByExecutable -ExecutablePath $Path

    if ($existingProcess) {
        Write-Log `
            -Message "$ProgramName jest juz uruchomiony. PID: $($existingProcess.Id)" `
            -Level "OK"

        $existingProcess |
            Add-Member `
                -NotePropertyName WasAlreadyRunning `
                -NotePropertyValue $true `
                -Force

        return $existingProcess
    }

    Write-Log -Message "Uruchamiam $ProgramName."

    try {
        $process = Start-Process `
            -FilePath $Path `
            -WorkingDirectory (Split-Path -Path $Path -Parent) `
            -PassThru `
            -ErrorAction Stop

        Write-Log `
            -Message "$ProgramName zostal uruchomiony. PID: $($process.Id)" `
            -Level "OK"

        $process |
            Add-Member `
                -NotePropertyName WasAlreadyRunning `
                -NotePropertyValue $false `
                -Force

        return $process
    }
    catch {
        Write-Log `
            -Message "Nie udalo sie uruchomic $ProgramName. $($_.Exception.Message)" `
            -Level "ERROR"

        return $null
    }
}


function Wait-ForMainWindow {
    param(
        [Parameter(Mandatory = $true)]
        [System.Diagnostics.Process]$Process,

        [Parameter(Mandatory = $true)]
        [string]$ProgramName,

        [int]$TimeoutSeconds = 120
    )

    if ($Process.WasAlreadyRunning) {
        Write-Log `
            -Message "$ProgramName byl uruchomiony przed startem skryptu. Pomijam oczekiwanie na glowne okno." `
            -Level "OK"

        return $true
    }

    Write-Log -Message "Czekam na glowne okno programu $ProgramName."

    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

    while ($stopwatch.Elapsed.TotalSeconds -lt $TimeoutSeconds) {
        Start-Sleep -Milliseconds 500

        try {
            $Process.Refresh()

            if ($Process.HasExited) {
                Write-Log `
                    -Message "$ProgramName zakonczyl dzialanie podczas uruchamiania." `
                    -Level "ERROR"

                return $false
            }

            if ($Process.MainWindowHandle -ne 0) {
                Write-Log `
                    -Message "Glowne okno programu $ProgramName jest dostepne." `
                    -Level "OK"

                return $true
            }
        }
        catch {
            Write-Log `
                -Message "Nie mozna odczytac stanu procesu $ProgramName." `
                -Level "WARNING"
        }
    }

    Write-Log `
        -Message "Przekroczono czas oczekiwania na okno programu $ProgramName." `
        -Level "WARNING"

    return $false
}


function Wait-ForExecutableWindowProcess {
    param(
        [Parameter(Mandatory = $true)]
        [string]$ExecutablePath,

        [Parameter(Mandatory = $true)]
        [string]$ProgramName,

        [int]$TimeoutSeconds = 120
    )

    Write-Log -Message "Czekam na glowne okno programu $ProgramName (takze w procesie potomnym)."

    $expectedPath = [System.IO.Path]::GetFullPath($ExecutablePath)
    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

    while ($stopwatch.Elapsed.TotalSeconds -lt $TimeoutSeconds) {
        Start-Sleep -Milliseconds 500

        $matchingProcesses = Get-Process -ErrorAction SilentlyContinue

        foreach ($candidate in $matchingProcesses) {
            try {
                $candidate.Refresh()

                if (
                    -not $candidate.HasExited -and
                    $candidate.Path -and
                    ([System.IO.Path]::GetFullPath($candidate.Path) -ieq $expectedPath) -and
                    $candidate.MainWindowHandle -ne 0
                ) {
                    Write-Log `
                        -Message "Glowne okno programu $ProgramName jest dostepne. PID okna: $($candidate.Id)." `
                        -Level "OK"

                    return $candidate
                }
            }
            catch {
                # Proces mogl zakonczyc sie pomiedzy pobraniem listy a odczytem danych.
            }
        }
    }

    Write-Log `
        -Message "Przekroczono czas oczekiwania na okno programu $ProgramName." `
        -Level "WARNING"

    return $null
}


function Wait-ForProcessIdle {
    param(
        [Parameter(Mandatory = $true)]
        [System.Diagnostics.Process]$Process,

        [Parameter(Mandatory = $true)]
        [string]$ProgramName,

        [double]$CpuThresholdPercent = 5,

        [int]$RequiredStableMeasurements = 4,

        [int]$TimeoutSeconds = 120
    )

    if ($Process.WasAlreadyRunning) {
        Write-Log `
            -Message "$ProgramName byl uruchomiony przed startem skryptu. Pomijam sprawdzanie fazy inicjalizacji." `
            -Level "OK"

        return $true
    }

    Write-Log `
        -Message "Czekam na zakonczenie intensywnej inicjalizacji programu $ProgramName."

    $logicalProcessors = [Environment]::ProcessorCount

    if ($logicalProcessors -lt 1) {
        $logicalProcessors = 1
    }

    $stableMeasurements = 0
    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

    try {
        $Process.Refresh()
        $previousCpuTime = $Process.TotalProcessorTime
        $previousMeasurementTime = Get-Date
    }
    catch {
        Write-Log `
            -Message "Nie mozna rozpoczac pomiaru CPU programu $ProgramName." `
            -Level "WARNING"

        return $false
    }

    while ($stopwatch.Elapsed.TotalSeconds -lt $TimeoutSeconds) {
        Start-Sleep -Seconds 1

        try {
            $Process.Refresh()

            if ($Process.HasExited) {
                Write-Log `
                    -Message "$ProgramName zakonczyl dzialanie podczas inicjalizacji." `
                    -Level "ERROR"

                return $false
            }

            $currentCpuTime = $Process.TotalProcessorTime
            $currentMeasurementTime = Get-Date

            $cpuMilliseconds =
                ($currentCpuTime - $previousCpuTime).TotalMilliseconds

            $elapsedMilliseconds =
                ($currentMeasurementTime - $previousMeasurementTime).TotalMilliseconds

            if ($elapsedMilliseconds -le 0) {
                continue
            }

            $cpuPercent =
                ($cpuMilliseconds / $elapsedMilliseconds) *
                100 /
                $logicalProcessors

            $previousCpuTime = $currentCpuTime
            $previousMeasurementTime = $currentMeasurementTime

            if ($cpuPercent -le $CpuThresholdPercent) {
                $stableMeasurements++
            }
            else {
                $stableMeasurements = 0
            }

            if ($stableMeasurements -ge $RequiredStableMeasurements) {
                Write-Log `
                    -Message "$ProgramName ustabilizowal sie. Przyblizone uzycie CPU: $([math]::Round($cpuPercent, 1))%." `
                    -Level "OK"

                return $true
            }
        }
        catch {
            Write-Log `
                -Message "Blad podczas sprawdzania obciazenia programu $ProgramName." `
                -Level "WARNING"
        }
    }

    Write-Log `
        -Message "Program $ProgramName nie osiagnal niskiego obciazenia CPU w wyznaczonym czasie." `
        -Level "WARNING"

    return $false
}


function Wait-ForUdpPort {
    param(
        [Parameter(Mandatory = $true)]
        [int]$Port,

        [Parameter(Mandatory = $true)]
        [int]$ProcessId,

        [Parameter(Mandatory = $true)]
        [string]$ProgramName,

        [int]$TimeoutSeconds = 60
    )

    Write-Log `
        -Message "Sprawdzam, czy $ProgramName otworzyl port UDP $Port."

    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

    while ($stopwatch.Elapsed.TotalSeconds -lt $TimeoutSeconds) {
        try {
            $udpEndpoint = Get-NetUDPEndpoint `
                -LocalPort $Port `
                -ErrorAction SilentlyContinue |
                Where-Object {
                    $_.OwningProcess -eq $ProcessId
                } |
                Select-Object -First 1

            if ($udpEndpoint) {
                Write-Log `
                    -Message "$ProgramName nasluchuje na porcie UDP $Port." `
                    -Level "OK"

                return $true
            }
        }
        catch {
            Write-Log `
                -Message "Nie mozna sprawdzic portu UDP $Port." `
                -Level "WARNING"

            return $false
        }

        Start-Sleep -Seconds 1
    }

    Write-Log `
        -Message "Nie wykryto portu UDP $Port nalezacego do procesu $ProgramName." `
        -Level "WARNING"

    return $false
}


function Wait-ForProgramReady {
    param(
        [Parameter(Mandatory = $true)]
        [System.Diagnostics.Process]$Process,

        [Parameter(Mandatory = $true)]
        [string]$ProgramName,

        [int]$TimeoutSeconds = 120
    )

    $windowReady = Wait-ForMainWindow `
        -Process $Process `
        -ProgramName $ProgramName `
        -TimeoutSeconds $TimeoutSeconds

    if (-not $windowReady) {
        return $false
    }

    $idleReady = Wait-ForProcessIdle `
        -Process $Process `
        -ProgramName $ProgramName `
        -CpuThresholdPercent $CpuThresholdPercent `
        -RequiredStableMeasurements $RequiredStableMeasurements `
        -TimeoutSeconds $TimeoutSeconds

    return $idleReady
}


function Start-VLCCamera {
    param(
        [Parameter(Mandatory = $true)]
        [string]$VLCExecutable,

        [Parameter(Mandatory = $true)]
        [string]$DeviceName
    )

    $existingVLCProcess = Get-RunningProcessByExecutable `
        -ExecutablePath $VLCExecutable

    if ($existingVLCProcess) {
        Write-Log `
            -Message "VLC jest juz uruchomiony. PID: $($existingVLCProcess.Id). Pomijam ponowne uruchomienie kamery." `
            -Level "OK"

        return $true
    }

    Write-Log -Message "Uruchamiam VLC z kamera $DeviceName."

    $arguments = @(
        "--no-one-instance",
        "--no-qt-video-autoresize",
        "dshow://",
        ":dshow-vdev=$DeviceName",
        ":dshow-size=$CameraSize",
        ":dshow-chroma=$CameraChroma",
        ":dshow-fps=$CameraFps",
        ":live-caching=$CameraCachingMs"
    )

    try {
        $vlcProcess = Start-Process `
            -FilePath $VLCExecutable `
            -ArgumentList $arguments `
            -WorkingDirectory (Split-Path -Path $VLCExecutable -Parent) `
            -PassThru `
            -ErrorAction Stop

        Write-Log `
            -Message "VLC zostal uruchomiony. PID: $($vlcProcess.Id)" `
            -Level "OK"
    }
    catch {
        Write-Log `
            -Message "Nie udalo sie uruchomic VLC. $($_.Exception.Message)" `
            -Level "ERROR"

        return $false
    }

    # VLC moze utworzyc glowne okno w innym procesie niz PID zwrocony
    # przez Start-Process. Wyszukujemy wiec rzeczywisty proces VLC z oknem.
    $vlcWindowProcess = Wait-ForExecutableWindowProcess `
        -ExecutablePath $VLCExecutable `
        -ProgramName "VLC camera" `
        -TimeoutSeconds 30

    if (-not $vlcWindowProcess) {
        Write-Log `
            -Message "Nie wykryto okna VLC; kamera nie potwierdzila pelnej gotowosci." `
            -Level "ERROR"

        return $false
    }

    # VLC podczas stalego podgladu kamery nie przechodzi w stan niskiego CPU:
    # caly czas dekoduje obraz MJPG. Zamiast czekac na spadek CPU, sprawdzamy,
    # czy proces z oknem pozostaje aktywny przez okres stabilizacji.
    $vlcStabilitySeconds = 6
    Write-Log `
        -Message "Sprawdzam stabilnosc VLC camera przez $vlcStabilitySeconds sekund (aktywny podglad moze stale uzywac CPU)."

    $vlcStable = $true

    for ($second = 1; $second -le $vlcStabilitySeconds; $second++) {
        Start-Sleep -Seconds 1

        try {
            $vlcWindowProcess.Refresh()

            if ($vlcWindowProcess.HasExited) {
                Write-Log `
                    -Message "VLC camera zakonczyla dzialanie podczas inicjalizacji." `
                    -Level "ERROR"

                $vlcStable = $false
                break
            }

            if ($vlcWindowProcess.MainWindowHandle -eq 0) {
                Write-Log `
                    -Message "Okno VLC camera zniknelo podczas inicjalizacji." `
                    -Level "ERROR"

                $vlcStable = $false
                break
            }
        }
        catch {
            Write-Log `
                -Message "Nie mozna odczytac stanu VLC camera podczas inicjalizacji." `
                -Level "ERROR"

            $vlcStable = $false
            break
        }
    }

    if (-not $vlcStable) {
        return $false
    }

    Write-Log `
        -Message "VLC camera jest stabilna i aktywnie wyswietla podglad." `
        -Level "OK"

    try {
        if (-not ("VLCWindow.NativeMethods" -as [type])) {
            Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
namespace VLCWindow {
    public static class NativeMethods {
        [DllImport("user32.dll", SetLastError=true)]
        public static extern bool MoveWindow(
            IntPtr hWnd,
            int X,
            int Y,
            int Width,
            int Height,
            bool Repaint
        );
    }
}
"@
        }

        Start-Sleep -Seconds 2
        $vlcWindowProcess.Refresh()

        $moved = [VLCWindow.NativeMethods]::MoveWindow(
            $vlcWindowProcess.MainWindowHandle,
            $VLCWindowX,
            $VLCWindowY,
            $VLCWindowWidth,
            $VLCWindowHeight,
            $true
        )

        if ($moved) {
            Write-Log `
                -Message "Okno VLC ustawiono: X=$VLCWindowX Y=$VLCWindowY Width=$VLCWindowWidth Height=$VLCWindowHeight." `
                -Level "OK"
        }
        else {
            Write-Log `
                -Message "VLC dziala, ale Windows nie potwierdzil zmiany rozmiaru okna." `
                -Level "WARNING"
        }
    }
    catch {
        Write-Log `
            -Message "VLC dziala, ale nie udalo sie ustawic okna. $($_.Exception.Message)" `
            -Level "WARNING"
    }

    return $true
}


# -------------------- START SKRYPTU --------------------

Set-ConsoleTopMost

$logDirectory = Split-Path -Path $LogFile -Parent

if (-not (Test-Path -LiteralPath $logDirectory)) {
    New-Item `
        -ItemType Directory `
        -Path $logDirectory `
        -Force |
        Out-Null
}

Write-Log -Message "Rozpoczecie automatycznego uruchamiania programow."

Write-Log -Message "======================================================================" -Level "WARNING"
Write-Log -Message "  UWAGA: NIE ZAMYKAJ ZADNEJ APLIKACJI PODCZAS SEKWENCJI STARTOWEJ!" -Level "WARNING"
Write-Log -Message "  Zaczekaj na koncowy komunikat potwierdzajacy pelna gotowosc systemu." -Level "WARNING"
Write-Log -Message "======================================================================" -Level "WARNING"


# Sprawdzenie wszystkich sciezek przed uruchomieniem.
$pathsValid = $true

if (-not (Test-ProgramPath -Path $Log4OMPath -ProgramName "Log4OM v2")) {
    $pathsValid = $false
}

if (-not (Test-ProgramPath -Path $DXTrackerPath -ProgramName "DXTracker")) {
    $pathsValid = $false
}

if (-not (Test-ProgramPath -Path $WSJTXPath -ProgramName "WSJT-X")) {
    $pathsValid = $false
}

if (-not (Test-ProgramPath -Path $RelayControlPath -ProgramName "Relay Control GUI")) {
    $pathsValid = $false
}

if (-not (Test-ProgramPath -Path $VLCPath -ProgramName "VLC")) {
    $pathsValid = $false
}

if (-not $pathsValid) {
    Write-Log `
        -Message "Co najmniej jedna sciezka jest nieprawidlowa. Skrypt zostal zatrzymany." `
        -Level "ERROR"

    exit 1
}


# -------------------- LOG4OM --------------------

$log4omProcess = Start-ProgramSafe `
    -Path $Log4OMPath `
    -ProgramName "Log4OM v2"

if (-not $log4omProcess) {
    exit 1
}

$log4omReady = Wait-ForProgramReady `
    -Process $log4omProcess `
    -ProgramName "Log4OM v2" `
    -TimeoutSeconds $StartupTimeoutSeconds

if (-not $log4omReady) {
    Write-Log `
        -Message "Log4OM nie potwierdzil pelnej gotowosci. Nie uruchamiam kolejnych programow." `
        -Level "ERROR"

    exit 1
}


# Opcjonalne sprawdzenie portu UDP.
if ($CheckLog4OMUdpPort) {
    $udpReady = Wait-ForUdpPort `
        -Port $Log4OMUdpPort `
        -ProcessId $log4omProcess.Id `
        -ProgramName "Log4OM v2" `
        -TimeoutSeconds 30

    if (-not $udpReady) {
        Write-Log `
            -Message "Port UDP nie zostal wykryty. Kontynuuje, poniewaz Log4OM moze uzywac innego portu lub otworzyc go pozniej." `
            -Level "WARNING"
    }
}

Start-Sleep -Seconds $DelayAfterLog4OMSeconds


# -------------------- DXTRACKER --------------------

$env:ELECTRON_NO_ATTACH_CONSOLE = "true"

$dxTrackerProcess = Start-ProgramSafe `
    -Path $DXTrackerPath `
    -ProgramName "DXTracker"

if (-not $dxTrackerProcess) {
    exit 1
}

$dxTrackerReady = Wait-ForProgramReady `
    -Process $dxTrackerProcess `
    -ProgramName "DXTracker" `
    -TimeoutSeconds $StartupTimeoutSeconds

if (-not $dxTrackerReady) {
    Write-Log `
        -Message "DXTracker nie potwierdzil pelnej gotowosci. Nie uruchamiam WSJT-X." `
        -Level "ERROR"

    exit 1
}

Start-Sleep -Seconds $DelayAfterDXTrackerSeconds


# -------------------- WSJT-X --------------------

$wsjtxProcess = Start-ProgramSafe `
    -Path $WSJTXPath `
    -ProgramName "WSJT-X"

if (-not $wsjtxProcess) {
    exit 1
}

$wsjtxReady = Wait-ForProgramReady `
    -Process $wsjtxProcess `
    -ProgramName "WSJT-X" `
    -TimeoutSeconds $StartupTimeoutSeconds

if (-not $wsjtxReady) {
    Write-Log `
        -Message "WSJT-X nie potwierdzil pelnej gotowosci. Nie uruchamiam Relay Control GUI." `
        -Level "ERROR"

    exit 1
}


# -------------------- RELAY CONTROL GUI --------------------

$relayProcess = Start-ProgramSafe `
    -Path $RelayControlPath `
    -ProgramName "Relay Control GUI"

if (-not $relayProcess) {
    exit 1
}

if (-not $relayProcess.WasAlreadyRunning) {
    # Aplikacja Python/PyInstaller moze utworzyc proces potomny, do ktorego nalezy okno GUI.
    # Dlatego wyszukujemy proces okna po pelnej sciezce EXE zamiast polegac wylacznie
    # na PID zwroconym przez Start-Process.
    $relayWindowProcess = Wait-ForExecutableWindowProcess `
        -ExecutablePath $RelayControlPath `
        -ProgramName "Relay Control GUI" `
        -TimeoutSeconds $StartupTimeoutSeconds

    if (-not $relayWindowProcess) {
        Write-Log `
            -Message "Relay Control GUI nie potwierdzil obecnosci glownego okna. Nie uruchamiam VLC camera." `
            -Level "ERROR"

        exit 1
    }

    $relayReady = Wait-ForProcessIdle `
        -Process $relayWindowProcess `
        -ProgramName "Relay Control GUI" `
        -CpuThresholdPercent $CpuThresholdPercent `
        -RequiredStableMeasurements $RequiredStableMeasurements `
        -TimeoutSeconds $StartupTimeoutSeconds

    if (-not $relayReady) {
        Write-Log `
            -Message "Relay Control GUI nie potwierdzil zakonczenia intensywnej fazy uruchamiania. Nie uruchamiam VLC camera." `
            -Level "ERROR"

        exit 1
    }
}


# -------------------- VLC CAMERA --------------------

$cameraReady = Start-VLCCamera `
    -VLCExecutable $VLCPath `
    -DeviceName $CameraDevice

if (-not $cameraReady) {
    exit 1
}

Write-Log `
    -Message "Wszystkie programy oraz kamera zostaly uruchomione w wymaganej kolejnosci." `
    -Level "OK"

Write-Log -Level INFO -Message "======================================================================"
Write-Log -Level INFO -Message "  STARTUP SEQUENCE COMPLETED SUCCESSFULLY."
Write-Log -Level INFO -Message "  ALL CONFIGURED APPLICATIONS ARE NOW RUNNING."
Write-Log -Level INFO -Message "  IT IS NOW SAFE TO USE OR CLOSE ANY APPLICATION WINDOW."
Write-Log -Level INFO -Message "======================================================================"

Reset-ConsoleTopMost

exit 0

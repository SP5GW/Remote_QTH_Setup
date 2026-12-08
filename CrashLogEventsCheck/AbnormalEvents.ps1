#requires -Version 5.1

<#
.SYNOPSIS
    Windows abnormal-event / crash analysis.

.DESCRIPTION
    Searches recent Windows Application and System event logs for
    abnormal conditions useful when diagnosing crashes, instability,
    hardware problems and unexpected restarts.

    Events investigated include:

      - Application crashes
      - Application hangs
      - Windows Error Reporting
      - BSOD / BugCheck
      - Kernel-Power / unclean restart
      - Unexpected shutdown
      - Memory / resource exhaustion
      - WHEA hardware errors
      - Disk / storage errors
      - NTFS / filesystem corruption
      - Crash dump creation failures
      - Service crashes and failures

    Selected informational/context events are also collected:

      - Event ID 6005 - Event Log service started
      - Event ID 6006 - Event Log service stopped
      - Event ID 1074 - intentional shutdown/restart

    Context events are displayed only when they occur close to an
    abnormal event, so unrelated normal shutdown/startup activity
    does not clutter the report.

    FEATURES

      - Provider-aware Event ID filtering
      - Multi-day analysis
      - Incident grouping
      - Critical incident counting
      - Context filtering
      - WER duplicate suppression
      - BugCheck information extraction
      - Dump-file path extraction
      - WER Report ID extraction
      - WER problem/application/module/exception extraction
      - RADAR memory-leak process/version extraction
      - Referenced older EventRecordID lookup
      - Compact and verbose display modes
      - Color-coded console output

    DATE RANGE

      Default:
          -Days 3

      This means today plus the previous two calendar days.

    IMPORTANT

      Event IDs are not globally unique in Windows.

      The script therefore restricts Event IDs by ProviderName wherever
      practical to reduce false positives.

.PARAMETER Days
    Number of calendar days to analyze.

    Default:
        3

.PARAMETER VerboseMessages
    Displays complete Event Viewer messages.

.EXAMPLE
    .\AbnormalEventsToday.ps1

.EXAMPLE
    .\AbnormalEventsToday.ps1 -Days 1

.EXAMPLE
    .\AbnormalEventsToday.ps1 -Days 7

.EXAMPLE
    .\AbnormalEventsToday.ps1 -VerboseMessages

.EXAMPLE
    .\AbnormalEventsToday.ps1 -Days 1 -VerboseMessages

.NOTES
    Administrator privileges are recommended.

    This script is intended for diagnostic use. An event reported here
    does not by itself prove the root cause of a crash.

    For BSOD analysis, inspect the reported MEMORY.DMP or minidump
    using WinDbg when available.
#>

param (
    [ValidateRange(1, 365)]
    [int] $Days = 3,

    [switch] $VerboseMessages
)

# ============================================================
# CONFIGURATION
# ============================================================

$RangeEnd   = (Get-Date).Date.AddDays(1)
$RangeStart = $RangeEnd.AddDays(-$Days)

$IncidentGapMinutes   = 5
$ContextWindowMinutes = 10


# ============================================================
# EVENT DEFINITIONS
# ============================================================

$InterestingEvents = @(

    @{
        LogName       = 'Application'
        Id            = 1000
        ProviderNames = @('Application Error')
        Category      = 'APPLICATION CRASH'
        Severity      = 'HIGH'
        IsContext     = $false
    },

    @{
        LogName       = 'Application'
        Id            = 1002
        ProviderNames = @('Application Hang')
        Category      = 'APPLICATION HANG'
        Severity      = 'HIGH'
        IsContext     = $false
    },

    @{
        LogName       = 'Application'
        Id            = 1001
        ProviderNames = @('Windows Error Reporting')
        Category      = 'WINDOWS ERROR REPORTING'
        Severity      = 'MEDIUM'
        IsContext     = $false
    },

    @{
        LogName       = 'System'
        Id            = 1001
        ProviderNames = @('Microsoft-Windows-WER-SystemErrorReporting')
        Category      = 'BUGCHECK / BSOD'
        Severity      = 'CRITICAL'
        IsContext     = $false
    },

    @{
        LogName       = 'System'
        Id            = 6005
        ProviderNames = @('EventLog')
        Category      = 'SYSTEM STARTUP'
        Severity      = 'INFO'
        IsContext     = $true
    },

    @{
        LogName       = 'System'
        Id            = 6006
        ProviderNames = @('EventLog')
        Category      = 'CLEAN SHUTDOWN'
        Severity      = 'INFO'
        IsContext     = $true
    },

    @{
        LogName       = 'System'
        Id            = 6008
        ProviderNames = @('EventLog')
        Category      = 'UNEXPECTED SHUTDOWN'
        Severity      = 'CRITICAL'
        IsContext     = $false
    },

    @{
        LogName       = 'System'
        Id            = 1074
        ProviderNames = @('User32')
        Category      = 'SHUTDOWN / RESTART INITIATED'
        Severity      = 'INFO'
        IsContext     = $true
    },

    @{
        LogName       = 'System'
        Id            = 41
        ProviderNames = @('Microsoft-Windows-Kernel-Power')
        Category      = 'KERNEL-POWER / UNCLEAN RESTART'
        Severity      = 'CRITICAL'
        IsContext     = $false
    },

    @{
        LogName       = 'System'
        Id            = 2004
        ProviderNames = @('Microsoft-Windows-Resource-Exhaustion-Detector')
        Category      = 'MEMORY / RESOURCE EXHAUSTION'
        Severity      = 'CRITICAL'
        IsContext     = $false
    },

    @{
        LogName       = 'System'
        Id            = 1
        ProviderNames = @('Microsoft-Windows-WHEA-Logger')
        Category      = 'WHEA HARDWARE ERROR'
        Severity      = 'HIGH'
        IsContext     = $false
    },

    @{
        LogName       = 'System'
        Id            = 17
        ProviderNames = @('Microsoft-Windows-WHEA-Logger')
        Category      = 'WHEA CORRECTED HARDWARE ERROR'
        Severity      = 'MEDIUM'
        IsContext     = $false
    },

    @{
        LogName       = 'System'
        Id            = 18
        ProviderNames = @('Microsoft-Windows-WHEA-Logger')
        Category      = 'WHEA FATAL HARDWARE ERROR'
        Severity      = 'CRITICAL'
        IsContext     = $false
    },

    @{
        LogName       = 'System'
        Id            = 19
        ProviderNames = @('Microsoft-Windows-WHEA-Logger')
        Category      = 'WHEA CORRECTED MACHINE CHECK'
        Severity      = 'HIGH'
        IsContext     = $false
    },

    @{
        LogName       = 'System'
        Id            = 20
        ProviderNames = @('Microsoft-Windows-WHEA-Logger')
        Category      = 'WHEA HARDWARE ERROR'
        Severity      = 'CRITICAL'
        IsContext     = $false
    },

    @{
        LogName       = 'System'
        Id            = 46
        ProviderNames = @('Microsoft-Windows-WHEA-Logger')
        Category      = 'WHEA MEMORY HARDWARE ERROR'
        Severity      = 'CRITICAL'
        IsContext     = $false
    },

    @{
        LogName       = 'System'
        Id            = 47
        ProviderNames = @('Microsoft-Windows-WHEA-Logger')
        Category      = 'WHEA CORRECTED MEMORY ERROR'
        Severity      = 'HIGH'
        IsContext     = $false
    },

    @{
        LogName       = 'System'
        Id            = 7
        ProviderNames = @('disk')
        Category      = 'DISK BAD BLOCK'
        Severity      = 'CRITICAL'
        IsContext     = $false
    },

    @{
        LogName       = 'System'
        Id            = 11
        ProviderNames = @('disk')
        Category      = 'DISK CONTROLLER ERROR'
        Severity      = 'HIGH'
        IsContext     = $false
    },

    @{
        LogName       = 'System'
        Id            = 15
        ProviderNames = @('disk')
        Category      = 'DISK DEVICE ERROR'
        Severity      = 'HIGH'
        IsContext     = $false
    },

    @{
        LogName       = 'System'
        Id            = 51
        ProviderNames = @('disk')
        Category      = 'DISK I/O ERROR'
        Severity      = 'HIGH'
        IsContext     = $false
    },

    @{
        LogName       = 'System'
        Id            = 129
        ProviderNames = @('storahci', 'stornvme', 'storport')
        Category      = 'STORAGE CONTROLLER RESET'
        Severity      = 'HIGH'
        IsContext     = $false
    },

    @{
        LogName       = 'System'
        Id            = 153
        ProviderNames = @('disk', 'storahci', 'stornvme', 'storport')
        Category      = 'STORAGE I/O RETRY'
        Severity      = 'HIGH'
        IsContext     = $false
    },

    @{
        LogName       = 'System'
        Id            = 157
        ProviderNames = @('disk')
        Category      = 'DISK SURPRISE REMOVAL'
        Severity      = 'HIGH'
        IsContext     = $false
    },

    @{
        LogName       = 'System'
        Id            = 55
        ProviderNames = @('Ntfs', 'Microsoft-Windows-Ntfs')
        Category      = 'FILESYSTEM CORRUPTION'
        Severity      = 'CRITICAL'
        IsContext     = $false
    },

    @{
        LogName       = 'System'
        Id            = 161
        ProviderNames = @('volmgr')
        Category      = 'CRASH DUMP CREATION FAILURE'
        Severity      = 'HIGH'
        IsContext     = $false
    },

    @{
        LogName       = 'System'
        Id            = 7000
        ProviderNames = @('Service Control Manager')
        Category      = 'SERVICE START FAILURE'
        Severity      = 'MEDIUM'
        IsContext     = $false
    },

    @{
        LogName       = 'System'
        Id            = 7001
        ProviderNames = @('Service Control Manager')
        Category      = 'SERVICE DEPENDENCY FAILURE'
        Severity      = 'MEDIUM'
        IsContext     = $false
    },

    @{
        LogName       = 'System'
        Id            = 7009
        ProviderNames = @('Service Control Manager')
        Category      = 'SERVICE START TIMEOUT'
        Severity      = 'MEDIUM'
        IsContext     = $false
    },

    @{
        LogName       = 'System'
        Id            = 7011
        ProviderNames = @('Service Control Manager')
        Category      = 'SERVICE RESPONSE TIMEOUT'
        Severity      = 'HIGH'
        IsContext     = $false
    },

    @{
        LogName       = 'System'
        Id            = 7023
        ProviderNames = @('Service Control Manager')
        Category      = 'SERVICE TERMINATED WITH ERROR'
        Severity      = 'HIGH'
        IsContext     = $false
    },

    @{
        LogName       = 'System'
        Id            = 7024
        ProviderNames = @('Service Control Manager')
        Category      = 'SERVICE TERMINATED'
        Severity      = 'HIGH'
        IsContext     = $false
    },

    @{
        LogName       = 'System'
        Id            = 7031
        ProviderNames = @('Service Control Manager')
        Category      = 'SERVICE CRASH'
        Severity      = 'HIGH'
        IsContext     = $false
    },

    @{
        LogName       = 'System'
        Id            = 7034
        ProviderNames = @('Service Control Manager')
        Category      = 'SERVICE TERMINATED UNEXPECTEDLY'
        Severity      = 'HIGH'
        IsContext     = $false
    }
)


# ============================================================
# HELPER FUNCTIONS
# ============================================================

function Get-WerReportId {
    param ($Event)

    if ([string]::IsNullOrWhiteSpace($Event.Message)) {
        return $null
    }

    if ($Event.Message -match '(?im)Report Id:\s*([0-9a-fA-F-]{20,})') {
        return $Matches[1]
    }

    if ($Event.Message -match '(?im)Identyfikator raportu:\s*([0-9a-fA-F-]{20,})') {
        return $Matches[1]
    }

    return $null
}


function Get-WerProblemName {
    param ($Event)

    if (
        $Event.ProviderName -ne 'Windows Error Reporting' -or
        [string]::IsNullOrWhiteSpace($Event.Message)
    ) {
        return $null
    }

    $Patterns = @(
        '(?im)^\s*Problem Event Name:\s*(.+?)\s*$',
        '(?im)^\s*Event Name:\s*(.+?)\s*$',
        '(?im)^\s*Nazwa zdarzenia problemu:\s*(.+?)\s*$',
        '(?im)^\s*Nazwa zdarzenia:\s*(.+?)\s*$'
    )

    foreach ($Pattern in $Patterns) {
        if ($Event.Message -match $Pattern) {

            $Value = $Matches[1].Trim()

            if (-not [string]::IsNullOrWhiteSpace($Value)) {
                return $Value
            }
        }
    }

    return $null
}


function Get-WerParameter {
    param (
        $Event,

        [ValidateRange(1, 10)]
        [int] $Number
    )

    if (
        $Event.ProviderName -ne 'Windows Error Reporting' -or
        [string]::IsNullOrWhiteSpace($Event.Message)
    ) {
        return $null
    }

    $Pattern = "(?im)^\s*P$Number\s*:\s*(.*?)\s*$"

    if ($Event.Message -match $Pattern) {

        $Value = $Matches[1].Trim()

        if (-not [string]::IsNullOrWhiteSpace($Value)) {
            return $Value
        }
    }

    return $null
}


function Get-WerDetails {
    param ($Event)

    if ($Event.ProviderName -ne 'Windows Error Reporting') {
        return $null
    }

    $Problem = Get-WerProblemName -Event $Event

    $P1  = Get-WerParameter -Event $Event -Number 1
    $P2  = Get-WerParameter -Event $Event -Number 2
    $P3  = Get-WerParameter -Event $Event -Number 3
    $P4  = Get-WerParameter -Event $Event -Number 4
    $P5  = Get-WerParameter -Event $Event -Number 5
    $P6  = Get-WerParameter -Event $Event -Number 6
    $P7  = Get-WerParameter -Event $Event -Number 7
    $P8  = Get-WerParameter -Event $Event -Number 8
    $P9  = Get-WerParameter -Event $Event -Number 9
    $P10 = Get-WerParameter -Event $Event -Number 10

    $Application = $null
    $Version     = $null
    $Module      = $null
    $Exception   = $null

    if (
        $Problem -match '^(APPCRASH|BEX|BEX64)$'
    ) {
        $Application = $P1
        $Module      = $P4
        $Exception   = $P7
    }

    elseif (
        $Problem -match '^(AppHang|AppHangB1|AppHangXProcB1)'
    ) {
        $Application = $P1
    }

    # Windows RADAR memory-leak/resource-growth reports.
    # P1 normally identifies the affected process.
    # P2 commonly contains the process/application version.
    elseif (
        $Problem -match '^RADAR_(PRE_)?LEAK(_64)?$'
    ) {
        $Application = $P1
        $Version     = $P2
    }

    elseif (
        $Problem -eq 'BlueScreen'
    ) {
        # Existing BugCheck logic handles this separately.
    }

    return [PSCustomObject]@{
        Problem     = $Problem
        Application = $Application
        Version     = $Version
        Module      = $Module
        Exception   = $Exception
        P1          = $P1
        P2          = $P2
        P3          = $P3
        P4          = $P4
        P5          = $P5
        P6          = $P6
        P7          = $P7
        P8          = $P8
        P9          = $P9
        P10         = $P10
    }
}


function Get-BugCheckCode {
    param ($Event)

    if ([string]::IsNullOrWhiteSpace($Event.Message)) {
        return $null
    }

    if ($Event.Message -match '(?i)\b0x[0-9a-f]{8}\b') {
        return $Matches[0].ToUpper()
    }

    if (
        $Event.ProviderName -eq 'Windows Error Reporting' -and
        $Event.Message -match '(?im)^P1:\s*([0-9a-fA-F]+)\s*$'
    ) {
        return ('0x{0}' -f $Matches[1].PadLeft(8, '0')).ToUpper()
    }

    return $null
}


function Get-DumpPaths {
    param ($Event)

    $Paths = @()

    if ([string]::IsNullOrWhiteSpace($Event.Message)) {
        return $Paths
    }

    $Pattern = '(?im)(?:\\\\\?\\)?[A-Z]:\\[^\r\n]*?\.dmp\b'

    foreach ($Match in [regex]::Matches($Event.Message, $Pattern)) {

        $Path = $Match.Value

        if ($Path.StartsWith('\\?\')) {
            $Path = $Path.Substring(4)
        }

        $Paths += $Path
    }

    return @(
        $Paths |
        Select-Object -Unique
    )
}


# ============================================================
# OUTPUT LINE WRAPPING
#
# Keeps every generated output line at or below 77 characters.
# Full content is preserved; long words/paths are hard-wrapped
# only when no whitespace break is available.
# ============================================================

function Write-WrappedHost {
    param (
        [AllowEmptyString()]
        [string] $Text,

        [string] $ForegroundColor = '',

        [ValidateRange(0, 76)]
        [int] $Indent = 0,

        [ValidateRange(0, 76)]
        [int] $ContinuationIndent = 0,

        [ValidateRange(0, 76)]
        [int] $FirstLineUsed = 0
    )

    $MaxLineLength = 77

    if ($ContinuationIndent -eq 0 -and $Indent -gt 0) {
        $ContinuationIndent = $Indent
    }

    $LogicalLines = $Text -split '\r?\n', -1

    foreach ($LogicalLine in $LogicalLines) {

        if ($LogicalLine.Length -eq 0) {
            Write-Host
            continue
        }

        $Remaining = $LogicalLine
        $FirstPiece = $true

        while ($Remaining.Length -gt 0) {

            if ($FirstPiece) {
                $CurrentIndent = $Indent
                $UsedWidth = $FirstLineUsed
            }
            else {
                $CurrentIndent = $ContinuationIndent
                $UsedWidth = 0
            }

            $Prefix = ' ' * $CurrentIndent
            $Available = $MaxLineLength - $UsedWidth - $CurrentIndent

            if ($Available -lt 1) {
                Write-Host
                $FirstPiece = $false
                continue
            }

            if ($Remaining.Length -le $Available) {
                $Piece = $Remaining
                $Remaining = ''
            }
            else {
                $Candidate = $Remaining.Substring(0, $Available)
                $BreakAt = $Candidate.LastIndexOf(' ')

                if ($BreakAt -gt 0) {
                    $Piece = $Remaining.Substring(0, $BreakAt)
                    $Remaining = $Remaining.Substring($BreakAt + 1).TrimStart()
                }
                else {
                    $Piece = $Remaining.Substring(0, $Available)
                    $Remaining = $Remaining.Substring($Available)
                }
            }

            if ($FirstPiece -and $FirstLineUsed -gt 0) {
                $Output = $Piece
            }
            else {
                $Output = $Prefix + $Piece
            }

            if ([string]::IsNullOrWhiteSpace($ForegroundColor)) {
                Write-Host $Output
            }
            else {
                Write-Host $Output -ForegroundColor $ForegroundColor
            }

            $FirstPiece = $false
        }
    }
}


function Get-FirstMessageLine {
    param ($Event)

    if ([string]::IsNullOrWhiteSpace($Event.Message)) {
        return '<no formatted event message available>'
    }

    $Line = (
        $Event.Message -split '\r?\n' |
        Where-Object {
            -not [string]::IsNullOrWhiteSpace($_)
        } |
        Select-Object -First 1
    )

    $Line = $Line.Trim()

    return $Line
}


function Get-EventDiagnosticSummary {
    param ($Event)

    $Parts = @()

    $BugCheck = Get-BugCheckCode -Event $Event

    if ($BugCheck) {
        $Parts += "BugCheck $BugCheck"
    }

    if ($Event.ProviderName -eq 'Windows Error Reporting') {

        $WerDetails = Get-WerDetails -Event $Event

        if (
            $WerDetails -and
            $WerDetails.Problem -and
            $WerDetails.Problem -ne 'BlueScreen'
        ) {

            $Parts += $WerDetails.Problem

            if ($WerDetails.Application) {
                $Parts += "Application: $($WerDetails.Application)"
            }

            if ($WerDetails.Version) {
                $Parts += "Version: $($WerDetails.Version)"
            }

            if ($WerDetails.Module) {
                $Parts += "Module: $($WerDetails.Module)"
            }

            if ($WerDetails.Exception) {
                $Parts += "Exception: $($WerDetails.Exception)"
            }
        }
    }

    $ReportId = Get-WerReportId -Event $Event

    if ($ReportId) {
        $Parts += "Report ID $ReportId"
    }

    $DumpPaths = @(Get-DumpPaths -Event $Event)

    if ($DumpPaths.Count -gt 0) {
        $Parts += "Dump: $($DumpPaths[0])"
    }

    if ($Parts.Count -gt 0) {
        return ($Parts -join ' | ')
    }

    return Get-FirstMessageLine -Event $Event
}


function Get-ReferencedRecordIds {
    param ($Event)

    $Ids = [System.Collections.Generic.HashSet[long]]::new()

    try {
        $Text = @(
            $Event.Message
            $Event.ToXml()
        ) -join "`n"
    }
    catch {
        $Text = $Event.Message
    }

    $Patterns = @(
        '(?i)\bEventRecordID\b\s*[:=]?\s*(\d+)',
        '(?i)\bEvent\s+Record\s+ID\b\s*[:=]?\s*(\d+)',
        '(?i)\bRecordId\b\s*[:=]\s*["'']?(\d+)'
    )

    foreach ($Pattern in $Patterns) {

        foreach ($Match in [regex]::Matches($Text, $Pattern)) {

            try {
                $Id = [long] $Match.Groups[1].Value

                if ($Id -ne $Event.RecordId) {
                    [void] $Ids.Add($Id)
                }
            }
            catch {
            }
        }
    }

    return $Ids
}


# ============================================================
# KERNEL-POWER EVENT 41 RESTART ANALYSIS
# ============================================================

function Get-EventDataMap {
    param ($Event)

    $Map = @{}

    try {
        [xml] $Xml = $Event.ToXml()

        foreach ($Node in @($Xml.Event.EventData.Data)) {

            $Name = [string] $Node.Name

            if ([string]::IsNullOrWhiteSpace($Name)) {
                continue
            }

            $Map[$Name] = [string] $Node.'#text'
        }
    }
    catch {
    }

    return $Map
}


function Convert-ToUInt64Safe {
    param ($Value)

    if ([string]::IsNullOrWhiteSpace([string] $Value)) {
        return [uint64] 0
    }

    $Text = ([string] $Value).Trim()

    try {

        if ($Text -match '^0x[0-9a-fA-F]+$') {
            return [Convert]::ToUInt64(
                $Text.Substring(2),
                16
            )
        }

        return [Convert]::ToUInt64($Text)
    }
    catch {
        return [uint64] 0
    }
}


function Get-KernelPower41Details {
    param ($Event)

    if (
        $Event.ProviderName -ne 'Microsoft-Windows-Kernel-Power' -or
        $Event.Id -ne 41
    ) {
        return $null
    }

    $Data = Get-EventDataMap -Event $Event

    $BugcheckCode = Convert-ToUInt64Safe $Data['BugcheckCode']
    $PowerButtonTimestamp = Convert-ToUInt64Safe $Data['PowerButtonTimestamp']

    $BugcheckHex = $null

    if ($BugcheckCode -gt 0) {
        $BugcheckHex = ('0x{0:X8}' -f $BugcheckCode)
    }

    $LongPowerButtonPressDetected = $false

    if ($Data.ContainsKey('LongPowerButtonPressDetected')) {

        $LongValue = ([string] $Data['LongPowerButtonPressDetected']).Trim()

        if ($LongValue -match '^(?i:true|1)$') {
            $LongPowerButtonPressDetected = $true
        }
    }

    return [PSCustomObject]@{
        BugcheckCode                 = $BugcheckCode
        BugcheckHex                  = $BugcheckHex
        BugcheckParameter1           = $Data['BugcheckParameter1']
        BugcheckParameter2           = $Data['BugcheckParameter2']
        BugcheckParameter3           = $Data['BugcheckParameter3']
        BugcheckParameter4           = $Data['BugcheckParameter4']
        SleepInProgress              = $Data['SleepInProgress']
        PowerButtonTimestamp         = $PowerButtonTimestamp
        BootAppStatus                = $Data['BootAppStatus']
        Checkpoint                   = $Data['Checkpoint']
        CheckpointStatus             = $Data['CheckpointStatus']
        ConnectedStandbyInProgress   = $Data['ConnectedStandbyInProgress']
        LongPowerButtonPressDetected = $LongPowerButtonPressDetected
        BugcheckInfoFromEFI          = $Data['BugcheckInfoFromEFI']
    }
}


function Get-KernelPowerInterpretation {
    param (
        $Details,
        [bool] $BugCheckEventPresent
    )

    if (-not $Details) {
        return @(
            'Windows recorded an unclean restart, but Event 41 details could not be decoded.'
        )
    }

    $Lines = @()

    if ($Details.BugcheckCode -gt 0) {

        $Lines += (
            "Windows recorded a kernel BugCheck ($($Details.BugcheckHex)) before the restart."
        )

        $Lines += (
            'This strongly indicates an operating-system/kernel crash rather than a normal shutdown.'
        )

        if (-not $BugCheckEventPresent) {
            $Lines += (
                'A separate BugCheck Event 1001 was not found in this incident, but Event 41 contains a nonzero BugCheck code.'
            )
        }

        return $Lines
    }

    if (
        $Details.LongPowerButtonPressDetected -or
        $Details.PowerButtonTimestamp -gt 0
    ) {

        $Lines += (
            'Windows recorded evidence associated with the physical power button.'
        )

        $Lines += (
            'A forced power-off or long power-button press is therefore a likely explanation for the unclean shutdown.'
        )

        return $Lines
    }

    if (
        $Details.BugcheckCode -eq 0 -and
        $Details.PowerButtonTimestamp -eq 0
    ) {

        $Lines += (
            'No BugCheck code was recorded and no power-button timestamp was recorded.'
        )

        $Lines += (
            'Windows cannot determine the exact cause from Event 41 alone.'
        )

        $Lines += (
            'Possible causes include sudden power loss, PSU/power-delivery failure, a hardware reset, or a hard system hang followed by a reset/power cycle.'
        )

        if (-not $BugCheckEventPresent) {
            $Lines += (
                'No separate BugCheck / BSOD Event 1001 was found in this incident.'
            )
        }

        return $Lines
    }

    $Lines += (
        'Windows recorded an unclean restart, but the available Event 41 fields do not identify a definitive cause.'
    )

    return $Lines
}


# ============================================================
# RETRIEVE EVENTS
# ============================================================

$CollectedEvents = @()

foreach ($Definition in $InterestingEvents) {

    foreach ($Provider in $Definition.ProviderNames) {

        $Filter = @{
            LogName      = $Definition.LogName
            Id           = $Definition.Id
            ProviderName = $Provider
            StartTime    = $RangeStart
            EndTime      = $RangeEnd
        }

        try {

            $FoundEvents = Get-WinEvent `
                -FilterHashtable $Filter `
                -ErrorAction SilentlyContinue

            foreach ($Event in $FoundEvents) {

                $Event | Add-Member `
                    -NotePropertyName AnalysisCategory `
                    -NotePropertyValue $Definition.Category `
                    -Force

                $Event | Add-Member `
                    -NotePropertyName AnalysisSeverity `
                    -NotePropertyValue $Definition.Severity `
                    -Force

                $Event | Add-Member `
                    -NotePropertyName AnalysisIsContext `
                    -NotePropertyValue $Definition.IsContext `
                    -Force

                $CollectedEvents += $Event
            }
        }
        catch {
        }
    }
}


# ============================================================
# REMOVE EXACT DUPLICATES
# ============================================================

$CollectedEvents = @(
    $CollectedEvents |
    Sort-Object LogName, RecordId -Unique
)


# ============================================================
# COLLAPSE DUPLICATE WER REPORTS
# ============================================================

$DeduplicatedEvents = @()

$GroupedEvents = $CollectedEvents |
    Group-Object {

        if ($_.ProviderName -eq 'Windows Error Reporting') {

            $ReportId = Get-WerReportId -Event $_

            if ($ReportId) {
                return "WER:$ReportId"
            }
        }

        return "EVENT:$($_.LogName):$($_.RecordId)"
    }


foreach ($Group in $GroupedEvents) {

    if ($Group.Name.StartsWith('WER:')) {

        $Selected = $Group.Group |
            Sort-Object {
                if ($_.Message) {
                    $_.Message.Length
                }
                else {
                    0
                }
            } -Descending |
            Select-Object -First 1

        $DeduplicatedEvents += $Selected
    }
    else {
        $DeduplicatedEvents += $Group.Group
    }
}


# ============================================================
# FILTER UNRELATED CONTEXT EVENTS
# ============================================================

$AllFaultEvents = @(
    $DeduplicatedEvents |
    Where-Object {
        -not $_.AnalysisIsContext
    }
)


$RelevantContextEvents = @(
    $DeduplicatedEvents |
    Where-Object {
        $_.AnalysisIsContext
    } |
    Where-Object {

        $ContextEvent = $_
        $IsRelevant = $false

        foreach ($FaultEvent in $AllFaultEvents) {

            $DifferenceMinutes = [math]::Abs(
                (
                    $ContextEvent.TimeCreated -
                    $FaultEvent.TimeCreated
                ).TotalMinutes
            )

            if ($DifferenceMinutes -le $ContextWindowMinutes) {
                $IsRelevant = $true
                break
            }
        }

        $IsRelevant
    }
)


$Events = @(
    @(
        $AllFaultEvents
        $RelevantContextEvents
    ) |
    Sort-Object TimeCreated, RecordId
)


# ============================================================
# EMPTY RESULT
# ============================================================

if ($Events.Count -eq 0) {

    Write-Host
    Write-Host "============================================================" -ForegroundColor Cyan
    Write-Host " WINDOWS ABNORMAL EVENT ANALYSIS" -ForegroundColor Cyan
    Write-Host "============================================================" -ForegroundColor Cyan
    Write-Host

    Write-WrappedHost `
        -Text (
            "No selected abnormal events were found between {0} and {1}." -f `
            $RangeStart.ToString('yyyy-MM-dd'),
            $RangeEnd.AddDays(-1).ToString('yyyy-MM-dd')
        ) `
        -ForegroundColor Green

    Write-Host
    exit 0
}


# ============================================================
# BUILD INCIDENT GROUPS
# ============================================================

$Incidents = @()
$CurrentIncident = @()

foreach ($Event in $Events) {

    if ($CurrentIncident.Count -eq 0) {
        $CurrentIncident = @($Event)
        continue
    }

    $Previous = $CurrentIncident[-1]

    $Gap = (
        $Event.TimeCreated -
        $Previous.TimeCreated
    ).TotalMinutes

    if ($Gap -le $IncidentGapMinutes) {
        $CurrentIncident += $Event
    }
    else {
        $Incidents += ,@($CurrentIncident)
        $CurrentIncident = @($Event)
    }
}

if ($CurrentIncident.Count -gt 0) {
    $Incidents += ,@($CurrentIncident)
}


# ============================================================
# SUMMARY COUNTS
# ============================================================

$FaultEvents = @(
    $Events |
    Where-Object {
        -not $_.AnalysisIsContext
    }
)

$ContextEvents = @(
    $Events |
    Where-Object {
        $_.AnalysisIsContext
    }
)

$CriticalCount = @(
    $Events |
    Where-Object {
        $_.AnalysisSeverity -eq 'CRITICAL'
    }
).Count

$HighCount = @(
    $Events |
    Where-Object {
        $_.AnalysisSeverity -eq 'HIGH'
    }
).Count

$MediumCount = @(
    $Events |
    Where-Object {
        $_.AnalysisSeverity -eq 'MEDIUM'
    }
).Count


$CriticalIncidentCount = @(
    $Incidents |
    Where-Object {

        @(
            $_ |
            Where-Object {
                $_.AnalysisSeverity -eq 'CRITICAL'
            }
        ).Count -gt 0
    }
).Count


$AbnormalIncidentCount = @(
    $Incidents |
    Where-Object {

        $CriticalInside = @(
            $_ |
            Where-Object {
                $_.AnalysisSeverity -eq 'CRITICAL'
            }
        ).Count

        $FaultsInside = @(
            $_ |
            Where-Object {
                -not $_.AnalysisIsContext
            }
        ).Count

        (
            $FaultsInside -gt 0 -and
            $CriticalInside -eq 0
        )
    }
).Count


$TotalIncidentCount = `
    $CriticalIncidentCount +
    $AbnormalIncidentCount


# ============================================================
# HEADER
# ============================================================

Write-Host
Write-Host "============================================================" -ForegroundColor Cyan
Write-Host " WINDOWS ABNORMAL EVENT ANALYSIS" -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Cyan
Write-Host

Write-WrappedHost `
    -Text ("Computer     : {0}" -f $env:COMPUTERNAME) `
    -ContinuationIndent 15

Write-WrappedHost `
    -Text (
        "Date range   : {0} through {1}" -f `
        $RangeStart.ToString('yyyy-MM-dd'),
        $RangeEnd.AddDays(-1).ToString('yyyy-MM-dd')
    ) `
    -ContinuationIndent 15

Write-Host (
    "Display mode : {0}" -f `
    $(if ($VerboseMessages) { 'Verbose' } else { 'Compact' })
)

Write-Host


# ============================================================
# SUMMARY
# ============================================================

Write-Host "SUMMARY" -ForegroundColor Cyan
Write-Host "------------------------------------------------------------"

Write-Host "Incidents:" -ForegroundColor Cyan

Write-Host (
    "  {0,-40} : {1}" -f `
    "Critical incidents",
    $CriticalIncidentCount
)

Write-Host (
    "  {0,-40} : {1}" -f `
    "Abnormal incidents",
    $AbnormalIncidentCount
)

Write-Host (
    "  {0,-40} : {1}" -f `
    "Total incidents",
    $TotalIncidentCount
)

Write-Host


Write-Host "Events by severity:" -ForegroundColor Cyan

Write-Host (
    "  {0,-40} : {1}" -f `
    "Critical",
    $CriticalCount
)

Write-Host (
    "  {0,-40} : {1}" -f `
    "High",
    $HighCount
)

Write-Host (
    "  {0,-40} : {1}" -f `
    "Medium",
    $MediumCount
)

Write-Host (
    "  {0,-40} : {1}" -f `
    "Info / Context",
    $ContextEvents.Count
)

Write-Host (
    "  {0,-40} : {1}" -f `
    "Total events",
    $Events.Count
)

Write-Host


Write-Host "Events by category:" -ForegroundColor Cyan

$Summary = $Events |
    Group-Object AnalysisCategory |
    Sort-Object `
        @{ Expression = 'Count'; Descending = $true },
        @{ Expression = 'Name';  Descending = $false }

foreach ($Item in $Summary) {

    Write-Host (
        "  {0,-40} : {1}" -f `
        $Item.Name,
        $Item.Count
    )
}

Write-Host (
    "  {0,-40} : {1}" -f `
    "Total events",
    $Events.Count
)


# ============================================================
# PRINT INCIDENTS
# ============================================================

$IncidentNumber = 0

foreach ($Incident in $Incidents) {

    $IncidentStart = $Incident[0].TimeCreated
    $IncidentEnd   = $Incident[-1].TimeCreated

    $IncidentFaults = @(
        $Incident |
        Where-Object {
            -not $_.AnalysisIsContext
        }
    )

    $IncidentCritical = @(
        $Incident |
        Where-Object {
            $_.AnalysisSeverity -eq 'CRITICAL'
        }
    )

    if ($IncidentFaults.Count -eq 0) {
        continue
    }

    $IncidentNumber++

    Write-Host
    Write-Host "============================================================" -ForegroundColor Cyan

    if ($IncidentCritical.Count -gt 0) {

        Write-Host (
            " CRITICAL INCIDENT {0}" -f $IncidentNumber
        ) -ForegroundColor Red
    }
    else {

        Write-Host (
            " ABNORMAL INCIDENT {0}" -f $IncidentNumber
        ) -ForegroundColor DarkYellow
    }

    Write-Host "============================================================" -ForegroundColor Cyan

    Write-WrappedHost `
        -Text (
            "Time range : {0} -> {1}" -f `
            $IncidentStart.ToString('yyyy-MM-dd HH:mm:ss'),
            $IncidentEnd.ToString('yyyy-MM-dd HH:mm:ss')
        ) `
        -ContinuationIndent 13

    Write-Host


    # --------------------------------------------------------
    # CRASH / INCIDENT INFORMATION
    # --------------------------------------------------------

    $BugChecks = @(
        $Incident |
        ForEach-Object {
            Get-BugCheckCode -Event $_
        } |
        Where-Object {
            $_
        } |
        Select-Object -Unique
    )

    $DumpPaths = @(
        $Incident |
        ForEach-Object {
            Get-DumpPaths -Event $_
        } |
        Where-Object {
            $_
        } |
        Select-Object -Unique
    )

    $ReportIds = @(
        $Incident |
        ForEach-Object {
            Get-WerReportId -Event $_
        } |
        Where-Object {
            $_
        } |
        Select-Object -Unique
    )


    $WerDetailObjects = @(
        $Incident |
        Where-Object {
            $_.ProviderName -eq 'Windows Error Reporting'
        } |
        ForEach-Object {
            Get-WerDetails -Event $_
        } |
        Where-Object {
            $_ -and $_.Problem -and $_.Problem -ne 'BlueScreen'
        }
    )


    if ($BugChecks.Count -gt 0) {

        Write-Host "Crash information:" -ForegroundColor Cyan

        foreach ($Code in $BugChecks) {
            Write-Host (
                "  BugCheck   : {0}" -f $Code
            ) -ForegroundColor Yellow
        }

        foreach ($Path in $DumpPaths) {
            Write-WrappedHost `
                -Text ("  Dump       : {0}" -f $Path) `
                -ForegroundColor Yellow `
                -ContinuationIndent 15
        }

        foreach ($ReportId in $ReportIds) {
            Write-WrappedHost `
                -Text ("  Report ID  : {0}" -f $ReportId) `
                -ForegroundColor Yellow `
                -ContinuationIndent 15
        }

        Write-Host
    }

    elseif (
        $WerDetailObjects.Count -gt 0 -or
        $DumpPaths.Count -gt 0 -or
        $ReportIds.Count -gt 0
    ) {

        Write-Host "Incident information:" -ForegroundColor Cyan

        Write-Host (
            "  Type       : Windows Error Reporting"
        ) -ForegroundColor Yellow

        foreach ($WerDetails in $WerDetailObjects) {

            if ($WerDetails.Problem) {
                Write-WrappedHost `
                    -Text ("  Problem    : {0}" -f $WerDetails.Problem) `
                    -ForegroundColor Yellow `
                    -ContinuationIndent 15
            }

            if ($WerDetails.Application) {
                Write-WrappedHost `
                    -Text ("  Application: {0}" -f $WerDetails.Application) `
                    -ForegroundColor Yellow `
                    -ContinuationIndent 15
            }

            if ($WerDetails.Version) {
                Write-WrappedHost `
                    -Text ("  Version    : {0}" -f $WerDetails.Version) `
                    -ForegroundColor Yellow `
                    -ContinuationIndent 15
            }

            if ($WerDetails.Module) {
                Write-WrappedHost `
                    -Text ("  Module     : {0}" -f $WerDetails.Module) `
                    -ForegroundColor Yellow `
                    -ContinuationIndent 15
            }

            if ($WerDetails.Exception) {
                Write-WrappedHost `
                    -Text ("  Exception  : {0}" -f $WerDetails.Exception) `
                    -ForegroundColor Yellow `
                    -ContinuationIndent 15
            }
        }

        foreach ($Path in $DumpPaths) {
            Write-WrappedHost `
                -Text ("  Dump       : {0}" -f $Path) `
                -ForegroundColor Yellow `
                -ContinuationIndent 15
        }

        foreach ($ReportId in $ReportIds) {
            Write-WrappedHost `
                -Text ("  Report ID  : {0}" -f $ReportId) `
                -ForegroundColor Yellow `
                -ContinuationIndent 15
        }

        Write-Host
    }


    # --------------------------------------------------------
    # RESTART ANALYSIS
    # --------------------------------------------------------

    $KernelPowerEvents = @(
        $Incident |
        Where-Object {
            $_.ProviderName -eq 'Microsoft-Windows-Kernel-Power' -and
            $_.Id -eq 41
        }
    )

    if ($KernelPowerEvents.Count -gt 0) {

        $BugCheckEventPresent = @(
            $Incident |
            Where-Object {
                $_.AnalysisCategory -eq 'BUGCHECK / BSOD'
            }
        ).Count -gt 0

        foreach ($KernelPowerEvent in $KernelPowerEvents) {

            $PowerDetails = Get-KernelPower41Details -Event $KernelPowerEvent

            if ($PowerDetails) {

                Write-Host "Restart analysis:" -ForegroundColor Cyan

                if ($PowerDetails.BugcheckCode -gt 0) {
                    Write-Host (
                        "  BugCheck code          : {0} ({1})" -f `
                        $PowerDetails.BugcheckCode,
                        $PowerDetails.BugcheckHex
                    ) -ForegroundColor Yellow
                }
                else {
                    Write-Host (
                        "  BugCheck code          : 0 (none recorded)"
                    ) -ForegroundColor Yellow
                }

                Write-Host (
                    "  Power button timestamp : {0}" -f `
                    $PowerDetails.PowerButtonTimestamp
                ) -ForegroundColor Yellow

                if (
                    -not [string]::IsNullOrWhiteSpace(
                        $PowerDetails.SleepInProgress
                    )
                ) {
                    Write-Host (
                        "  Sleep in progress      : {0}" -f `
                        $PowerDetails.SleepInProgress
                    ) -ForegroundColor Yellow
                }

                if (
                    -not [string]::IsNullOrWhiteSpace(
                        $PowerDetails.BootAppStatus
                    )
                ) {
                    Write-Host (
                        "  Boot application status: {0}" -f `
                        $PowerDetails.BootAppStatus
                    ) -ForegroundColor Yellow
                }

                Write-Host (
                    "  Long power-button press : {0}" -f `
                    $(if ($PowerDetails.LongPowerButtonPressDetected) {
                        'Yes'
                    }
                    else {
                        'No'
                    })
                ) -ForegroundColor Yellow

                Write-Host
                Write-Host "  Interpretation:" -ForegroundColor Cyan

                $Interpretation = @(
                    Get-KernelPowerInterpretation `
                        -Details $PowerDetails `
                        -BugCheckEventPresent $BugCheckEventPresent
                )

                foreach ($Line in $Interpretation) {
                    Write-WrappedHost `
                        -Text $Line `
                        -ForegroundColor Yellow `
                        -Indent 4 `
                        -ContinuationIndent 4
                }

                Write-Host
            }
        }
    }


    # --------------------------------------------------------
    # TIMELINE
    # --------------------------------------------------------

    Write-Host "Timeline:" -ForegroundColor Cyan
    Write-Host

    foreach ($Event in $Incident) {

        $Time = $Event.TimeCreated.ToString('HH:mm:ss')

        $TimePrefix = "  {0}  " -f $Time

        switch ($Event.AnalysisSeverity) {

            'CRITICAL' {
                $SeverityText  = "[CRITICAL] "
                $SeverityColor = "Red"
            }

            'HIGH' {
                $SeverityText  = "[HIGH]     "
                $SeverityColor = "Red"
            }

            'MEDIUM' {
                $SeverityText  = "[MEDIUM]   "
                $SeverityColor = "DarkYellow"
            }

            'INFO' {
                $SeverityText  = "[INFO]     "
                $SeverityColor = "Green"
            }

            default {
                $SeverityText  = "[{0}] " -f $Event.AnalysisSeverity
                $SeverityColor = ""
            }
        }

        Write-Host $TimePrefix -NoNewline

        if ([string]::IsNullOrWhiteSpace($SeverityColor)) {
            Write-Host $SeverityText -NoNewline
        }
        else {
            Write-Host `
                $SeverityText `
                -ForegroundColor $SeverityColor `
                -NoNewline
        }

        $TimelinePrefixLength = `
            $TimePrefix.Length +
            $SeverityText.Length

        Write-WrappedHost `
            -Text (
                "{0} / {1} / ID {2}" -f `
                $Event.AnalysisCategory,
                $Event.ProviderName,
                $Event.Id
            ) `
            -FirstLineUsed $TimelinePrefixLength `
            -ContinuationIndent $TimelinePrefixLength

        $Diagnostic = Get-EventDiagnosticSummary -Event $Event

        Write-WrappedHost `
            -Text $Diagnostic `
            -ForegroundColor Yellow `
            -Indent 13 `
            -ContinuationIndent 13

        if ($VerboseMessages) {

            Write-Host
            Write-Host "             Full message:" -ForegroundColor DarkGray

            foreach ($Line in ($Event.Message -split '\r?\n')) {

                Write-WrappedHost `
                    -Text $Line `
                    -ForegroundColor Yellow `
                    -Indent 13 `
                    -ContinuationIndent 13
            }

            Write-Host

            Write-Host (
                "             Log={0}, RecordID={1}, Level={2}" -f `
                $Event.LogName,
                $Event.RecordId,
                $Event.LevelDisplayName
            ) -ForegroundColor DarkGray
        }

        Write-Host
    }
}


# ============================================================
# REFERENCED OLDER EVENTS
# ============================================================

$PrintedReferences = [System.Collections.Generic.HashSet[string]]::new()
$OlderReferencesFound = $false

foreach ($Event in $Events) {

    $ReferencedIds = @(
        Get-ReferencedRecordIds -Event $Event
    )

    foreach ($ReferencedId in $ReferencedIds) {

        $LogsToSearch = @(
            $Event.LogName
            'System'
            'Application'
        ) | Select-Object -Unique

        foreach ($LogName in $LogsToSearch) {

            $ReferenceKey = "$LogName/$ReferencedId"

            if ($PrintedReferences.Contains($ReferenceKey)) {
                continue
            }

            try {

                $ReferencedEvent = Get-WinEvent `
                    -LogName $LogName `
                    -FilterXPath "*[System[EventRecordID=$ReferencedId]]" `
                    -ErrorAction SilentlyContinue |
                    Select-Object -First 1

                if (
                    $ReferencedEvent -and
                    $ReferencedEvent.TimeCreated -lt $RangeStart
                ) {

                    [void] $PrintedReferences.Add($ReferenceKey)

                    if (-not $OlderReferencesFound) {

                        Write-Host
                        Write-Host "============================================================" -ForegroundColor Magenta
                        Write-Host " REFERENCED EVENTS FROM BEFORE SELECTED RANGE" -ForegroundColor Magenta
                        Write-Host "============================================================" -ForegroundColor Magenta

                        $OlderReferencesFound = $true
                    }

                    Write-Host

                    Write-WrappedHost `
                        -Text (
                            "{0}  {1} / Event ID {2} / Record ID {3}" -f `
                            $ReferencedEvent.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss'),
                            $ReferencedEvent.ProviderName,
                            $ReferencedEvent.Id,
                            $ReferencedEvent.RecordId
                        ) `
                        -ContinuationIndent 21

                    Write-WrappedHost `
                        -Text (Get-FirstMessageLine -Event $ReferencedEvent) `
                        -ForegroundColor Yellow

                    if ($VerboseMessages) {

                        Write-Host

                        foreach ($Line in ($ReferencedEvent.Message -split '\r?\n')) {
                            Write-WrappedHost `
                                -Text $Line `
                                -ForegroundColor Yellow
                        }
                    }

                    break
                }
            }
            catch {
            }
        }
    }
}


# ============================================================
# FINISH
# ============================================================

Write-Host
Write-Host "============================================================" -ForegroundColor Cyan
Write-Host " ANALYSIS COMPLETE" -ForegroundColor Green
Write-Host "============================================================" -ForegroundColor Cyan
Write-Host
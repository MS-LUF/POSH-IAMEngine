function Write-IAMLog {
    <#
    .SYNOPSIS
        Writes a log entry to the target configured in the JSON config's 'Logging' section.
    .DESCRIPTION
        Does nothing if $LogConfig is absent or Logging.Enabled = $false. Filters entries below
        Logging.MinimumLevel (default 'Information'). Dispatches to file or Windows Event Log
        based on Logging.Mode (default 'File').

        A logging failure never interrupts a provisioning run: if EventLog mode fails (e.g. the
        source cannot be registered), the entry falls back to file logging; if file logging also
        fails, the failure is surfaced once via Write-Warning/Write-Verbose instead of throwing.
    .PARAMETER Level
        Severity of the entry: Information, Warning, or Error.
    .PARAMETER Message
        The log message text.
    .PARAMETER LogConfig
        The 'Logging' section of the JSON config (PSCustomObject), typically $config.Logging.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Information', 'Warning', 'Error')]
        [string]$Level,

        [Parameter(Mandatory)]
        [string]$Message,

        [Parameter()]
        $LogConfig
    )

    if (-not $LogConfig -or $LogConfig.Enabled -eq $false) { return }

    $levelRank = @{ Information = 0; Warning = 1; Error = 2 }
    $minimumLevel = if ($LogConfig.MinimumLevel -and $levelRank.ContainsKey([string]$LogConfig.MinimumLevel)) {
        [string]$LogConfig.MinimumLevel
    } else {
        'Information'
    }
    if ($levelRank[$Level] -lt $levelRank[$minimumLevel]) { return }

    $mode = if ($LogConfig.Mode) { [string]$LogConfig.Mode } else { 'File' }
    $timestamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    $line = "$timestamp [$Level] $Message"

    if ($mode -eq 'EventLog') {
        if (Write-IAMEventLogEntry -Level $Level -Message $Message -EventLogConfig $LogConfig.EventLog) {
            return
        }
        $line = "$timestamp [$Level] (EventLog target unavailable, fell back to file) $Message"
    }

    if (-not (Write-IAMFileLogEntry -Line $line -FileConfig $LogConfig.File)) {
        if ($Level -eq 'Error') {
            Write-Warning "[IAMENGINE] Logging failed for the configured target(s); original message: $Message"
        } else {
            Write-Verbose "[IAMENGINE] Logging failed for the configured target(s); original message: $Message"
        }
    }
}

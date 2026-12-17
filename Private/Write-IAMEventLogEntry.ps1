function Write-IAMEventLogEntry {
    <#
    .SYNOPSIS
        Writes one entry to the Windows Event Log using the configured per-level event ID.
    .DESCRIPTION
        Registers the event source on first use if it does not already exist. Never throws -
        returns $false on any failure (e.g. insufficient rights to register the source) so the
        caller can fall back to file logging.
    .PARAMETER Level
        Severity of the entry: Information, Warning, or Error.
    .PARAMETER Message
        The log message text.
    .PARAMETER EventLogConfig
        The 'Logging.EventLog' section of the JSON config (PSCustomObject), or $null for defaults.
        Recognized members: LogName, Source, EventIdInformation, EventIdWarning, EventIdError.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Information', 'Warning', 'Error')]
        [string]$Level,

        [Parameter(Mandatory)]
        [string]$Message,

        [Parameter()]
        $EventLogConfig
    )

    $logName = if ($EventLogConfig -and $EventLogConfig.LogName) { [string]$EventLogConfig.LogName } else { 'Application' }
    $source  = if ($EventLogConfig -and $EventLogConfig.Source)  { [string]$EventLogConfig.Source }  else { 'IAMENGINE' }

    $eventId = switch ($Level) {
        'Information' {
            if ($EventLogConfig -and $EventLogConfig.EventIdInformation) { [int]$EventLogConfig.EventIdInformation } else { 1000 }
        }
        'Warning' {
            if ($EventLogConfig -and $EventLogConfig.EventIdWarning) { [int]$EventLogConfig.EventIdWarning } else { 2000 }
        }
        'Error' {
            if ($EventLogConfig -and $EventLogConfig.EventIdError) { [int]$EventLogConfig.EventIdError } else { 3000 }
        }
    }

    $entryType = [System.Diagnostics.EventLogEntryType]$Level

    try {
        if (-not (Test-IAMEventLogSourceExists -Source $source)) {
            New-EventLog -LogName $logName -Source $source -ErrorAction Stop
        }
        Write-EventLog -LogName $logName -Source $source -EventId $eventId -EntryType $entryType -Message $Message -ErrorAction Stop
        return $true
    } catch {
        return $false
    }
}

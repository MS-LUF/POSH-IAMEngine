function Write-IAMFileLogEntry {
    <#
    .SYNOPSIS
        Appends one line to the configured IAMENGINE log file.
    .DESCRIPTION
        Creates the target folder if needed. Defaults to '$env:USERPROFILE\Documents\Logs' and a
        filename of 'IAMENGINE-{yyyyMMdd}.log' when the File section (or its members) is absent.
        Never throws - returns $false on any failure so the caller can fall back gracefully.
        Writes under -WhatIf too: a cmdlet run with -WhatIf passes $WhatIfPreference to the
        functions it calls, and the log of a preview is not a change to preview.
    .PARAMETER Line
        The fully formatted log line to append.
    .PARAMETER FileConfig
        The 'Logging.File' section of the JSON config (PSCustomObject), or $null for defaults.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [string]$Line,

        [Parameter()]
        $FileConfig
    )

    $folder = if ($FileConfig -and $FileConfig.Path) {
        [System.Environment]::ExpandEnvironmentVariables([string]$FileConfig.Path)
    } else {
        Join-Path $env:USERPROFILE 'Documents\Logs'
    }

    $fileNamePattern = if ($FileConfig -and $FileConfig.FileName) {
        [string]$FileConfig.FileName
    } else {
        'IAMENGINE-{yyyyMMdd}.log'
    }
    $fileName = $fileNamePattern -replace '\{yyyyMMdd\}', (Get-Date -Format 'yyyyMMdd')

    try {
        if (-not (Test-Path -Path $folder -PathType Container)) {
            New-Item -Path $folder -ItemType Directory -Force -ErrorAction Stop -WhatIf:$false -Confirm:$false | Out-Null
        }
        $filePath = Join-Path $folder $fileName
        Add-Content -Path $filePath -Value $Line -Encoding UTF8 -ErrorAction Stop -WhatIf:$false -Confirm:$false
        return $true
    } catch {
        return $false
    }
}

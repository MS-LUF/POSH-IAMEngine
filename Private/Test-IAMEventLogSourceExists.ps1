function Test-IAMEventLogSourceExists {
    <#
    .SYNOPSIS
        Thin, mockable wrapper around [System.Diagnostics.EventLog]::SourceExists().
    .DESCRIPTION
        Pester cannot mock a static .NET method call directly; wrapping it in a function
        keeps Write-IAMEventLogEntry testable without requiring a real Windows Event Log.

        Non-elevated processes can get a SecurityException from SourceExists() because the
        underlying check enumerates all logs, including 'Security', which they cannot read.
        That case is treated as "cannot confirm the source exists" (returns $false) rather
        than surfaced as an error - the caller will then attempt registration, which fails
        the same way for the same reason and is handled there.
    .PARAMETER Source
        Event source name to check.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Private helper; Exists is part of the question the function answers, not a plural noun.')]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [string]$Source
    )

    try {
        [System.Diagnostics.EventLog]::SourceExists($Source)
    } catch {
        $false
    }
}

#Requires -Version 5.1
<#
.SYNOPSIS
    Runs the IAMENGINE test plan: the Pester suite, then a mandatory PSScriptAnalyzer phase.
.DESCRIPTION
    Phase 1 - Pester. Phase 2 - PSScriptAnalyzer (default rules, every severity: the same analysis as the CI pipeline) on the whole repository, always
    run after Pester, even when tests failed. Requires PSScriptAnalyzer:
    Install-Module PSScriptAnalyzer -Scope CurrentUser. A missing PSScriptAnalyzer fails the run.

    Requires Pester 5.x: Install-Module Pester -MinimumVersion 5.0 -MaximumVersion 5.99.99 -Force
    The newest installed Pester 5.x is used, even when Pester 6 is also installed.

    The exit code is the number of failed tests, plus the number of test files (containers) that
    failed to load or run, plus the number of PSScriptAnalyzer findings, so 0 means everything
    passed. With -Shell Both, the Pester suite runs once under Windows PowerShell 5.1
    (powershell.exe) and once under PowerShell 7 (pwsh), then PSScriptAnalyzer runs once, and the
    exit code is the sum of the three.
.PARAMETER OutputFormat
    Report format (NUnitXml by default, compatible with Azure DevOps).
.PARAMETER Tag
    Filters on Pester tags (e.g.: 'Unit', 'Integration').
.PARAMETER ExcludeTag
    Excludes tests with these tags.
.PARAMETER Shell
    Current (default) runs the suite in the current PowerShell. Both runs it under Windows
    PowerShell 5.1 and PowerShell 7; each report gets the edition in its name
    (TestResults.NUnit.Desktop.xml, TestResults.NUnit.Core.xml).
.PARAMETER ReportSuffix
    Optional suffix added to the report file name. Used by -Shell Both.
.PARAMETER NoAnalyzer
    Internal: used by -Shell Both for its two Pester runs, so PSScriptAnalyzer runs once, after
    both. Do not use it to skip the analysis: the PSScriptAnalyzer phase is mandatory.
.EXAMPLE
    .\Run-Tests.ps1
.EXAMPLE
    .\Run-Tests.ps1 -Shell Both
.EXAMPLE
    .\Run-Tests.ps1 -OutputFormat JUnitXml
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '',
    Justification = 'Interactive console test runner: coloured progress and summary lines are its output; results are returned through the exit code and the XML report.')]
param(
    [ValidateSet('NUnitXml', 'JUnitXml')]
    [string]$OutputFormat = 'NUnitXml',

    [string[]]$Tag,
    [string[]]$ExcludeTag,

    [ValidateSet('Current', 'Both')]
    [string]$Shell = 'Current',

    [string]$ReportSuffix,

    [Parameter(DontShow)]
    [switch]$NoAnalyzer
)

# Phase 2 of the test plan: PSScriptAnalyzer (default rules, all severities) on the whole repository. Returns the number of
# findings (1 when PSScriptAnalyzer is missing: the phase is mandatory).
function Invoke-AnalyzerPhase {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    Write-Host "`n=== PSScriptAnalyzer (default rules, all severities) on $repoRoot ===" -ForegroundColor Cyan
    if (-not (Get-Module -ListAvailable -Name PSScriptAnalyzer)) {
        Write-Error 'PSScriptAnalyzer is required by the test plan. Install it with: Install-Module PSScriptAnalyzer -Scope CurrentUser'
        return 1
    }
    Import-Module PSScriptAnalyzer
    # Default rule set and every severity (Error, Warning, Information): the CI pipeline fails on
    # any of them, so the local run must find exactly what CI finds. Do not narrow it with
    # -Settings PSGallery, which checks only about 20 rules.
    $findings = @(Invoke-ScriptAnalyzer -Path $repoRoot -Recurse)
    if ($findings.Count -gt 0) {
        $findings | Format-Table RuleName, Severity, ScriptName, Line, Message -AutoSize -Wrap |
            Out-String -Width 250 | Write-Host
    }
    Write-Host "PSScriptAnalyzer: $($findings.Count) finding(s)." -ForegroundColor $(
        if ($findings.Count -gt 0) { 'Red' } else { 'Green' }
    )
    return $findings.Count
}

if ($Shell -eq 'Both') {
    $total = 0
    foreach ($edition in @(
            @{ Name = 'Desktop'; Exe = 'powershell.exe' },
            @{ Name = 'Core';    Exe = 'pwsh' })) {
        if (-not (Get-Command $edition.Exe -ErrorAction SilentlyContinue)) {
            Write-Error "$($edition.Exe) was not found: cannot run the suite under the $($edition.Name) edition."
            $total++
            continue
        }
        Write-Host "`n=== Running the suite under $($edition.Exe) ===" -ForegroundColor Cyan
        $childArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $PSCommandPath,
            '-OutputFormat', $OutputFormat, '-ReportSuffix', $edition.Name, '-NoAnalyzer')
        if ($Tag)        { $childArgs += @('-Tag', ($Tag -join ',')) }
        if ($ExcludeTag) { $childArgs += @('-ExcludeTag', ($ExcludeTag -join ',')) }
        & $edition.Exe @childArgs
        $total += $LASTEXITCODE
    }
    $total += Invoke-AnalyzerPhase
    Write-Host "`nCombined result: $total failure(s) across both editions and PSScriptAnalyzer." -ForegroundColor $(
        if ($total -gt 0) { 'Red' } else { 'Green' }
    )
    exit $total
}

# Normalize comma-separated values received from a child process started with -File.
if ($Tag)        { $Tag        = @($Tag        | ForEach-Object { $_ -split ',' }) }
if ($ExcludeTag) { $ExcludeTag = @($ExcludeTag | ForEach-Object { $_ -split ',' }) }

$minVersion = [Version]'5.0.0'
$maxVersion = [Version]'5.99.99'
$pester = Get-Module -Name Pester -ListAvailable |
    Where-Object { $_.Version -ge $minVersion -and $_.Version -le $maxVersion } |
    Sort-Object Version -Descending |
    Select-Object -First 1

if (-not $pester) {
    Write-Error "Pester 5.x is required. Install it with: Install-Module Pester -MinimumVersion 5.0 -MaximumVersion 5.99.99 -Force -SkipPublisherCheck"
    exit 1
}

Import-Module Pester -RequiredVersion $pester.Version -Force

$config = New-PesterConfiguration

$config.Run.Path         = $PSScriptRoot
$config.Run.PassThru     = $true
$config.Output.Verbosity = 'Detailed'

$reportName = "TestResults.$($OutputFormat -replace 'Xml','')"
if ($ReportSuffix) { $reportName += ".$ReportSuffix" }

$config.TestResult.Enabled      = $true
$config.TestResult.OutputFormat = $OutputFormat
$config.TestResult.OutputPath   = Join-Path $PSScriptRoot "$reportName.xml"

if ($Tag)        { $config.Filter.Tag        = $Tag }
if ($ExcludeTag) { $config.Filter.ExcludeTag = $ExcludeTag }

$result = Invoke-Pester -Configuration $config

$failures = $result.FailedCount + $result.FailedContainersCount

Write-Host ("`nResults (PowerShell {0}, Pester {1}): {2} passed - {3} failed - {4} skipped - {5} not run - {6} failed container(s) (total: {7})" -f
    $PSVersionTable.PSVersion, $pester.Version, $result.PassedCount, $result.FailedCount,
    $result.SkippedCount, $result.NotRunCount, $result.FailedContainersCount, $result.TotalCount) -ForegroundColor $(
    if ($failures -gt 0) { 'Red' } else { 'Green' }
)

if (-not $NoAnalyzer) { $failures += Invoke-AnalyzerPhase }

exit $failures

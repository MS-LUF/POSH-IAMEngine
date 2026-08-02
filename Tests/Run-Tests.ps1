#Requires -Version 5.1
<#
.SYNOPSIS
    Runs the Pester test suite for the IAMENGINE module.
.DESCRIPTION
    Requires Pester 5.x: Install-Module Pester -MinimumVersion 5.0 -Force
.PARAMETER OutputFormat
    Report format (NUnitXml by default, compatible with Azure DevOps).
.PARAMETER Tag
    Filters on Pester tags (e.g.: 'Unit', 'Integration').
.PARAMETER ExcludeTag
    Excludes tests with these tags.
.EXAMPLE
    .\Run-Tests.ps1
.EXAMPLE
    .\Run-Tests.ps1 -OutputFormat NUnitXml
#>
param(
    [ValidateSet('NUnitXml', 'JUnitXml')]
    [string]$OutputFormat = 'NUnitXml',

    [string[]]$Tag,
    [string[]]$ExcludeTag
)

$requiredVersion = [Version]'5.0.0'
$pester = Get-Module -Name Pester -ListAvailable | Sort-Object Version -Descending | Select-Object -First 1

if (-not $pester -or $pester.Version -lt $requiredVersion) {
    Write-Error "Pester $requiredVersion or higher is required. Install it with: Install-Module Pester -MinimumVersion 5.0 -Force -SkipPublisherCheck"
    exit 1
}

Import-Module Pester -MinimumVersion $requiredVersion -Force

$config = New-PesterConfiguration

$config.Run.Path        = $PSScriptRoot
$config.Output.Verbosity = 'Detailed'

$config.TestResult.Enabled      = $true
$config.TestResult.OutputFormat = $OutputFormat
$config.TestResult.OutputPath   = Join-Path $PSScriptRoot "TestResults.$($OutputFormat -replace 'Xml','').xml"

if ($Tag)        { $config.Filter.Tag        = $Tag }
if ($ExcludeTag) { $config.Filter.ExcludeTag = $ExcludeTag }

$result = Invoke-Pester -Configuration $config

Write-Host "`nResults: $($result.PassedCount) passed · $($result.FailedCount) failed · $($result.SkippedCount) skipped (total: $($result.TotalCount))" -ForegroundColor $(
    if ($result.FailedCount -gt 0) { 'Red' } else { 'Green' }
)

exit $result.FailedCount

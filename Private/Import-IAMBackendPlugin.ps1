function Import-IAMBackendPlugin {
    <#
    .SYNOPSIS
        Loads a backend plugin module and checks that it honours the IAMENGINE plugin contract.
    .DESCRIPTION
        A backend plugin is a separate PowerShell module (named IAMENGINE.<Backend> by convention)
        that exports the contract functions Get-IAMBackendInfo, Test-IAMBackendConfiguration,
        Connect-IAMBackend, Disconnect-IAMBackend and, per capability, New-IAMBackendAccount,
        Set-IAMBackendAccount, Add-IAMBackendGroupMember and (contract 1.1, PrepareAccount)
        Initialize-IAMBackendAccount. IAMENGINE never lists a plugin in
        its own RequiredModules: it loads the module named in the config only when a run uses it.

        Steps:
          1. Reads Backends.<name>.Module (required, a module name) and MinimumVersion (optional).
          2. Reuses the module when it is already loaded at a suitable version; otherwise imports
             it globally by name (it must be on PSModulePath, or already imported by path).
          3. Calls Get-IAMBackendInfo and refuses a plugin whose ContractVersion major is not the
             one IAMENGINE supports (1), or that lacks one of -RequiredCapability.
          4. Checks that the run-level contract functions are exported.

        Every problem throws an InvalidOperationException whose message says what to fix. The
        caller turns it into a terminating error: no row can be processed without the plugin.

        Contract functions are later invoked through the returned module's ExportedCommands,
        which is the same as a module-qualified call: two plugins exporting the same names
        never collide.
    .PARAMETER BackendName
        The key of the backend under Backends (for example Sample).
    .PARAMETER BackendConfig
        The Backends.<name> block of the parsed config.
    .PARAMETER RequiredCapability
        Capabilities the run needs, for example NewAccount.
    .OUTPUTS
        PSCustomObject with Module (PSModuleInfo) and Info (the plugin's Get-IAMBackendInfo output).
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$BackendName,

        [Parameter(Mandatory)]
        [AllowNull()]
        $BackendConfig,

        [Parameter()]
        [string[]]$RequiredCapability = @()
    )

    $supportedContractMajor = 1

    $moduleName = $null
    $minimumVersionText = $null
    if ($null -ne $BackendConfig) {
        if ($BackendConfig.PSObject.Properties['Module']) { $moduleName = [string]$BackendConfig.Module }
        if ($BackendConfig.PSObject.Properties['MinimumVersion']) { $minimumVersionText = [string]$BackendConfig.MinimumVersion }
    }
    if ([string]::IsNullOrWhiteSpace($moduleName)) {
        throw [System.InvalidOperationException]::new(
            "Backends.$BackendName.Module is required: the name of the plugin module, for example IAMENGINE.$BackendName."
        )
    }

    $minimumVersion = $null
    if (-not [string]::IsNullOrWhiteSpace($minimumVersionText)) {
        if (-not [version]::TryParse($minimumVersionText, [ref]$minimumVersion)) {
            throw [System.InvalidOperationException]::new(
                "Backends.$BackendName.MinimumVersion '$minimumVersionText' is not a version."
            )
        }
    }

    $module = Get-Module -Name $moduleName |
        Where-Object { $null -eq $minimumVersion -or $_.Version -ge $minimumVersion } |
        Sort-Object -Property Version -Descending |
        Select-Object -First 1
    if ($null -eq $module) {
        $importParams = @{ Name = $moduleName; Global = $true; PassThru = $true; ErrorAction = 'Stop' }
        if ($null -ne $minimumVersion) { $importParams['MinimumVersion'] = $minimumVersion }
        try {
            $module = Import-Module @importParams | Where-Object { $_.Name -eq $moduleName } | Select-Object -First 1
        } catch {
            throw [System.InvalidOperationException]::new(
                "Cannot load the plugin module '$moduleName' of backend '$BackendName': $($_.Exception.Message) " +
                'Install it on PSModulePath, or import it before the run.',
                $_.Exception
            )
        }
        if ($null -eq $module) {
            throw [System.InvalidOperationException]::new("Cannot load the plugin module '$moduleName' of backend '$BackendName'.")
        }
    }

    $exported = @($module.ExportedCommands.Keys)
    if ($exported -notcontains 'Get-IAMBackendInfo') {
        throw [System.InvalidOperationException]::new(
            "Module '$moduleName' is not an IAMENGINE backend plugin: it does not export Get-IAMBackendInfo."
        )
    }

    $info = & $module.ExportedCommands['Get-IAMBackendInfo']
    $contractVersion = $null
    if ($null -eq $info -or -not [version]::TryParse([string]$info.ContractVersion, [ref]$contractVersion) -or
        $contractVersion.Major -ne $supportedContractMajor) {
        $reported = if ($null -ne $info) { [string]$info.ContractVersion } else { 'none' }
        throw [System.InvalidOperationException]::new(
            "Plugin '$moduleName' implements contract version $reported; IAMENGINE supports $supportedContractMajor.x."
        )
    }

    $capabilities = @($info.Capabilities)
    foreach ($capability in $RequiredCapability) {
        if ($capabilities -notcontains $capability) {
            throw [System.InvalidOperationException]::new(
                "Plugin '$moduleName' $($module.Version) does not provide the '$capability' capability (it provides: $($capabilities -join ', '))."
            )
        }
    }

    foreach ($name in 'Test-IAMBackendConfiguration', 'Connect-IAMBackend', 'Disconnect-IAMBackend') {
        if ($exported -notcontains $name) {
            throw [System.InvalidOperationException]::new("Plugin '$moduleName' does not export the contract function $name.")
        }
    }

    [PSCustomObject]@{
        Module = $module
        Info   = $info
    }
}

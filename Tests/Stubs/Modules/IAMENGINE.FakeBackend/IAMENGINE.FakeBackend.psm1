# Test double of an IAMENGINE backend plugin (tests only).
# Implements the plugin contract (Get-IAMBackendInfo, Test-IAMBackendConfiguration, Connect-IAMBackend,
# Disconnect-IAMBackend, New-IAMBackendAccount, Set-IAMBackendAccount, Add-IAMBackendGroupMember and, contract 1.1,
# Initialize-IAMBackendAccount and New-IAMBackendAccount -Prepared; contract 1.2, Get-IAMBackendIdentity), records every call, and behaves as Initialize-FakeBackend
# says. Its result objects have the shape of the real plugins' results (IAMENGINE.BackendResult).

$script:Behavior = @{}
$script:Calls = [System.Collections.Generic.List[object]]::new()

function Initialize-FakeBackend {
    <#
    .SYNOPSIS
        Resets the recorded calls and sets the fake's behaviour for the next run.
    .PARAMETER ContractVersion
        Contract version reported by Get-IAMBackendInfo.
    .PARAMETER Capabilities
        Capabilities reported by Get-IAMBackendInfo.
    .PARAMETER ConfigurationError
        When set, Test-IAMBackendConfiguration throws this message.
    .PARAMETER ConnectionError
        When set, Connect-IAMBackend throws this message.
    .PARAMETER Outcome
        Per first name (the account's FirstName value). New-IAMBackendAccount: Created (default),
        AlreadyExists, Failed, Conflict (an error record) or Deferred (a warning, no error record).
        Set-IAMBackendAccount: Updated (default), NotFound, Failed. Both: None (no result) or Throw
        (a terminating error that stops the run).
    .PARAMETER PrepareOutcome
        Per first name, for Initialize-IAMBackendAccount: Staged (default), AlreadyExists, Failed,
        None or Throw.
    .PARAMETER IdentityOutcome
        Per first name, for Get-IAMBackendIdentity: Identity (default: identity f-<firstname>, key the
        account's HRKey value), None (a non-terminating error, no output) or Throw (a terminating error).
    .PARAMETER GroupOutcome
        Per group name, for Add-IAMBackendGroupMember: Added (default), Pending, Failed, or Throw (a
        terminating error that stops the run).
    #>
    [CmdletBinding()]
    param(
        [string]$ContractVersion = '1.2',
        [string[]]$Capabilities = @('NewAccount', 'SetAccount', 'GroupMember', 'PrepareAccount', 'Identity'),
        [string]$ConfigurationError,
        [string]$ConnectionError,
        [hashtable]$Outcome = @{},
        [hashtable]$PrepareOutcome = @{},
        [hashtable]$IdentityOutcome = @{},
        [hashtable]$GroupOutcome = @{}
    )
    $script:Behavior = @{
        ContractVersion    = $ContractVersion
        Capabilities       = $Capabilities
        ConfigurationError = $ConfigurationError
        ConnectionError    = $ConnectionError
        Outcome            = $Outcome
        PrepareOutcome     = $PrepareOutcome
        IdentityOutcome    = $IdentityOutcome
        GroupOutcome       = $GroupOutcome
    }
    $script:Calls.Clear()
}

function Get-FakeBackendCall {
    <#
    .SYNOPSIS
        Returns the recorded calls, in order: Name and Parameters (a copy of the bound parameters).
    .PARAMETER Name
        Only the calls of this contract function.
    #>
    [CmdletBinding()]
    param([string]$Name)
    $script:Calls | Where-Object { [string]::IsNullOrEmpty($Name) -or $_.Name -eq $Name }
}

function Add-FakeBackendCall {
    param([string]$Name, [hashtable]$Parameters)
    $script:Calls.Add([PSCustomObject]@{ Name = $Name; Parameters = $Parameters })
}

function Get-IAMBackendInfo {
    <#
    .SYNOPSIS
        Contract: describes the fake plugin (name, contract version, capabilities set by Initialize-FakeBackend).
    #>
    [CmdletBinding()]
    param()
    Add-FakeBackendCall -Name 'Get-IAMBackendInfo' -Parameters @{}
    $version = '1.0'
    if ($script:Behavior.ContainsKey('ContractVersion')) { $version = $script:Behavior['ContractVersion'] }
    $capabilities = @('NewAccount', 'SetAccount', 'GroupMember')
    if ($script:Behavior.ContainsKey('Capabilities')) { $capabilities = $script:Behavior['Capabilities'] }
    [PSCustomObject]@{
        PSTypeName      = 'IAMENGINE.BackendInfo'
        Name            = 'Fake'
        Module          = 'IAMENGINE.FakeBackend'
        ModuleVersion   = [version]'1.0.0'
        ContractVersion = [version]$version
        Capabilities    = [string[]]$capabilities
    }
}

function Test-IAMBackendConfiguration {
    <#
    .SYNOPSIS
        Contract: records the call; throws when Initialize-FakeBackend set a ConfigurationError.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)] [AllowNull()] [object]$BackendConfiguration,
        [Parameter(Mandatory)] [AllowNull()] [System.Collections.IDictionary]$ProfileConfiguration
    )
    Add-FakeBackendCall -Name 'Test-IAMBackendConfiguration' -Parameters @{ BackendConfiguration = $BackendConfiguration; ProfileConfiguration = $ProfileConfiguration }
    if ($script:Behavior['ConfigurationError']) { throw [System.IO.InvalidDataException]::new($script:Behavior['ConfigurationError']) }
    $true
}

function Connect-IAMBackend {
    <#
    .SYNOPSIS
        Contract: records the call; fails when Initialize-FakeBackend set a ConnectionError.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] [AllowNull()] [object]$BackendConfiguration)
    Add-FakeBackendCall -Name 'Connect-IAMBackend' -Parameters @{ BackendConfiguration = $BackendConfiguration }
    if ($script:Behavior['ConnectionError']) {
        $PSCmdlet.ThrowTerminatingError([System.Management.Automation.ErrorRecord]::new(
                [System.InvalidOperationException]::new($script:Behavior['ConnectionError']),
                'FakeBackendConnectionFailed', [System.Management.Automation.ErrorCategory]::ConnectionError, $null))
    }
    [PSCustomObject]@{ PSTypeName = 'IAMENGINE.BackendConnection'; Backend = 'Fake' }
}

function Disconnect-IAMBackend {
    <#
    .SYNOPSIS
        Contract: records the call.
    #>
    [CmdletBinding()]
    param()
    Add-FakeBackendCall -Name 'Disconnect-IAMBackend' -Parameters @{}
}

function New-IAMBackendAccount {
    <#
    .SYNOPSIS
        Contract: records the call and returns the outcome Initialize-FakeBackend set for the account's FirstName (Created by default).
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory)] [System.Collections.IDictionary]$Account,
        [Parameter(Mandatory)] [string]$Role,
        [switch]$Prepared
    )
    $recorded = @{
        Account  = $Account
        Role     = $Role
        Prepared = [bool]$Prepared
        WhatIf   = [bool]$WhatIfPreference
        Confirm = if ($PSBoundParameters.ContainsKey('Confirm')) { [bool]$PSBoundParameters['Confirm'] } else { $null }
    }
    if ($PSBoundParameters.ContainsKey('ErrorAction')) { $recorded['ErrorAction'] = [string]$PSBoundParameters['ErrorAction'] }
    Add-FakeBackendCall -Name 'New-IAMBackendAccount' -Parameters $recorded

    $outcome = 'Created'
    $outcomes = $script:Behavior['Outcome']
    if ($outcomes -and $outcomes.ContainsKey([string]$Account['FirstName'])) { $outcome = $outcomes[[string]$Account['FirstName']] }

    if ($outcome -eq 'Throw') {
        $PSCmdlet.ThrowTerminatingError([System.Management.Automation.ErrorRecord]::new(
                [System.UnauthorizedAccessException]::new('Synthetic authentication failure.'),
                'FakeBackendAuthenticationFailed', [System.Management.Automation.ErrorCategory]::AuthenticationError, $null))
    }
    if ($outcome -eq 'None') { return }

    $identity = 'f-{0}' -f ([string]$Account['FirstName']).ToLowerInvariant()
    $result = [PSCustomObject]@{
        PSTypeName        = 'IAMENGINE.BackendResult'
        Backend           = 'Fake'
        Role              = $Role
        Identity          = $identity
        GeneratedPassword = $null
        ResolvedParams    = $Account
        InputRow          = $null
        Status            = $null
        RequestId         = $null
        Error             = $null
        GroupMembership   = $null
    }

    if ($outcome -eq 'AlreadyExists' -or $outcome -eq 'Failed' -or $outcome -eq 'Conflict') {
        $result.Status = $outcome
        $result.Error = "${identity}: synthetic $outcome."
        $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
                [System.InvalidOperationException]::new($result.Error), "FakeBackend$outcome",
                [System.Management.Automation.ErrorCategory]::InvalidResult, $identity))
        return $result
    }
    if ($outcome -eq 'Deferred') {
        $result.Status = 'Deferred'
        $result.Error = "${identity}: synthetic Deferred: prerequisites not ready."
        Write-Warning $result.Error
        return $result
    }

    if (-not $PSCmdlet.ShouldProcess($identity, 'Create the account')) {
        $result.Status = 'WhatIf'
        return $result
    }
    $secret = [System.Security.SecureString]::new()
    foreach ($character in 'Synthetic-1'.ToCharArray()) { $secret.AppendChar($character) }
    $result.Status = 'Created'
    $result.RequestId = 'R-{0}' -f $identity
    $result.GeneratedPassword = $secret
    $result
}

function Get-IAMBackendIdentity {
    <#
    .SYNOPSIS
        Contract 1.2: records the call and returns the identity f-<firstname> with the account's HRKey as its key, or the outcome Initialize-FakeBackend set.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [System.Collections.IDictionary]$Account,
        [Parameter()] [AllowEmptyString()] [string]$Role
    )
    $recorded = @{ Account = $Account; Role = $Role }
    if ($PSBoundParameters.ContainsKey('ErrorAction')) { $recorded['ErrorAction'] = [string]$PSBoundParameters['ErrorAction'] }
    Add-FakeBackendCall -Name 'Get-IAMBackendIdentity' -Parameters $recorded

    $outcome = 'Identity'
    $outcomes = $script:Behavior['IdentityOutcome']
    if ($outcomes -and $outcomes.ContainsKey([string]$Account['FirstName'])) { $outcome = $outcomes[[string]$Account['FirstName']] }

    if ($outcome -eq 'Throw') {
        $PSCmdlet.ThrowTerminatingError([System.Management.Automation.ErrorRecord]::new(
                [System.UnauthorizedAccessException]::new('Synthetic identity failure.'),
                'FakeBackendIdentityFailed', [System.Management.Automation.ErrorCategory]::AuthenticationError, $null))
    }
    if ($outcome -eq 'None') {
        $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
                [System.InvalidOperationException]::new('Synthetic: no identity.'), 'FakeBackendNoIdentity',
                [System.Management.Automation.ErrorCategory]::InvalidData, $null))
        return
    }
    $key = if ($Account.Contains('HRKey')) { [string]$Account['HRKey'] } else { $null }
    [PSCustomObject]@{
        PSTypeName = 'IAMENGINE.BackendIdentity'
        Identity   = 'f-{0}' -f ([string]$Account['FirstName']).ToLowerInvariant()
        Key        = $key
    }
}

function Initialize-IAMBackendAccount {
    <#
    .SYNOPSIS
        Contract 1.1: records the call and returns the prepare outcome Initialize-FakeBackend set for the account's FirstName (Staged by default).
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory)] [System.Collections.IDictionary]$Account,
        [Parameter(Mandatory)] [string]$Role
    )
    $recorded = @{
        Account = $Account
        Role    = $Role
        WhatIf  = [bool]$WhatIfPreference
        Confirm = if ($PSBoundParameters.ContainsKey('Confirm')) { [bool]$PSBoundParameters['Confirm'] } else { $null }
    }
    if ($PSBoundParameters.ContainsKey('ErrorAction')) { $recorded['ErrorAction'] = [string]$PSBoundParameters['ErrorAction'] }
    Add-FakeBackendCall -Name 'Initialize-IAMBackendAccount' -Parameters $recorded

    $outcome = 'Staged'
    $outcomes = $script:Behavior['PrepareOutcome']
    if ($outcomes -and $outcomes.ContainsKey([string]$Account['FirstName'])) { $outcome = $outcomes[[string]$Account['FirstName']] }

    if ($outcome -eq 'Throw') {
        $PSCmdlet.ThrowTerminatingError([System.Management.Automation.ErrorRecord]::new(
                [System.UnauthorizedAccessException]::new('Synthetic authentication failure.'),
                'FakeBackendAuthenticationFailed', [System.Management.Automation.ErrorCategory]::AuthenticationError, $null))
    }
    if ($outcome -eq 'None') { return }

    $identity = 'f-{0}' -f ([string]$Account['FirstName']).ToLowerInvariant()
    $result = [PSCustomObject]@{
        PSTypeName        = 'IAMENGINE.BackendResult'
        Backend           = 'Fake'
        Role              = $Role
        Identity          = $identity
        GeneratedPassword = $null
        ResolvedParams    = $Account
        InputRow          = $null
        Status            = $null
        RequestId         = $null
        Error             = $null
        GroupMembership   = $null
    }

    if ($outcome -eq 'AlreadyExists' -or $outcome -eq 'Failed') {
        $result.Status = $outcome
        $result.Error = "${identity}: synthetic $outcome."
        $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
                [System.InvalidOperationException]::new($result.Error), "FakeBackend$outcome",
                [System.Management.Automation.ErrorCategory]::InvalidResult, $identity))
        return $result
    }

    if (-not $PSCmdlet.ShouldProcess($identity, 'Load the prerequisites')) {
        $result.Status = 'WhatIf'
        return $result
    }
    $result.Status = 'Staged'
    $result
}

function Set-IAMBackendAccount {
    <#
    .SYNOPSIS
        Contract: records the call and returns the outcome Initialize-FakeBackend set for the account's FirstName (Updated by default).
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory)] [System.Collections.IDictionary]$Account,
        [Parameter(Mandatory)] [string]$Role
    )
    $recorded = @{
        Account = $Account
        Role    = $Role
        WhatIf  = [bool]$WhatIfPreference
        Confirm = if ($PSBoundParameters.ContainsKey('Confirm')) { [bool]$PSBoundParameters['Confirm'] } else { $null }
    }
    if ($PSBoundParameters.ContainsKey('ErrorAction')) { $recorded['ErrorAction'] = [string]$PSBoundParameters['ErrorAction'] }
    Add-FakeBackendCall -Name 'Set-IAMBackendAccount' -Parameters $recorded

    $outcome = 'Updated'
    $outcomes = $script:Behavior['Outcome']
    if ($outcomes -and $outcomes.ContainsKey([string]$Account['FirstName'])) { $outcome = $outcomes[[string]$Account['FirstName']] }

    if ($outcome -eq 'Throw') {
        $PSCmdlet.ThrowTerminatingError([System.Management.Automation.ErrorRecord]::new(
                [System.UnauthorizedAccessException]::new('Synthetic authentication failure.'),
                'FakeBackendAuthenticationFailed', [System.Management.Automation.ErrorCategory]::AuthenticationError, $null))
    }
    if ($outcome -eq 'None') { return }

    $identity = 'f-{0}' -f ([string]$Account['FirstName']).ToLowerInvariant()
    $result = [PSCustomObject]@{
        PSTypeName        = 'IAMENGINE.BackendResult'
        Backend           = 'Fake'
        Role              = $Role
        Identity          = $identity
        GeneratedPassword = $null
        ResolvedParams    = $Account
        InputRow          = $null
        Status            = $null
        RequestId         = $null
        Error             = $null
        GroupMembership   = $null
    }

    if ($outcome -eq 'NotFound' -or $outcome -eq 'Failed') {
        $result.Status = $outcome
        $result.Error = "${identity}: synthetic $outcome."
        $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
                [System.InvalidOperationException]::new($result.Error), "FakeBackend$outcome",
                [System.Management.Automation.ErrorCategory]::InvalidResult, $identity))
        return $result
    }

    if (-not $PSCmdlet.ShouldProcess($identity, 'Update the account')) {
        $result.Status = 'WhatIf'
        return $result
    }
    $result.Status = 'Updated'
    $result.RequestId = 'U-{0}' -f $identity
    $result
}

function Add-IAMBackendGroupMember {
    <#
    .SYNOPSIS
        Contract: records the call and sorts each group into Added, Pending or Failed as Initialize-FakeBackend set.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory)] [AllowNull()] [System.Collections.IDictionary]$Account,
        [Parameter(Mandatory)] [string]$Role,
        [Parameter(Mandatory)] [string]$Identity,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [AllowNull()] [string[]]$Group
    )
    $recorded = @{
        Account  = $Account
        Role     = $Role
        Identity = $Identity
        Group    = @($Group)
        WhatIf   = [bool]$WhatIfPreference
    }
    if ($PSBoundParameters.ContainsKey('ErrorAction')) { $recorded['ErrorAction'] = [string]$PSBoundParameters['ErrorAction'] }
    Add-FakeBackendCall -Name 'Add-IAMBackendGroupMember' -Parameters $recorded

    $outcomes = $script:Behavior['GroupOutcome']
    $added = [System.Collections.Generic.List[string]]::new()
    $pending = [System.Collections.Generic.List[string]]::new()
    $failed = [System.Collections.Generic.List[string]]::new()
    $errors = [System.Collections.Generic.List[string]]::new()
    foreach ($name in @($Group)) {
        $outcome = 'Added'
        if ($outcomes -and $outcomes.ContainsKey($name)) { $outcome = $outcomes[$name] }
        if (-not $PSCmdlet.ShouldProcess($name, "Add member $Identity")) { continue }
        switch ($outcome) {
            'Throw' {
                $PSCmdlet.ThrowTerminatingError([System.Management.Automation.ErrorRecord]::new(
                        [System.UnauthorizedAccessException]::new('Synthetic authentication failure.'),
                        'FakeBackendAuthenticationFailed', [System.Management.Automation.ErrorCategory]::AuthenticationError, $null))
            }
            'Pending' { $pending.Add($name) }
            'Failed' {
                $failed.Add($name)
                $errors.Add("${Identity}: group $name failed: synthetic.")
                $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
                        [System.InvalidOperationException]::new("${Identity}: group $name failed: synthetic."), 'FakeBackendGroupFailed',
                        [System.Management.Automation.ErrorCategory]::InvalidResult, $name))
            }
            default { $added.Add($name) }
        }
    }
    [PSCustomObject]@{
        PSTypeName = 'IAMENGINE.BackendGroupMembership'
        Behavior   = 'add'
        Resolved   = [string[]]@($Group)
        Added      = [string[]]$added.ToArray()
        Pending    = [string[]]$pending.ToArray()
        Failed     = [string[]]$failed.ToArray()
        Errors     = [string[]]$errors.ToArray()
        RequestIds = @{}
    }
}

Export-ModuleMember -Function 'Get-IAMBackendInfo', 'Test-IAMBackendConfiguration', 'Connect-IAMBackend', 'Disconnect-IAMBackend',
    'New-IAMBackendAccount', 'Set-IAMBackendAccount', 'Add-IAMBackendGroupMember', 'Initialize-IAMBackendAccount', 'Get-IAMBackendIdentity',
    'Initialize-FakeBackend', 'Get-FakeBackendCall'

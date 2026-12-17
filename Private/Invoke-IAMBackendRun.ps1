function Invoke-IAMBackendRun {
    <#
    .SYNOPSIS
        Runs a backend plugin over a CSV file: the shared engine of New-CustomBackendUser and Set-CustomBackendUser.
    .DESCRIPTION
        Steps:
          1. Reads the JSON config and selects the backend (the only one in 'Backends', or -Backend).
          2. Resolves the profiles that have a block for the backend (Resolve-IAMConfigProfiles).
          3. Loads the plugin (Import-IAMBackendPlugin) with the capability the operation needs,
             and checks that it exports the operation's contract function.
          4. Has the plugin check its configuration and reads the CSV. Resolves the value rules of
             the enabled parameters of every row and role (nothing is sent yet).
          5. Batch pre-flight (contract 1.2, capability Identity): Get-IAMBackendIdentity for every
             resolved row and role, then Find-IAMIdentityCollision. Rows on different CSV lines with
             the same identity and different or missing HR keys are namesakes: each gets an
             IdentityCollision error, counts as Failed and is never sent. Runs under -WhatIf too. A
             plugin without the capability gets a warning and no pre-flight. Then connects once.
          6. For each row and role, in file order: reports a role or rule error, or a collision, or
             calls the operation's contract function, sets InputRow, logs the outcome
             and writes the result. New only: for a Created account whose profile enables
             GroupMember, resolves the Membership rules and calls Add-IAMBackendGroupMember
             (capability GroupMember); its result becomes the account's GroupMembership. A preview
             only logs the groups it would add. Without the capability, or for Set, a profile
             with GroupMember enabled gets a warning and its groups are skipped.
          7. Disconnects the plugin and logs a summary. A plugin error that stops the run is
             rethrown after disconnecting.

        Operations:
          New - New-IAMBackendAccount, capability NewAccount, statuses Created / AlreadyExists.
          Set - Set-IAMBackendAccount, capability SetAccount, statuses Updated / NotFound.
        Both also have Failed and WhatIf, and two statuses that are not failures: Conflict (the
        identity already belongs to someone else; logged as an error, counted apart) and Deferred
        (cannot be created yet, a later run will; logged as a warning, counted apart). No group is
        added for them.

        Stages of New (contract 1.1, capability PrepareAccount; -Stage):
          All      - New-IAMBackendAccount: the single run (default).
          Prepare  - Initialize-IAMBackendAccount: loads what the account needs, status Staged;
                     never adds groups.
          Complete - New-IAMBackendAccount -Prepared: creates the accounts whose prerequisites
                     are ready; the others are Deferred. Needs NewAccount and PrepareAccount.
        The summary always lists the success, skipped, Failed and WhatIf counts, then Conflict and
        Deferred when there are any; with deferred accounts, a last warning says to run the
        Complete stage again later.

        Errors are raised through -Cmdlet, so their IDs carry the public cmdlet's name
        (for example BackendNotDefined,New-CustomBackendUser).
    .PARAMETER Operation
        New or Set.
    .PARAMETER Stage
        For New only: All (default), Prepare or Complete. Set accepts All only.
    .PARAMETER Cmdlet
        The public cmdlet's $PSCmdlet: errors are written and thrown through it.
    .PARAMETER ConfigPath
        Path to the JSON configuration file.
    .PARAMETER CsvPath
        Path to the CSV file.
    .PARAMETER CsvDelimiter
        Column delimiter of the CSV file.
    .PARAMETER Backend
        The backend to use, or empty when the config declares exactly one.
    .PARAMETER PluginCallParameters
        Common parameters passed to every account call of the plugin (WhatIf, and Confirm and
        ErrorAction when the caller gave them): preference variables do not cross module scopes.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('New', 'Set')]
        [string]$Operation,

        [Parameter()]
        [ValidateSet('All', 'Prepare', 'Complete')]
        [string]$Stage = 'All',

        [Parameter(Mandatory)]
        [System.Management.Automation.PSCmdlet]$Cmdlet,

        [Parameter(Mandatory)]
        [string]$ConfigPath,

        [Parameter(Mandatory)]
        [string]$CsvPath,

        [Parameter()]
        [string]$CsvDelimiter = ';',

        [Parameter()]
        [AllowEmptyString()]
        [string]$Backend,

        [Parameter(Mandatory)]
        [hashtable]$PluginCallParameters
    )

    $operations = @{
        'New-All'      = @{ Capability = @('NewAccount'); Command = 'New-IAMBackendAccount'; Arguments = @{}; Success = 'Created'; Skipped = 'AlreadyExists'; Verb = 'create'; SkippedText = 'already exists' }
        'New-Prepare'  = @{ Capability = @('PrepareAccount'); Command = 'Initialize-IAMBackendAccount'; Arguments = @{}; Success = 'Staged'; Skipped = 'AlreadyExists'; Verb = 'prepare'; SkippedText = 'already exists' }
        'New-Complete' = @{ Capability = @('NewAccount', 'PrepareAccount'); Command = 'New-IAMBackendAccount'; Arguments = @{ Prepared = $true }; Success = 'Created'; Skipped = 'AlreadyExists'; Verb = 'create'; SkippedText = 'already exists' }
        'Set-All'      = @{ Capability = @('SetAccount'); Command = 'Set-IAMBackendAccount'; Arguments = @{}; Success = 'Updated'; Skipped = 'NotFound'; Verb = 'update'; SkippedText = 'was not found' }
    }
    $cmdletName = $Cmdlet.MyInvocation.MyCommand.Name
    if ($Operation -eq 'Set' -and $Stage -ne 'All') {
        $Cmdlet.ThrowTerminatingError(
            [System.Management.Automation.ErrorRecord]::new(
                [System.ArgumentException]::new("Stage '$Stage' applies to account creation only."),
                'InvalidStage', [System.Management.Automation.ErrorCategory]::InvalidArgument, $Stage
            )
        )
    }
    $op = $operations["$Operation-$Stage"]

    try {
        $config = Get-Content -Path $ConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
    } catch {
        $Cmdlet.ThrowTerminatingError(
            [System.Management.Automation.ErrorRecord]::new(
                [System.IO.InvalidDataException]::new("Failed to parse config file '$ConfigPath': $_"),
                'InvalidConfig', [System.Management.Automation.ErrorCategory]::InvalidData, $ConfigPath
            )
        )
    }

    $LogConfig = $config.Logging

    # --- Backend selection -----------------------------------------------------------------
    $backendProperties = @()
    if ($config.PSObject.Properties['Backends'] -and $config.Backends -is [PSCustomObject]) {
        $backendProperties = @($config.Backends.PSObject.Properties)
    }
    $backendProperty = $null
    if ([string]::IsNullOrWhiteSpace($Backend)) {
        if ($backendProperties.Count -eq 1) { $backendProperty = $backendProperties[0] }
    } else {
        $backendProperty = $backendProperties | Where-Object { $_.Name -eq $Backend } | Select-Object -First 1
    }
    if ($null -eq $backendProperty) {
        $declared = if ($backendProperties.Count -gt 0) { ($backendProperties | ForEach-Object { $_.Name }) -join ', ' } else { 'none' }
        $message = if ([string]::IsNullOrWhiteSpace($Backend)) {
            "Config file '$ConfigPath' must declare exactly one backend in 'Backends', or -Backend must name one (declared: $declared)."
        } else {
            "Backend '$Backend' is not declared in the 'Backends' section of '$ConfigPath' (declared: $declared)."
        }
        Write-IAMLog -Level Error -Message $message -LogConfig $LogConfig
        $Cmdlet.ThrowTerminatingError(
            [System.Management.Automation.ErrorRecord]::new(
                [System.InvalidOperationException]::new($message),
                'BackendNotDefined', [System.Management.Automation.ErrorCategory]::InvalidData, $ConfigPath
            )
        )
    }
    $backendName   = $backendProperty.Name
    $backendConfig = $backendProperty.Value

    # --- Profiles ---------------------------------------------------------------------------
    try {
        $profiles = Resolve-IAMConfigProfiles -Config $config -ConfigPath $ConfigPath -SectionName $backendName
    } catch {
        Write-IAMLog -Level Error -Message "Failed to resolve config profiles from '$ConfigPath': $_" -LogConfig $LogConfig
        $Cmdlet.ThrowTerminatingError(
            [System.Management.Automation.ErrorRecord]::new(
                [System.InvalidOperationException]::new("$_"),
                'MissingConfigSection', [System.Management.Automation.ErrorCategory]::InvalidData, $ConfigPath
            )
        )
    }
    $profileBlocks = [System.Collections.Hashtable]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($role in $profiles.Keys) {
        $profileBlocks[$role] = $profiles[$role].$backendName
    }

    # --- Plugin -----------------------------------------------------------------------------
    try {
        $plugin = Import-IAMBackendPlugin -BackendName $backendName -BackendConfig $backendConfig -RequiredCapability $op.Capability
        if (-not $plugin.Module.ExportedCommands.ContainsKey($op.Command)) {
            throw [System.InvalidOperationException]::new(
                "Plugin '$($plugin.Module.Name)' reports the '$($op.Capability -join ', ')' capability but does not export $($op.Command)."
            )
        }
        foreach ($argumentName in $op.Arguments.Keys) {
            if (-not $plugin.Module.ExportedCommands[$op.Command].Parameters.ContainsKey($argumentName)) {
                throw [System.InvalidOperationException]::new(
                    "Plugin '$($plugin.Module.Name)' reports the 'PrepareAccount' capability but its $($op.Command) has no -$argumentName parameter (contract 1.1)."
                )
            }
        }
    } catch {
        Write-IAMLog -Level Error -Message "Backend '$backendName': $($_.Exception.Message)" -LogConfig $LogConfig
        $Cmdlet.ThrowTerminatingError(
            [System.Management.Automation.ErrorRecord]::new(
                [System.InvalidOperationException]::new("Backend '$backendName': $($_.Exception.Message)", $_.Exception),
                'BackendPluginRejected', [System.Management.Automation.ErrorCategory]::InvalidOperation, $backendName
            )
        )
    }
    $pluginCommands = $plugin.Module.ExportedCommands
    $pluginLabel = "$($plugin.Module.Name) $($plugin.Module.Version)"

    try {
        $null = & $pluginCommands['Test-IAMBackendConfiguration'] -BackendConfiguration $backendConfig -ProfileConfiguration $profileBlocks
    } catch {
        Write-IAMLog -Level Error -Message "Backend '$backendName' configuration in '$ConfigPath': $($_.Exception.Message)" -LogConfig $LogConfig
        $Cmdlet.ThrowTerminatingError(
            [System.Management.Automation.ErrorRecord]::new(
                [System.IO.InvalidDataException]::new("Backend '$backendName' configuration in '$ConfigPath': $($_.Exception.Message)", $_.Exception),
                'BackendInvalidConfiguration', [System.Management.Automation.ErrorCategory]::InvalidData, $ConfigPath
            )
        )
    }

    # Groups are added only after a creation, by a plugin with the GroupMember capability. Say so instead of
    # silently skipping a profile's GroupMember section.
    # The Prepare stage adds no group: the Complete stage adds them to the accounts it creates.
    $groupsCapable = $Operation -eq 'New' -and @($plugin.Info.Capabilities) -contains 'GroupMember' -and
        $pluginCommands.ContainsKey('Add-IAMBackendGroupMember')
    $groupsSupported = $groupsCapable -and $Stage -ne 'Prepare'
    foreach ($role in @($profileBlocks.Keys | Sort-Object)) {
        $block = $profileBlocks[$role]
        if ($block.PSObject.Properties['GroupMember'] -and $block.GroupMember.Enabled -eq $true -and -not $groupsCapable) {
            $message = if ($Operation -eq 'Set') {
                "Profile '$role': GroupMember is enabled, but $cmdletName does not handle groups: groups are added only when an account is created; groups are skipped."
            } else {
                "Profile '$role': GroupMember is enabled, but plugin $pluginLabel does not provide the GroupMember capability; groups are skipped."
            }
            Write-Warning $message
            Write-IAMLog -Level Warning -Message $message -LogConfig $LogConfig
        }
    }

    # Resolves the group names of a profile for a CSV row: empty names are skipped, rule errors are collected.
    $resolveGroups = {
        param($GroupConfig, [hashtable]$Row)
        $names  = [System.Collections.Generic.List[string]]::new()
        $errors = [System.Collections.Generic.List[string]]::new()
        foreach ($mDef in @($GroupConfig.Membership)) {
            try {
                $gn = Invoke-IAMValueRule -Rule $mDef.ValueRule -CsvRow $Row
                if ($null -ne $gn -and ($gn -isnot [string] -or $gn -ne '')) { $names.Add([string]$gn) }
            } catch {
                $errors.Add("ValueRule: $_")
            }
        }
        @{ Names = $names.ToArray(); Errors = $errors.ToArray() }
    }

    try {
        # @(): one row is a single object, whose .Count is empty on Windows PowerShell 5.1.
        $users = @(Import-Csv -Path $CsvPath -Delimiter $CsvDelimiter -Encoding UTF8)
    } catch {
        Write-IAMLog -Level Error -Message "Failed to read CSV file '$CsvPath': $_" -LogConfig $LogConfig
        $Cmdlet.ThrowTerminatingError(
            [System.Management.Automation.ErrorRecord]::new(
                [System.IO.IOException]::new("Failed to read CSV file '$CsvPath': $_"),
                'CsvReadError', [System.Management.Automation.ErrorCategory]::ReadError, $CsvPath
            )
        )
    }

    # --- Rows -------------------------------------------------------------------------------
    # Every row and role is resolved first (value rules only: nothing is sent), so that the batch pre-flight
    # sees the whole file before the first write. Errors are reported later, in row order, by the main loop.
    $items = [System.Collections.Generic.List[object]]::new()
    $csvLine = 1
    foreach ($user in $users) {
        $csvLine++
        $csvRow = @{}
        $user.PSObject.Properties | ForEach-Object { $csvRow[$_.Name] = $_.Value }

        $rolesRaw = $csvRow['Roles']
        if ([string]::IsNullOrWhiteSpace($rolesRaw)) {
            $roles = @('Default')
        } else {
            $roles = @($rolesRaw -split '\s*,\s*' | Where-Object { $_ -ne '' })
        }

        foreach ($role in $roles) {
            $item = [PSCustomObject]@{
                Line = $csvLine; User = $user; CsvRow = $csvRow; Role = $role
                Defined = $profileBlocks.ContainsKey($role); Resolved = @{}; RuleErrors = @()
            }
            if ($item.Defined) {
                # Value rules of the enabled parameters. Empty values are not passed to the plugin.
                $ruleErrors = [System.Collections.Generic.List[string]]::new()
                foreach ($paramDef in $profileBlocks[$role].Parameters.PSObject.Properties) {
                    if (-not $paramDef.Value.Enabled) { continue }
                    try {
                        $value = Invoke-IAMValueRule -Rule $paramDef.Value.ValueRule -CsvRow $csvRow
                        if ($null -ne $value -and ($value -isnot [string] -or $value -ne '')) {
                            $item.Resolved[$paramDef.Name] = $value
                        }
                    } catch {
                        $ruleErrors.Add("Parameter '$($paramDef.Name)': $_")
                    }
                }
                $item.RuleErrors = $ruleErrors.ToArray()
            }
            $items.Add($item)
        }
    }

    # --- Batch pre-flight (contract 1.2, capability Identity) ---------------------------------
    # Before the connection and the first write, and under -WhatIf too: rows on different CSV lines that the
    # plugin maps to the same identity with different or missing HR keys are namesakes, and none of them is sent.
    $collisions = @{}
    $identityCapable = @($plugin.Info.Capabilities) -contains 'Identity' -and $pluginCommands.ContainsKey('Get-IAMBackendIdentity')
    if ($identityCapable) {
        $entries = [System.Collections.Generic.List[object]]::new()
        foreach ($item in $items) {
            if (-not $item.Defined -or $item.RuleErrors.Count -gt 0) { continue }
            try {
                # The plugin's own error for a row is reported again by the account call: not here.
                $identity = & $pluginCommands['Get-IAMBackendIdentity'] -Account $item.Resolved -Role $item.Role -ErrorAction SilentlyContinue
            } catch {
                $abortMsg = "Backend '$backendName' stopped the pre-flight (Role: $($item.Role), CSV line $($item.Line)): $($_.Exception.Message)"
                Write-IAMLog -Level Error -Message $abortMsg -LogConfig $LogConfig
                $Cmdlet.ThrowTerminatingError($_)
            }
            $identity = @($identity) | Select-Object -First 1
            if ($null -ne $identity -and $identity.PSObject.Properties['Identity']) {
                $key = if ($identity.PSObject.Properties['Key']) { $identity.Key } else { $null }
                $entries.Add([PSCustomObject]@{ Line = $item.Line; Role = $item.Role; Identity = $identity.Identity; Key = $key })
            }
        }
        $collisions = Find-IAMIdentityCollision -Entry $entries.ToArray() -Label "$backendName identity"
    } else {
        $message = "Plugin $pluginLabel does not provide the Identity capability (contract 1.2): no batch pre-flight, rows that resolve to the same $backendName identity are not detected before the run."
        Write-Warning $message
        Write-IAMLog -Level Warning -Message $message -LogConfig $LogConfig
    }

    # Disconnects the plugin without letting a disconnect error hide the original problem.
    $disconnectPlugin = {
        try {
            & $pluginCommands['Disconnect-IAMBackend'] -ErrorAction Continue
        } catch {
            Write-IAMLog -Level Warning -Message "Backend '$backendName': disconnect failed: $($_.Exception.Message)" -LogConfig $LogConfig
        }
    }

    try {
        $connection = & $pluginCommands['Connect-IAMBackend'] -BackendConfiguration $backendConfig
    } catch {
        Write-IAMLog -Level Error -Message "Backend '$backendName': connection failed: $($_.Exception.Message)" -LogConfig $LogConfig
        $Cmdlet.ThrowTerminatingError($_)
    }
    Write-Verbose "Connected to backend '$backendName' through $pluginLabel."
    if ($null -ne $connection) { Write-Verbose ($connection | Out-String) }

    # Conflict and Deferred are listed only when they occur, so the summary of a run without them is unchanged.
    $counts = [ordered]@{}
    foreach ($name in $op.Success, $op.Skipped, 'Failed', 'WhatIf', 'Conflict', 'Deferred') { $counts[$name] = 0 }
    $summary = {
        ($counts.GetEnumerator() | Where-Object { @('Conflict', 'Deferred') -notcontains $_.Key -or $_.Value -gt 0 } |
            ForEach-Object { '{0}={1}' -f $_.Key, $_.Value }) -join ', '
    }
    $stageText = if ($Stage -ne 'All') { ", stage=$Stage" } else { '' }

    Write-Verbose "Config loaded from '$ConfigPath' ($($profiles.Count) profile(s)). Processing $($users.Count) user(s) from '$CsvPath'."
    Write-IAMLog -Level Information -Message "$cmdletName started: backend='$backendName' ($pluginLabel)$stageText, config='$ConfigPath' ($($profiles.Count) profile(s)), csv='$CsvPath' ($($users.Count) user(s))." -LogConfig $LogConfig

    foreach ($item in $items) {
        $user   = $item.User
        $csvRow = $item.CsvRow
        $role   = $item.Role
        if (-not $item.Defined) {
            Write-IAMLog -Level Warning -Message "Role '$role' is not defined for backend '$backendName' in config file '$ConfigPath'; row skipped." -LogConfig $LogConfig
            $Cmdlet.WriteError(
                [System.Management.Automation.ErrorRecord]::new(
                    [System.InvalidOperationException]::new("Role '$role' is not defined for backend '$backendName' in config file '$ConfigPath'."),
                    'RoleNotFoundInConfig', [System.Management.Automation.ErrorCategory]::ObjectNotFound, $role
                )
            )
            continue
        }

        $block      = $profileBlocks[$role]
        $resolved   = $item.Resolved
        $ruleErrors = $item.RuleErrors
        if ($ruleErrors.Count -gt 0) {
            $errorMsg = "Failed to resolve parameters for user '$($csvRow['Prenom']) $($csvRow['Nom'])' (Backend: $backendName, Role: $role):`n" +
                        ($ruleErrors -join "`n")
            $counts['Failed']++
            Write-IAMLog -Level Error -Message $errorMsg -LogConfig $LogConfig
            $Cmdlet.WriteError(
                [System.Management.Automation.ErrorRecord]::new(
                    [System.InvalidOperationException]::new($errorMsg),
                    'ValueRuleResolutionFailed', [System.Management.Automation.ErrorCategory]::InvalidResult, $csvRow
                )
            )
            continue
        }

        if ($collisions.ContainsKey("$($item.Line)|$role")) {
            $collisionMsg = $collisions["$($item.Line)|$role"]
            $counts['Failed']++
            Write-IAMLog -Level Error -Message $collisionMsg -LogConfig $LogConfig
            $Cmdlet.WriteError(
                [System.Management.Automation.ErrorRecord]::new(
                    [System.InvalidOperationException]::new($collisionMsg),
                    'IdentityCollision', [System.Management.Automation.ErrorCategory]::InvalidData, $role
                )
            )
            continue
        }

        # The plugin writes its own per-account errors; an error it throws stops the run.
        try {
            $stageArguments = $op.Arguments
            $result = & $pluginCommands[$op.Command] -Account $resolved -Role $role @stageArguments @PluginCallParameters
        } catch {
            $abortMsg = "Backend '$backendName' stopped the run (Role: $role, user '$($csvRow['Prenom']) $($csvRow['Nom'])'): $($_.Exception.Message)"
            Write-IAMLog -Level Error -Message $abortMsg -LogConfig $LogConfig
            & $disconnectPlugin
            Write-IAMLog -Level Information -Message "$cmdletName aborted: $(& $summary)." -LogConfig $LogConfig
            $Cmdlet.ThrowTerminatingError($_)
        }

        $result = @($result) | Select-Object -First 1
        if ($null -eq $result) {
            $noResultMsg = "Backend '$backendName' returned no result for user '$($csvRow['Prenom']) $($csvRow['Nom'])' (Role: $role)."
            $counts['Failed']++
            Write-IAMLog -Level Error -Message $noResultMsg -LogConfig $LogConfig
            $Cmdlet.WriteError(
                [System.Management.Automation.ErrorRecord]::new(
                    [System.InvalidOperationException]::new($noResultMsg),
                    'BackendNoResult', [System.Management.Automation.ErrorCategory]::InvalidResult, $csvRow
                )
            )
            continue
        }

        if ($result.PSObject.Properties['InputRow']) {
            $result.InputRow = $user
        } else {
            $result | Add-Member -NotePropertyName 'InputRow' -NotePropertyValue $user
        }

        # Logged from the result only: never the password, never the resolved values.
        $status   = [string]$result.Status
        $identity = [string]$result.Identity
        $request  = if ($result.PSObject.Properties['RequestId'] -and $null -ne $result.RequestId) { ", request $($result.RequestId)" } else { '' }
        if ($status -eq $op.Success) {
            $counts[$op.Success]++
            Write-IAMLog -Level Information -Message "$($op.Success) $backendName account '$identity' (Role: $role$request)." -LogConfig $LogConfig
        } elseif ($status -eq $op.Skipped) {
            $counts[$op.Skipped]++
            Write-IAMLog -Level Warning -Message "$backendName account '$identity' $($op.SkippedText) (Role: $role): $($result.Error)" -LogConfig $LogConfig
        } elseif ($status -eq 'WhatIf') {
            $counts['WhatIf']++
            Write-IAMLog -Level Information -Message "WhatIf: would $($op.Verb) $backendName account '$identity' (Role: $role)." -LogConfig $LogConfig
        } elseif ($status -eq 'Deferred') {
            $counts['Deferred']++
            Write-IAMLog -Level Warning -Message "$backendName account '$identity' deferred (Role: $role): $($result.Error)" -LogConfig $LogConfig
        } elseif ($status -eq 'Conflict') {
            $counts['Conflict']++
            Write-IAMLog -Level Error -Message "$backendName account '$identity' conflicts with an existing account (Role: $role): $($result.Error)" -LogConfig $LogConfig
        } else {
            $counts['Failed']++
            Write-IAMLog -Level Error -Message "$backendName account '$identity' failed (Role: $role, Status: $status$request): $($result.Error)" -LogConfig $LogConfig
        }

        # Groups: only for an account just created (or previewed), when the plugin supports them.
        $groupConfig = if ($block.PSObject.Properties['GroupMember']) { $block.GroupMember } else { $null }
        if ($groupsSupported -and $null -ne $groupConfig -and $groupConfig.Enabled -eq $true -and
            ($status -eq $op.Success -or $status -eq 'WhatIf')) {
            $groups = & $resolveGroups $groupConfig $csvRow
            foreach ($ruleError in $groups.Errors) {
                Write-IAMLog -Level Error -Message "$backendName account '$identity': group $ruleError (Role: $role)" -LogConfig $LogConfig
            }

            if ($status -eq 'WhatIf') {
                Write-IAMLog -Level Information -Message "WhatIf: would add $backendName account '$identity' to groups: $($groups.Names -join ', ') (Role: $role)." -LogConfig $LogConfig
            } elseif ($groups.Names.Count -gt 0 -or $groups.Errors.Count -gt 0) {
                $membership = $null
                if ($groups.Names.Count -gt 0) {
                    try {
                        $membership = & $pluginCommands['Add-IAMBackendGroupMember'] -Account $resolved -Role $role -Identity $identity `
                            -Group $groups.Names @PluginCallParameters
                    } catch {
                        $abortMsg = "Backend '$backendName' stopped the run while adding groups (Role: $role, account '$identity'): $($_.Exception.Message)"
                        Write-IAMLog -Level Error -Message $abortMsg -LogConfig $LogConfig
                        & $disconnectPlugin
                        Write-IAMLog -Level Information -Message "$cmdletName aborted: $(& $summary)." -LogConfig $LogConfig
                        $Cmdlet.ThrowTerminatingError($_)
                    }
                    $membership = @($membership) | Select-Object -First 1
                }
                if ($null -eq $membership) {
                    $membership = [PSCustomObject]@{
                        Behavior = 'add'; Resolved = $groups.Names; Added = @(); Pending = @(); Failed = @(); Errors = @(); RequestIds = @{}
                    }
                }
                if ($groups.Errors.Count -gt 0) {
                    $membership.Errors = @(@($membership.Errors) + $groups.Errors)
                }

                if ($result.PSObject.Properties['GroupMembership']) {
                    $result.GroupMembership = $membership
                } else {
                    $result | Add-Member -NotePropertyName 'GroupMembership' -NotePropertyValue $membership
                }

                if (@($membership.Added).Count -gt 0) {
                    Write-IAMLog -Level Information -Message "Added $backendName account '$identity' to groups: $(@($membership.Added) -join ', ') (Role: $role)." -LogConfig $LogConfig
                }
                if ($membership.PSObject.Properties['Pending'] -and @($membership.Pending).Count -gt 0) {
                    Write-IAMLog -Level Warning -Message "$backendName account '$identity': membership pending approval for groups: $(@($membership.Pending) -join ', ') (Role: $role)." -LogConfig $LogConfig
                }
                if (@($membership.Failed).Count -gt 0) {
                    Write-IAMLog -Level Error -Message "$backendName account '$identity' could not be added to groups: $(@($membership.Failed) -join ', ') (Role: $role): $(@($membership.Errors) -join ' | ')" -LogConfig $LogConfig
                }
            }
        }

        Write-Output $result
    }

    & $disconnectPlugin
    Write-IAMLog -Level Information -Message "$cmdletName completed (backend '$backendName'$stageText): $(& $summary)." -LogConfig $LogConfig
    if ($counts['Deferred'] -gt 0) {
        $deferredMessage = "$($counts['Deferred']) $backendName account(s) deferred: their prerequisites are not ready yet. Run $cmdletName -Stage Complete again later (see each account's message)."
        Write-Warning $deferredMessage
        Write-IAMLog -Level Warning -Message $deferredMessage -LogConfig $LogConfig
    }
}

function New-CustomBackendUser {
    <#
    .SYNOPSIS
        Creates accounts through a backend plugin module from a CSV file and a JSON configuration file.
    .DESCRIPTION
        Same inputs as New-CustomADUser, for backends implemented by a separate plugin module.
        IAMENGINE keeps the CSV reading, the profiles and roles, the value rules and the
        logging; the plugin turns each account's resolved values into backend calls and returns
        one result per account.

        The JSON configuration declares the plugin in a top-level 'Backends' section, and each
        profile has a block named after the backend:

            {
              "Logging":  { ... },
              "Backends": { "Sample": { "Module": "IAMENGINE.Sample", ...plugin settings } },
              "Default":  { "Sample": { "Parameters": { "FirstName": { "Enabled": true, "ValueRule": { ... } } } } }
            }

        The simple format (the backend block at the root) is also accepted, as the 'Default'
        profile.

        Run (shared with Set-CustomBackendUser, private Invoke-IAMBackendRun):
          1. Loads the plugin named in Backends.<backend>.Module and checks its contract version
             and its NewAccount capability.
          2. Calls the plugin's Test-IAMBackendConfiguration once, with the Backends block and
             every profile's backend block.
          3. Calls Connect-IAMBackend once (a backend may prompt here, for example for a
             smart-card PIN).
          4. For each CSV row and each of its roles (optional 'Roles' column, 'Default'
             otherwise): resolves the value rules of the profile's enabled parameters, then
             calls New-IAMBackendAccount with those values. The result gets the CSV row as
             InputRow and is logged and returned. Statuses: Created, AlreadyExists, Failed,
             WhatIf, and two that are not failures: Conflict (the identity already belongs to
             someone else) and Deferred (the account cannot be created yet; see -Stage).
          5. Calls Disconnect-IAMBackend and logs a summary.

        Simulation: -WhatIf and -Confirm are passed to the plugin, which decides what a preview
        may read (for example: look the account up and check the values, write nothing).
        -ErrorAction is passed too when given: preference variables do not cross into the
        plugin module, so -ErrorAction SilentlyContinue silences the plugin's per-account errors,
        and -ErrorAction Stop stops the run (disconnected) at the first account the plugin
        refuses, as with New-CustomADUser.

        Errors: a problem with one account (a value rule that fails, an account the plugin
        refuses) is a non-terminating error and a 'Failed' result, and the run goes on. A
        configuration, plugin or connection problem, or a plugin error that stops the run (for
        example an authentication failure), is terminating: the plugin is disconnected first.

        Groups: for each Created account whose profile enables GroupMember, resolves the
        Membership value rules (empty names are skipped) and calls the plugin's
        Add-IAMBackendGroupMember (capability GroupMember). Its result becomes the account's
        GroupMembership (Behavior, Resolved, Added, Pending, Failed, Errors, RequestIds); the
        account stays Created whatever happens to its groups. No group is added to an account
        that already exists or failed, nor under -WhatIf (the preview logs the groups it would
        add). A plugin without the GroupMember capability: the profile gets a warning and its
        groups are skipped.

        Stages (-Stage, plugin contract 1.1, capability PrepareAccount): some backends need a
        prerequisite loaded some time before the account can be created (for example an HR
        record that the backend replicates on a schedule). Creation can then run in two passes
        over the same CSV:
          Prepare  - calls Initialize-IAMBackendAccount: loads the prerequisites; status Staged
                     (or AlreadyExists, Conflict, Failed, WhatIf). No group is added.
          Complete - calls New-IAMBackendAccount -Prepared: creates the accounts whose
                     prerequisites are ready (Created, then their groups); the others are
                     Deferred. Run it again later until none is deferred: it never writes the
                     prerequisites again.
          All      - the default: one call of New-IAMBackendAccount per account, as before; a
                     plugin may still return Deferred.
        Prepare and Complete need a plugin with the PrepareAccount capability; otherwise the run
        stops before any call. The summary counts Conflict and Deferred when there are any, and
        a final warning says when deferred accounts need another Complete run.
    .PARAMETER ConfigPath
        Path to the JSON configuration file.
    .PARAMETER CsvPath
        Path to the CSV file containing user data.
    .PARAMETER CsvDelimiter
        Column delimiter used in the CSV file. Defaults to ';'.
    .PARAMETER Backend
        The backend to use: a key of the 'Backends' section, matched case-insensitively.
        Optional when the configuration declares exactly one backend.
    .PARAMETER Stage
        All (default), Prepare or Complete: see "Stages" above.
    .EXAMPLE
        New-CustomBackendUser -ConfigPath .\config-backend.json -CsvPath .\users.csv -WhatIf

        Previews the accounts: nothing is created.
    .EXAMPLE
        $results = New-CustomBackendUser -ConfigPath .\config-backend.json -CsvPath .\users.csv
        $results | Group-Object Status | Select-Object Name, Count

        Creates the accounts and counts the outcomes.
    .EXAMPLE
        New-CustomBackendUser -ConfigPath .\config.json -CsvPath .\users.csv -Backend Sample

        Uses the Sample backend of a configuration that declares several backends.
    .EXAMPLE
        New-CustomBackendUser -ConfigPath .\config.json -CsvPath .\hires.csv -Stage Prepare
        New-CustomBackendUser -ConfigPath .\config.json -CsvPath .\hires.csv -Stage Complete

        Loads the prerequisites, then (later) creates the accounts that are ready; repeat the
        second command until no account is deferred.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '',
        Justification = 'ShouldProcess is delegated to the backend plugin, which receives -WhatIf and -Confirm explicitly.')]
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(Mandatory)]
        [ValidateScript({ Test-Path $_ -PathType Leaf })]
        [string]$ConfigPath,

        [Parameter(Mandatory)]
        [ValidateScript({ Test-Path $_ -PathType Leaf })]
        [string]$CsvPath,

        [Parameter()]
        [string]$CsvDelimiter = ';',

        [Parameter()]
        [string]$Backend,

        [Parameter()]
        [ValidateSet('All', 'Prepare', 'Complete')]
        [string]$Stage = 'All'
    )

    # The plugin receives the preview decision and the error action explicitly: preference
    # variables do not cross module scopes.
    $pluginCallParameters = @{ WhatIf = [bool]$WhatIfPreference }
    if ($PSBoundParameters.ContainsKey('Confirm')) { $pluginCallParameters['Confirm'] = [bool]$PSBoundParameters['Confirm'] }
    if ($PSBoundParameters.ContainsKey('ErrorAction')) { $pluginCallParameters['ErrorAction'] = $PSBoundParameters['ErrorAction'] }

    Invoke-IAMBackendRun -Operation 'New' -Stage $Stage -Cmdlet $PSCmdlet -ConfigPath $ConfigPath -CsvPath $CsvPath `
        -CsvDelimiter $CsvDelimiter -Backend $Backend -PluginCallParameters $pluginCallParameters
}

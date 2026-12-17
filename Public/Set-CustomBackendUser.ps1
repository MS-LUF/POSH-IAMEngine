function Set-CustomBackendUser {
    <#
    .SYNOPSIS
        Updates existing accounts through a backend plugin module from a CSV file and a JSON configuration file.
    .DESCRIPTION
        The update twin of New-CustomBackendUser: same inputs, same configuration (the 'Backends'
        section and one block per profile, named after the backend), same run (private
        Invoke-IAMBackendRun), but each account goes to the plugin's Set-IAMBackendAccount, and
        the plugin must provide the SetAccount capability.

        Run:
          1. Loads the plugin named in Backends.<backend>.Module and checks its contract version
             and its SetAccount capability.
          2. Calls the plugin's Test-IAMBackendConfiguration once.
          3. Calls Connect-IAMBackend once.
          4. For each CSV row and each of its roles: resolves the value rules of the profile's
             enabled parameters, then calls Set-IAMBackendAccount with those values. The result
             gets the CSV row as InputRow and is logged and returned. Statuses: Updated,
             NotFound (the account does not exist: nothing is changed), Failed, WhatIf.
          5. Calls Disconnect-IAMBackend and logs a summary.

        What an update changes is the plugin's decision: its documentation says which values
        are sent and in which order (for example, a plugin may disable an account before it
        records the person's departure).

        Simulation and errors work as for New-CustomBackendUser: -WhatIf, -Confirm and
        -ErrorAction are passed to the plugin; a problem with one account is a non-terminating
        error and a result, and the run goes on; a configuration, plugin or connection problem,
        or a plugin error that stops the run, is terminating after the plugin is disconnected.

        Groups are not handled: groups are added only when an account is created
        (New-CustomBackendUser). A profile with GroupMember enabled gets a warning and its
        groups are skipped.
    .PARAMETER ConfigPath
        Path to the JSON configuration file.
    .PARAMETER CsvPath
        Path to the CSV file containing user data.
    .PARAMETER CsvDelimiter
        Column delimiter used in the CSV file. Defaults to ';'.
    .PARAMETER Backend
        The backend to use: a key of the 'Backends' section, matched case-insensitively.
        Optional when the configuration declares exactly one backend.
    .EXAMPLE
        Set-CustomBackendUser -ConfigPath .\config-backend.json -CsvPath .\users.csv -WhatIf

        Previews the updates: nothing is changed.
    .EXAMPLE
        $results = Set-CustomBackendUser -ConfigPath .\config-backend.json -CsvPath .\users.csv
        $results | Where-Object Status -eq 'NotFound' | Select-Object Identity, Error

        Updates the accounts and lists the ones that do not exist.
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
        [string]$Backend
    )

    # The plugin receives the preview decision and the error action explicitly: preference
    # variables do not cross module scopes.
    $pluginCallParameters = @{ WhatIf = [bool]$WhatIfPreference }
    if ($PSBoundParameters.ContainsKey('Confirm')) { $pluginCallParameters['Confirm'] = [bool]$PSBoundParameters['Confirm'] }
    if ($PSBoundParameters.ContainsKey('ErrorAction')) { $pluginCallParameters['ErrorAction'] = $PSBoundParameters['ErrorAction'] }

    Invoke-IAMBackendRun -Operation 'Set' -Cmdlet $PSCmdlet -ConfigPath $ConfigPath -CsvPath $CsvPath `
        -CsvDelimiter $CsvDelimiter -Backend $Backend -PluginCallParameters $pluginCallParameters
}

function Resolve-IAMConfigProfiles {
    <#
    .SYNOPSIS
        Maps each role (profile name) of the JSON config to its profile object.
    .DESCRIPTION
        A profile is a top-level key whose value holds a backend section, for example
        { "Default": { "ActiveDirectory": { ... } } }. -SectionName names that section:
        ActiveDirectory (default) for the AD cmdlets, or a backend plugin's key, such as
        Sample, for New-CustomBackendUser.

        Simple format (backward compatibility): when the section sits at the root of the
        config, the whole config is the 'Default' profile.

        The reserved top-level keys 'Logging' and 'Backends' are never profiles: 'Backends'
        holds one block per backend plugin, so it would otherwise look like a profile.

        Role names are matched case-insensitively.
    .PARAMETER Config
        The parsed JSON config (ConvertFrom-Json output).
    .PARAMETER ConfigPath
        Path of the config file, for error messages.
    .PARAMETER SectionName
        The backend section that makes a key a profile. Default: ActiveDirectory.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Private helper that returns every profile of the configuration at once.')]
    param(
        [Parameter(Mandatory)]
        $Config,
        [Parameter(Mandatory)]
        [string]$ConfigPath,
        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]$SectionName = 'ActiveDirectory'
    )

    $profiles = [System.Collections.Hashtable]::new([System.StringComparer]::OrdinalIgnoreCase)
    $reservedKeys = @('Logging', 'Backends')

    # Simple format (backward compatibility): the section at the root level
    if ($Config.PSObject.Properties[$SectionName]) {
        $profiles['Default'] = $Config
        return $profiles
    }

    # Multi-profile format: each top-level key must contain the section
    foreach ($prop in $Config.PSObject.Properties) {
        if ($reservedKeys -contains $prop.Name) { continue }
        if ($null -ne $prop.Value -and
            $prop.Value -is [PSCustomObject] -and
            $prop.Value.PSObject.Properties[$SectionName]) {
            $profiles[$prop.Name] = $prop.Value
        }
    }

    if ($profiles.Count -eq 0) {
        throw [System.InvalidOperationException]::new(
            "Config file '$ConfigPath' contains no profile with an '$SectionName' section."
        )
    }

    return $profiles
}

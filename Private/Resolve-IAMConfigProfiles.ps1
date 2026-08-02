function Resolve-IAMConfigProfiles {
    param(
        [Parameter(Mandatory)]
        $Config,
        [Parameter(Mandatory)]
        [string]$ConfigPath
    )

    $profiles = [System.Collections.Hashtable]::new([System.StringComparer]::OrdinalIgnoreCase)

    # Simple format (backward compatibility): ActiveDirectory key at the root level
    if ($Config.PSObject.Properties['ActiveDirectory']) {
        $profiles['Default'] = $Config
        return $profiles
    }

    # Multi-profile format: each top-level key must contain an ActiveDirectory section
    foreach ($prop in $Config.PSObject.Properties) {
        if ($null -ne $prop.Value -and
            $prop.Value -is [PSCustomObject] -and
            $prop.Value.PSObject.Properties['ActiveDirectory']) {
            $profiles[$prop.Name] = $prop.Value
        }
    }

    if ($profiles.Count -eq 0) {
        throw [System.InvalidOperationException]::new(
            "Config file '$ConfigPath' contains no profile with an 'ActiveDirectory' section."
        )
    }

    return $profiles
}

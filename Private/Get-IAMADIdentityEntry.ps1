function Get-IAMADIdentityEntry {
    <#
    .SYNOPSIS
        Resolves the identity and HR key of every CSV row and role, for the AD batch pre-flight.
    .DESCRIPTION
        Used by New-CustomADUser and Set-CustomADUser before their first write, with
        Find-IAMIdentityCollision. For each row and each of its roles (the 'Roles' column, or
        Default), resolves two value rules of the profile's ActiveDirectory block, with its
        FieldConstraints:
          - Identity: the SamAccountName parameter;
          - Key:      the EmployeeID parameter (the HR key), when the profile enables it.
        Reads nothing in AD. A role the config does not define, a disabled SamAccountName, or a rule
        that fails gives no entry (the cmdlet reports those rows itself); a failing EmployeeID rule
        gives an entry without a key.
    .PARAMETER Users
        The CSV rows, as Import-Csv returns them, in file order.
    .PARAMETER Profiles
        The resolved profiles (Resolve-IAMConfigProfiles): role -> profile with an ActiveDirectory block.
    .OUTPUTS
        PSCustomObject with Line (the CSV line number: the header is line 1), Role, Identity and Key.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Users,

        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$Profiles
    )

    # Resolves one enabled parameter of a profile, or returns $null.
    $resolve = {
        param($AdConfig, [string]$Name, [hashtable]$Row)
        $property = $AdConfig.Parameters.PSObject.Properties[$Name]
        if ($null -eq $property -or -not $property.Value.Enabled) { return $null }
        try {
            $value = Invoke-IAMValueRule -Rule $property.Value.ValueRule -CsvRow $Row -FieldConstraints $AdConfig.FieldConstraints
        } catch {
            return $null
        }
        if ($null -eq $value -or ([string]$value).Trim() -eq '') { return $null }
        [string]$value
    }

    $index = 0
    foreach ($user in $Users) {
        $index++
        if ($null -eq $user) { continue }
        $csvRow = @{}
        $user.PSObject.Properties | ForEach-Object { $csvRow[$_.Name] = $_.Value }

        $rolesRaw = $csvRow['Roles']
        $roles = if ([string]::IsNullOrWhiteSpace($rolesRaw)) { @('Default') } else { @($rolesRaw -split '\s*,\s*' | Where-Object { $_ -ne '' }) }

        foreach ($role in $roles) {
            if (-not $Profiles.Contains($role)) { continue }
            $adConfig = $Profiles[$role].ActiveDirectory
            if ($null -eq $adConfig -or $null -eq $adConfig.Parameters) { continue }

            $identity = & $resolve $adConfig 'SamAccountName' $csvRow
            if ($null -eq $identity) { continue }
            [PSCustomObject]@{
                Line     = $index + 1
                Role     = $role
                Identity = $identity
                Key      = & $resolve $adConfig 'EmployeeID' $csvRow
            }
        }
    }
}

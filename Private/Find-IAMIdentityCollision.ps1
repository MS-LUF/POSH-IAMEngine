function Find-IAMIdentityCollision {
    <#
    .SYNOPSIS
        Finds the CSV rows that would write to the same identity for different people (batch pre-flight).
    .DESCRIPTION
        Shared by the backend runs (New-CustomBackendUser, Set-CustomBackendUser) and the AD cmdlets
        (New-CustomADUser, Set-CustomADUser), before their first write and under -WhatIf too.

        Each entry is one CSV row and role: the identity the account will have in the backend (an
        alias, a SamAccountName) and the person's HR key (an HR identifier, EmployeeID in AD). Two entries collide
        when they have the same identity (case ignored), come from different CSV lines, and their
        keys differ or either key is missing: nothing proves that they are the same person. Every
        entry of a collision is reported, so the caller stops all of them.

        Not a collision: the same line under two roles (one person), the same key on two lines (the
        same person twice), and entries without an identity (their own run reports them).

        The messages name the identity, the roles and the CSV lines, never the keys.
    .PARAMETER Entry
        The entries: objects or dictionaries with Line (the CSV line number), Role, Identity and Key.
    .PARAMETER Label
        What the identity is, for the messages (for example "<Backend> identity" or "AD account").
    .OUTPUTS
        A hashtable keyed "<Line>|<Role>" (role case ignored) whose values are the error messages of
        the colliding entries. Empty when there is no collision.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [AllowNull()]
        [object[]]$Entry,

        [Parameter(Mandatory)]
        [string]$Label
    )

    $collisions = [System.Collections.Hashtable]::new([System.StringComparer]::OrdinalIgnoreCase)
    $groups = [System.Collections.Generic.Dictionary[string, System.Collections.Generic.List[object]]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($item in $Entry) {
        if ($null -eq $item) { continue }
        $identity = [string]$item.Identity
        if ([string]::IsNullOrWhiteSpace($identity)) { continue }
        $key = if ($null -ne $item.Key) { ([string]$item.Key).Trim() } else { '' }
        $normalized = [PSCustomObject]@{ Line = [int]$item.Line; Role = [string]$item.Role; Identity = $identity.Trim(); Key = $key }
        if (-not $groups.ContainsKey($normalized.Identity)) {
            $groups[$normalized.Identity] = [System.Collections.Generic.List[object]]::new()
        }
        $groups[$normalized.Identity].Add($normalized)
    }

    foreach ($identity in $groups.Keys) {
        $members = $groups[$identity]
        if ($members.Count -lt 2) { continue }

        $colliding = [System.Collections.Generic.List[object]]::new()
        foreach ($a in $members) {
            foreach ($b in $members) {
                if ($a.Line -eq $b.Line) { continue }
                $samePerson = $a.Key -ne '' -and $b.Key -ne '' -and [string]::Equals($a.Key, $b.Key, [System.StringComparison]::OrdinalIgnoreCase)
                if (-not $samePerson) {
                    $colliding.Add($a)
                    break
                }
            }
        }

        foreach ($item in $colliding) {
            $others = @($colliding | Where-Object { $_.Line -ne $item.Line } | Sort-Object Line, Role |
                ForEach-Object { "line $($_.Line) (Role: $($_.Role))" }) -join ', '
            $collisions["$($item.Line)|$($item.Role)"] =
                "$Label '$($item.Identity)' (CSV line $($item.Line), Role: $($item.Role)) is also the identity of CSV $others, " +
                'with a different or missing HR key: none of these rows is processed. Check for namesakes.'
        }
    }

    $collisions
}

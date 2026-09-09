function Limit-IAMFieldLength {
    <#
    .SYNOPSIS
        Enforces a maximum length on a string value.
    .DESCRIPTION
        Shared primitive used both by the 'MaxLength' Transform (attribute value) and by
        FieldConstraints (CSV field value). Non-string values, and strings within the limit,
        are returned unchanged. Values exceeding MaxLength are either truncated or rejected,
        depending on OnExceed.
    #>
    param(
        [Parameter(Mandatory)]
        [AllowNull()]
        [AllowEmptyString()]
        $Value,

        [Parameter(Mandatory)]
        [int]$MaxLength,

        [Parameter()]
        [ValidateSet('Truncate', 'Error')]
        [string]$OnExceed = 'Truncate',

        [Parameter()]
        [string]$Context = 'value'
    )

    if ($Value -isnot [string] -or $Value.Length -le $MaxLength) {
        return $Value
    }

    if ($OnExceed -eq 'Error') {
        throw "$Context exceeds the maximum allowed length of $MaxLength character(s) (actual: $($Value.Length))."
    }

    return $Value.Substring(0, $MaxLength)
}

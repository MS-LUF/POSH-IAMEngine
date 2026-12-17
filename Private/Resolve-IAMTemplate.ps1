function Resolve-IAMTemplate {
    <#
    .SYNOPSIS
        Resolves a template string by substituting field placeholders with CSV row values.
    .DESCRIPTION
        Supports the following placeholder syntaxes:
          {FieldName}           Full field value
          {FieldName:N}         First N characters of the field value
          {FieldName:Start:Len} Substring starting at index Start with length Len

        If FieldConstraints declares a MaxLength for a referenced field, the raw field value
        is capped (truncated or rejected, per OnExceed) before any {FieldName:N} slicing is
        applied - the explicit slicing always operates on the already-capped value.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Data',
        Justification = 'Used inside the MatchEvaluator scriptblock passed to Regex.Replace, which the rule does not inspect.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'FieldConstraints',
        Justification = 'Used inside the MatchEvaluator scriptblock passed to Regex.Replace, which the rule does not inspect.')]
    param(
        [Parameter(Mandatory)]
        [string]$Template,

        [Parameter(Mandatory)]
        [hashtable]$Data,

        [Parameter()]
        [AllowNull()]
        $FieldConstraints
    )

    $pattern = '\{(\w+)(?::(\d+)(?::(\d+))?)?\}'
    $result = [System.Text.RegularExpressions.Regex]::Replace($Template, $pattern, {
        param($match)
        $fieldName = $match.Groups[1].Value
        $value     = if ($Data.ContainsKey($fieldName)) { [string]$Data[$fieldName] } else { '' }

        $constraintProp = if ($FieldConstraints) { $FieldConstraints.PSObject.Properties[$fieldName] } else { $null }
        if ($constraintProp -and $constraintProp.Value.MaxLength) {
            $onExceed = if ($constraintProp.Value.OnExceed) { [string]$constraintProp.Value.OnExceed } else { 'Truncate' }
            $value = Limit-IAMFieldLength -Value $value -MaxLength ([int]$constraintProp.Value.MaxLength) `
                -OnExceed $onExceed -Context "CSV field '$fieldName'"
        }

        if ($match.Groups[2].Success) {
            $arg1 = [int]$match.Groups[2].Value
            if ($match.Groups[3].Success) {
                # {Field:Start:Length}
                $len = [int]$match.Groups[3].Value
                $value = if ($arg1 -lt $value.Length) {
                    $value.Substring($arg1, [Math]::Min($len, $value.Length - $arg1))
                } else { '' }
            } else {
                # {Field:N} - first N chars
                $value = $value.Substring(0, [Math]::Min($arg1, $value.Length))
            }
        }
        return $value
    })

    return $result
}

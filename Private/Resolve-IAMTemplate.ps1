function Resolve-IAMTemplate {
    <#
    .SYNOPSIS
        Resolves a template string by substituting field placeholders with CSV row values.
    .DESCRIPTION
        Supports the following placeholder syntaxes:
          {FieldName}           Full field value
          {FieldName:N}         First N characters of the field value
          {FieldName:Start:Len} Substring starting at index Start with length Len
    #>
    param(
        [Parameter(Mandatory)]
        [string]$Template,

        [Parameter(Mandatory)]
        [hashtable]$Data
    )

    $pattern = '\{(\w+)(?::(\d+)(?::(\d+))?)?\}'
    $result = [System.Text.RegularExpressions.Regex]::Replace($Template, $pattern, {
        param($match)
        $fieldName = $match.Groups[1].Value
        $value     = if ($Data.ContainsKey($fieldName)) { [string]$Data[$fieldName] } else { '' }

        if ($match.Groups[2].Success) {
            $arg1 = [int]$match.Groups[2].Value
            if ($match.Groups[3].Success) {
                # {Field:Start:Length}
                $len = [int]$match.Groups[3].Value
                $value = if ($arg1 -lt $value.Length) {
                    $value.Substring($arg1, [Math]::Min($len, $value.Length - $arg1))
                } else { '' }
            } else {
                # {Field:N} — first N chars
                $value = $value.Substring(0, [Math]::Min($arg1, $value.Length))
            }
        }
        return $value
    })

    return $result
}

function Invoke-IAMValueRule {
    <#
    .SYNOPSIS
        Resolves a JSON value rule to a concrete value given a CSV row.
    .DESCRIPTION
        Supported rule types:
          Field       — direct value from a CSV column
          Template    — string template with {Field}, {Field:N}, {Field:Start:Len} tokens
          Static      — fixed value defined in the config
          Conditional — value depends on a condition evaluated against the CSV row

        Supported transforms (applied in order after value resolution):
          RemoveDiacritics  — strip accent marks (é→e, à→a, ü→u …)
          ToLower           — lowercase
          ToUpper           — uppercase
          Trim              — strip leading/trailing whitespace
          RemoveSpaces      — remove all whitespace characters
          RemoveSpecialChars — keep only alphanumeric, hyphen, underscore, dot
    #>
    param(
        [Parameter(Mandatory)]
        [PSCustomObject]$Rule,

        [Parameter(Mandatory)]
        [hashtable]$CsvRow
    )

    $value = switch ($Rule.Type) {
        'Field' {
            if (-not $Rule.Field) { throw "ValueRule type 'Field' requires a 'Field' property." }
            $CsvRow[$Rule.Field]
        }
        'Template' {
            if (-not $Rule.Template) { throw "ValueRule type 'Template' requires a 'Template' property." }
            Resolve-IAMTemplate -Template $Rule.Template -Data $CsvRow
        }
        'Static' {
            $Rule.Value
        }
        'Conditional' {
            if (-not $Rule.Condition) { throw "ValueRule type 'Conditional' requires a 'Condition' property." }
            $fieldValue  = [string]$CsvRow[$Rule.Condition.Field]
            $condValue   = [string]$Rule.Condition.Value

            $conditionMet = switch ($Rule.Condition.Operator) {
                'Equals'      { $fieldValue -eq $condValue }
                'NotEquals'   { $fieldValue -ne $condValue }
                'Contains'    { $fieldValue -like "*$condValue*" }
                'StartsWith'  { $fieldValue -like "$condValue*" }
                'EndsWith'    { $fieldValue -like "*$condValue" }
                'GreaterThan' { [double]$fieldValue -gt [double]$condValue }
                'LessThan'    { [double]$fieldValue -lt [double]$condValue }
                default       { throw "Unknown Condition.Operator: $($Rule.Condition.Operator)" }
            }

            if ($conditionMet) { $Rule.TrueValue } else { $Rule.FalseValue }
        }
        default {
            throw "Unknown ValueRule type: '$($Rule.Type)'. Valid types: Field, Template, Static, Conditional."
        }
    }

    # Apply transforms sequentially — only on string values
    if ($Rule.Transforms -and ($value -is [string])) {
        foreach ($transform in $Rule.Transforms) {
            $value = switch ($transform) {
                'RemoveDiacritics'   { ConvertTo-IAMNoDiacritics -String $value }
                'ToLower'            { $value.ToLower() }
                'ToUpper'            { $value.ToUpper() }
                'Trim'               { $value.Trim() }
                'RemoveSpaces'       { $value -replace '\s+', '' }
                'RemoveSpecialChars' { $value -replace '[^a-zA-Z0-9\-_\.]', '' }
                default              { throw "Unknown transform: '$transform'." }
            }
        }
    }

    return $value
}

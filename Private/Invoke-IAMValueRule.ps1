function Invoke-IAMValueRule {
    <#
    .SYNOPSIS
        Resolves a JSON value rule to a concrete value given a CSV row.
    .DESCRIPTION
        Supported rule types:
          Field       - direct value from a CSV column
          Template    - string template with {Field}, {Field:N}, {Field:Start:Len} tokens
          Static      - fixed value defined in the config
          Conditional - value depends on a condition evaluated against the CSV row

        Supported transforms (applied in order after value resolution):
          RemoveDiacritics  - strip accent marks (e.g. e-acute -> e, a-grave -> a, u-umlaut -> u)
          ToLower           - lowercase
          ToUpper           - uppercase
          Trim              - strip leading/trailing whitespace
          RemoveSpaces      - remove all whitespace characters
          RemoveSpecialChars - keep only alphanumeric, hyphen, underscore, dot
          { "Type": "MaxLength", "Length": N, "OnExceed": "Truncate"|"Error" }
                            - cap the resolved attribute value to N characters (OnExceed
                              defaults to "Truncate"; "Error" rejects the value instead)

        FieldConstraints (optional) declares a MaxLength per CSV field, applied to the raw
        field value wherever it is consumed (Field rules, and each {FieldName} token inside
        Template rules) - independently of which attribute/transform ends up using it.
    #>
    param(
        [Parameter(Mandatory)]
        [PSCustomObject]$Rule,

        [Parameter(Mandatory)]
        [hashtable]$CsvRow,

        [Parameter()]
        [AllowNull()]
        $FieldConstraints
    )

    $value = switch ($Rule.Type) {
        'Field' {
            if (-not $Rule.Field) { throw "ValueRule type 'Field' requires a 'Field' property." }
            $fieldValue = $CsvRow[$Rule.Field]
            $constraintProp = if ($FieldConstraints) { $FieldConstraints.PSObject.Properties[$Rule.Field] } else { $null }
            if ($constraintProp -and $constraintProp.Value.MaxLength) {
                $onExceed = if ($constraintProp.Value.OnExceed) { [string]$constraintProp.Value.OnExceed } else { 'Truncate' }
                $fieldValue = Limit-IAMFieldLength -Value $fieldValue -MaxLength ([int]$constraintProp.Value.MaxLength) `
                    -OnExceed $onExceed -Context "CSV field '$($Rule.Field)'"
            }
            $fieldValue
        }
        'Template' {
            if (-not $Rule.Template) { throw "ValueRule type 'Template' requires a 'Template' property." }
            Resolve-IAMTemplate -Template $Rule.Template -Data $CsvRow -FieldConstraints $FieldConstraints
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

    # Apply transforms sequentially - only on string values
    if ($Rule.Transforms -and ($value -is [string])) {
        foreach ($transform in $Rule.Transforms) {
            if ($transform -is [string]) {
                $value = switch ($transform) {
                    'RemoveDiacritics'   { ConvertTo-IAMNoDiacritics -String $value }
                    'ToLower'            { $value.ToLower() }
                    'ToUpper'            { $value.ToUpper() }
                    'Trim'               { $value.Trim() }
                    'RemoveSpaces'       { $value -replace '\s+', '' }
                    'RemoveSpecialChars' { $value -replace '[^a-zA-Z0-9\-_\.]', '' }
                    default              { throw "Unknown transform: '$transform'." }
                }
            } else {
                # Parameterized transform, e.g. { "Type": "MaxLength", "Length": 20, "OnExceed": "Truncate" }
                $value = switch ([string]$transform.Type) {
                    'MaxLength' {
                        $lengthProp = $transform.PSObject.Properties['Length']
                        if (-not $lengthProp -or $null -eq $lengthProp.Value) {
                            throw "Transform 'MaxLength' requires a 'Length' property."
                        }
                        $onExceed = if ($transform.OnExceed) { [string]$transform.OnExceed } else { 'Truncate' }
                        Limit-IAMFieldLength -Value $value -MaxLength ([int]$lengthProp.Value) `
                            -OnExceed $onExceed -Context 'Attribute value'
                    }
                    default { throw "Unknown transform: '$($transform.Type)'." }
                }
            }
        }
    }

    return $value
}

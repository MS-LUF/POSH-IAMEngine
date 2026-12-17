BeforeAll {
    . "$PSScriptRoot\..\..\Private\ConvertTo-IAMNoDiacritics.ps1"
    . "$PSScriptRoot\..\..\Private\Limit-IAMFieldLength.ps1"
    . "$PSScriptRoot\..\..\Private\Resolve-IAMTemplate.ps1"
    . "$PSScriptRoot\..\..\Private\Invoke-IAMValueRule.ps1"

    # Accented characters are built from their code points so this file stays ASCII
    # (Windows PowerShell 5.1 reads BOM-less UTF-8 files as ANSI).
    $script:eAcute    = [char]0x00E9   # e acute
    $script:capEAcute = [char]0x00C9   # E acute

    $script:Row = @{
        Prenom    = "$($capEAcute)lodie"
        Nom       = "P$($eAcute)rier"
        Statut    = 'Actif'
        Quantite  = '10'
        Telephone = '+33123456789'
    }
}

Describe 'Invoke-IAMValueRule' {

    Context 'Field type' {
        It 'Returns the direct value of the CSV field' {
            $rule = [PSCustomObject]@{ Type = 'Field'; Field = 'Telephone'; Transforms = @() }
            Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row | Should -Be '+33123456789'
        }

        It 'Throws an exception if the Field property is missing' {
            $rule = [PSCustomObject]@{ Type = 'Field'; Transforms = @() }
            { Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row } | Should -Throw "*Field*"
        }
    }

    Context 'Template type' {
        It 'Resolves a multi-field template' {
            $rule = [PSCustomObject]@{ Type = 'Template'; Template = '{Prenom} {Nom}'; Transforms = @() }
            Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row | Should -Be "$($capEAcute)lodie P$($eAcute)rier"
        }

        It 'Throws an exception if the Template property is missing' {
            $rule = [PSCustomObject]@{ Type = 'Template'; Transforms = @() }
            { Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row } | Should -Throw "*Template*"
        }
    }

    Context 'Static type' {
        It 'Returns a string value' {
            $rule = [PSCustomObject]@{ Type = 'Static'; Value = 'IAMENGINE'; Transforms = @() }
            Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row | Should -Be 'IAMENGINE'
        }

        It 'Returns a boolean value' {
            $rule = [PSCustomObject]@{ Type = 'Static'; Value = $true; Transforms = @() }
            Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row | Should -Be $true
        }

        It 'Returns $null if Value is $null' {
            $rule = [PSCustomObject]@{ Type = 'Static'; Value = $null; Transforms = @() }
            Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row | Should -BeNullOrEmpty
        }
    }

    Context 'Conditional type - operators' {
        It 'Operator Equals: true condition -> TrueValue' {
            $rule = [PSCustomObject]@{
                Type      = 'Conditional'
                Condition = [PSCustomObject]@{ Field = 'Statut'; Operator = 'Equals'; Value = 'Actif' }
                TrueValue = $true; FalseValue = $false; Transforms = @()
            }
            Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row | Should -Be $true
        }

        It 'Operator Equals: false condition -> FalseValue' {
            $rule = [PSCustomObject]@{
                Type      = 'Conditional'
                Condition = [PSCustomObject]@{ Field = 'Statut'; Operator = 'Equals'; Value = 'Inactif' }
                TrueValue = $true; FalseValue = $false; Transforms = @()
            }
            Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row | Should -Be $false
        }

        It 'Operator NotEquals' {
            $rule = [PSCustomObject]@{
                Type      = 'Conditional'
                Condition = [PSCustomObject]@{ Field = 'Statut'; Operator = 'NotEquals'; Value = 'Inactif' }
                TrueValue = 'oui'; FalseValue = 'non'; Transforms = @()
            }
            Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row | Should -Be 'oui'
        }

        It 'Operator Contains' {
            $rule = [PSCustomObject]@{
                Type      = 'Conditional'
                Condition = [PSCustomObject]@{ Field = 'Statut'; Operator = 'Contains'; Value = 'ctif' }
                TrueValue = 'oui'; FalseValue = 'non'; Transforms = @()
            }
            Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row | Should -Be 'oui'
        }

        It 'Operator StartsWith' {
            $rule = [PSCustomObject]@{
                Type      = 'Conditional'
                Condition = [PSCustomObject]@{ Field = 'Statut'; Operator = 'StartsWith'; Value = 'Ac' }
                TrueValue = 'oui'; FalseValue = 'non'; Transforms = @()
            }
            Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row | Should -Be 'oui'
        }

        It 'Operator EndsWith' {
            $rule = [PSCustomObject]@{
                Type      = 'Conditional'
                Condition = [PSCustomObject]@{ Field = 'Statut'; Operator = 'EndsWith'; Value = 'tif' }
                TrueValue = 'oui'; FalseValue = 'non'; Transforms = @()
            }
            Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row | Should -Be 'oui'
        }

        It 'Operator GreaterThan: numeric' {
            $rule = [PSCustomObject]@{
                Type      = 'Conditional'
                Condition = [PSCustomObject]@{ Field = 'Quantite'; Operator = 'GreaterThan'; Value = '5' }
                TrueValue = 'grand'; FalseValue = 'petit'; Transforms = @()
            }
            Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row | Should -Be 'grand'
        }

        It 'Operator LessThan: numeric' {
            $rule = [PSCustomObject]@{
                Type      = 'Conditional'
                Condition = [PSCustomObject]@{ Field = 'Quantite'; Operator = 'LessThan'; Value = '20' }
                TrueValue = 'petit'; FalseValue = 'grand'; Transforms = @()
            }
            Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row | Should -Be 'petit'
        }

        It 'Throws an exception for an unknown operator' {
            $rule = [PSCustomObject]@{
                Type      = 'Conditional'
                Condition = [PSCustomObject]@{ Field = 'Statut'; Operator = 'Bizarre'; Value = 'X' }
                TrueValue = 'a'; FalseValue = 'b'; Transforms = @()
            }
            { Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row } | Should -Throw "*Bizarre*"
        }

        It 'Throws an exception if the Condition property is missing' {
            $rule = [PSCustomObject]@{ Type = 'Conditional'; TrueValue = 'a'; FalseValue = 'b'; Transforms = @() }
            { Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row } | Should -Throw "*Condition*"
        }
    }

    Context 'Unknown type' {
        It 'Throws an exception for an unknown rule type' {
            $rule = [PSCustomObject]@{ Type = 'Fantaisie'; Transforms = @() }
            { Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row } | Should -Throw "*Fantaisie*"
        }
    }

    Context 'Transforms' {
        It 'RemoveDiacritics removes accents' {
            $rule = [PSCustomObject]@{ Type = 'Field'; Field = 'Prenom'; Transforms = @('RemoveDiacritics') }
            Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row | Should -Be 'Elodie'
        }

        It 'ToLower lowercases' {
            $rule = [PSCustomObject]@{ Type = 'Static'; Value = 'HELLO'; Transforms = @('ToLower') }
            Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row | Should -Be 'hello'
        }

        It 'ToUpper uppercases' {
            $rule = [PSCustomObject]@{ Type = 'Static'; Value = 'hello'; Transforms = @('ToUpper') }
            Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row | Should -Be 'HELLO'
        }

        It 'Trim removes leading and trailing spaces' {
            $rule = [PSCustomObject]@{ Type = 'Static'; Value = '  hello  '; Transforms = @('Trim') }
            Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row | Should -Be 'hello'
        }

        It 'RemoveSpaces removes all spaces' {
            $rule = [PSCustomObject]@{ Type = 'Static'; Value = 'hel lo wo rld'; Transforms = @('RemoveSpaces') }
            Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row | Should -Be 'helloworld'
        }

        It 'RemoveSpecialChars keeps only a-z A-Z 0-9 - _ .' {
            $rule = [PSCustomObject]@{ Type = 'Static'; Value = 'he!ll@o_w-o.rld#'; Transforms = @('RemoveSpecialChars') }
            Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row | Should -Be 'hello_w-o.rld'
        }

        It 'Chains RemoveDiacritics then ToLower' {
            $rule = [PSCustomObject]@{ Type = 'Field'; Field = 'Nom'; Transforms = @('RemoveDiacritics', 'ToLower') }
            Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row | Should -Be 'perier'
        }

        It 'Chains several transforms on a template' {
            $rule = [PSCustomObject]@{
                Type       = 'Template'
                Template   = '{Prenom}.{Nom}'
                Transforms = @('RemoveDiacritics', 'ToLower', 'RemoveSpaces')
            }
            Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row | Should -Be 'elodie.perier'
        }

        It 'Does not apply transforms to a non-string value (boolean)' {
            $rule = [PSCustomObject]@{ Type = 'Static'; Value = $true; Transforms = @('ToLower') }
            Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row | Should -Be $true
        }

        It 'Throws an exception for an unknown transform' {
            $rule = [PSCustomObject]@{ Type = 'Static'; Value = 'test'; Transforms = @('TransformInexistant') }
            { Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row } | Should -Throw "*TransformInexistant*"
        }
    }

    Context 'MaxLength transform (parameterized)' {
        It 'Truncates the resolved value to Length characters (default OnExceed)' {
            $rule = [PSCustomObject]@{
                Type = 'Static'; Value = 'IAMENGINE'
                Transforms = @([PSCustomObject]@{ Type = 'MaxLength'; Length = 4 })
            }
            Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row | Should -Be 'IAME'
        }

        It 'Leaves a value within Length unchanged' {
            $rule = [PSCustomObject]@{
                Type = 'Static'; Value = 'ABC'
                Transforms = @([PSCustomObject]@{ Type = 'MaxLength'; Length = 10; OnExceed = 'Truncate' })
            }
            Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row | Should -Be 'ABC'
        }

        It 'Throws when the value exceeds Length and OnExceed is Error' {
            $rule = [PSCustomObject]@{
                Type = 'Static'; Value = 'IAMENGINE'
                Transforms = @([PSCustomObject]@{ Type = 'MaxLength'; Length = 4; OnExceed = 'Error' })
            }
            { Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row } | Should -Throw "*exceeds the maximum allowed length*"
        }

        It 'Combines with a preceding string transform' {
            $rule = [PSCustomObject]@{
                Type = 'Field'; Field = 'Nom'
                Transforms = @('ToUpper', [PSCustomObject]@{ Type = 'MaxLength'; Length = 3 })
            }
            Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row | Should -Be "P$($capEAcute)R"
        }

        It 'Throws an exception if the Length property is missing' {
            $rule = [PSCustomObject]@{
                Type = 'Static'; Value = 'IAMENGINE'
                Transforms = @([PSCustomObject]@{ Type = 'MaxLength' })
            }
            { Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row } | Should -Throw "*Length*"
        }

        It 'Throws an exception for an unknown parameterized transform type' {
            $rule = [PSCustomObject]@{
                Type = 'Static'; Value = 'test'
                Transforms = @([PSCustomObject]@{ Type = 'Fantaisie' })
            }
            { Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row } | Should -Throw "*Fantaisie*"
        }
    }

    Context 'FieldConstraints' {
        It 'Truncates a Field-type value per FieldConstraints (Truncate mode)' {
            $rule = [PSCustomObject]@{ Type = 'Field'; Field = 'Nom'; Transforms = @() }
            $constraints = [PSCustomObject]@{ Nom = [PSCustomObject]@{ MaxLength = 3; OnExceed = 'Truncate' } }
            Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row -FieldConstraints $constraints | Should -Be "P$($eAcute)r"
        }

        It 'Throws for a Field-type value exceeding FieldConstraints (Error mode)' {
            $rule = [PSCustomObject]@{ Type = 'Field'; Field = 'Nom'; Transforms = @() }
            $constraints = [PSCustomObject]@{ Nom = [PSCustomObject]@{ MaxLength = 3; OnExceed = 'Error' } }
            { Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row -FieldConstraints $constraints } |
                Should -Throw "*CSV field 'Nom'*"
        }

        It 'Applies FieldConstraints to fields referenced inside a Template' {
            $rule = [PSCustomObject]@{ Type = 'Template'; Template = '{Prenom:2}{Nom}'; Transforms = @() }
            $constraints = [PSCustomObject]@{ Nom = [PSCustomObject]@{ MaxLength = 3; OnExceed = 'Truncate' } }
            Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row -FieldConstraints $constraints | Should -Be "$($capEAcute)lP$($eAcute)r"
        }

        It 'Is unaffected when FieldConstraints is omitted' {
            $rule = [PSCustomObject]@{ Type = 'Field'; Field = 'Nom'; Transforms = @() }
            Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row | Should -Be "P$($eAcute)rier"
        }

        It 'Combines with an attribute-level MaxLength transform' {
            $rule = [PSCustomObject]@{
                Type = 'Template'; Template = 'GRP-{Nom}'
                Transforms = @('ToUpper', [PSCustomObject]@{ Type = 'MaxLength'; Length = 6 })
            }
            $constraints = [PSCustomObject]@{ Nom = [PSCustomObject]@{ MaxLength = 3; OnExceed = 'Truncate' } }
            Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row -FieldConstraints $constraints | Should -Be "GRP-P$($capEAcute)"
        }
    }
}

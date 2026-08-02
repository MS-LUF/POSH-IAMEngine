BeforeAll {
    . "$PSScriptRoot\..\..\Private\ConvertTo-IAMNoDiacritics.ps1"
    . "$PSScriptRoot\..\..\Private\Resolve-IAMTemplate.ps1"
    . "$PSScriptRoot\..\..\Private\Invoke-IAMValueRule.ps1"

    $script:Row = @{
        Prenom    = 'Élodie'
        Nom       = 'Périer'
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
            Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row | Should -Be 'Élodie Périer'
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

    Context 'Conditional type — operators' {
        It 'Operator Equals: true condition → TrueValue' {
            $rule = [PSCustomObject]@{
                Type      = 'Conditional'
                Condition = [PSCustomObject]@{ Field = 'Statut'; Operator = 'Equals'; Value = 'Actif' }
                TrueValue = $true; FalseValue = $false; Transforms = @()
            }
            Invoke-IAMValueRule -Rule $rule -CsvRow $script:Row | Should -Be $true
        }

        It 'Operator Equals: false condition → FalseValue' {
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
}

BeforeAll {
    . "$PSScriptRoot\..\..\Private\Limit-IAMFieldLength.ps1"
    . "$PSScriptRoot\..\..\Private\Resolve-IAMTemplate.ps1"

    $script:Row = @{
        Prenom    = 'Jean'
        Nom       = 'Dupont'
        Equipe    = 'Informatique'
        Vide      = ''
    }
}

Describe 'Resolve-IAMTemplate' {

    Context 'Token {Field} — full value' {
        It 'Substitutes a simple token' {
            Resolve-IAMTemplate -Template '{Prenom}' -Data $script:Row | Should -Be 'Jean'
        }

        It 'Substitutes several tokens in the same template' {
            Resolve-IAMTemplate -Template '{Prenom} {Nom}' -Data $script:Row | Should -Be 'Jean Dupont'
        }

        It 'Preserves literal text around tokens' {
            Resolve-IAMTemplate -Template 'n-{Prenom}.{Nom}@test.local' -Data $script:Row |
                Should -Be 'n-Jean.Dupont@test.local'
        }

        It 'Returns an empty string for a missing field' {
            Resolve-IAMTemplate -Template '{ChampInexistant}' -Data $script:Row | Should -Be ''
        }

        It 'Returns an empty string for an empty field' {
            Resolve-IAMTemplate -Template '{Vide}' -Data $script:Row | Should -Be ''
        }
    }

    Context 'Token {Field:N} — first N characters' {
        It 'Returns the first 2 characters' {
            Resolve-IAMTemplate -Template '{Prenom:2}' -Data $script:Row | Should -Be 'Je'
        }

        It 'Returns the first 1 character' {
            Resolve-IAMTemplate -Template '{Prenom:1}' -Data $script:Row | Should -Be 'J'
        }

        It 'Returns the full value if N >= field length' {
            Resolve-IAMTemplate -Template '{Prenom:100}' -Data $script:Row | Should -Be 'Jean'
        }

        It 'Returns an empty string if N = 0' {
            Resolve-IAMTemplate -Template '{Prenom:0}' -Data $script:Row | Should -Be ''
        }

        It 'Combines a short token and a full token' {
            Resolve-IAMTemplate -Template '{Prenom:2}{Nom}' -Data $script:Row | Should -Be 'JeDupont'
        }
    }

    Context 'Token {Field:Start:Length} — substring' {
        It 'Extracts a substring starting at index 0' {
            Resolve-IAMTemplate -Template '{Nom:0:3}' -Data $script:Row | Should -Be 'Dup'
        }

        It 'Extracts a substring starting at a non-zero index' {
            Resolve-IAMTemplate -Template '{Nom:2:3}' -Data $script:Row | Should -Be 'pon'
        }

        It 'Truncates if Length exceeds the end of the string' {
            Resolve-IAMTemplate -Template '{Nom:4:100}' -Data $script:Row | Should -Be 'nt'
        }

        It 'Returns an empty string if Start >= field length' {
            Resolve-IAMTemplate -Template '{Nom:99:3}' -Data $script:Row | Should -Be ''
        }
    }

    Context 'FieldConstraints' {
        It 'Truncates the field value before substitution (Truncate mode)' {
            $constraints = [PSCustomObject]@{ Equipe = [PSCustomObject]@{ MaxLength = 5; OnExceed = 'Truncate' } }
            Resolve-IAMTemplate -Template '{Equipe}' -Data $script:Row -FieldConstraints $constraints | Should -Be 'Infor'
        }

        It 'Applies the constraint before explicit {Field:Start:Length} slicing' {
            $constraints = [PSCustomObject]@{ Equipe = [PSCustomObject]@{ MaxLength = 5; OnExceed = 'Truncate' } }
            # Without the constraint, {Equipe:0:10} on 'Informatique' (12 chars) would return 'Informatiq'.
            Resolve-IAMTemplate -Template '{Equipe:0:10}' -Data $script:Row -FieldConstraints $constraints | Should -Be 'Infor'
        }

        It 'Throws when the field exceeds MaxLength and OnExceed is Error' {
            $constraints = [PSCustomObject]@{ Equipe = [PSCustomObject]@{ MaxLength = 5; OnExceed = 'Error' } }
            { Resolve-IAMTemplate -Template '{Equipe}' -Data $script:Row -FieldConstraints $constraints } |
                Should -Throw "*CSV field 'Equipe'*"
        }

        It 'Leaves the value unchanged when it is within MaxLength' {
            $constraints = [PSCustomObject]@{ Prenom = [PSCustomObject]@{ MaxLength = 10; OnExceed = 'Error' } }
            Resolve-IAMTemplate -Template '{Prenom}' -Data $script:Row -FieldConstraints $constraints | Should -Be 'Jean'
        }

        It 'Does not affect fields not listed in FieldConstraints' {
            $constraints = [PSCustomObject]@{ Equipe = [PSCustomObject]@{ MaxLength = 5; OnExceed = 'Truncate' } }
            Resolve-IAMTemplate -Template '{Nom}' -Data $script:Row -FieldConstraints $constraints | Should -Be 'Dupont'
        }

        It 'Ignores a constraint entry without a MaxLength property' {
            $constraints = [PSCustomObject]@{ Equipe = [PSCustomObject]@{ OnExceed = 'Truncate' } }
            Resolve-IAMTemplate -Template '{Equipe}' -Data $script:Row -FieldConstraints $constraints | Should -Be 'Informatique'
        }

        It 'Behaves identically when FieldConstraints is omitted' {
            Resolve-IAMTemplate -Template '{Equipe}' -Data $script:Row | Should -Be 'Informatique'
        }
    }
}

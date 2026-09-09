BeforeAll {
    . "$PSScriptRoot\..\..\Private\Limit-IAMFieldLength.ps1"
}

Describe 'Limit-IAMFieldLength' {

    Context 'Values within the limit' {
        It 'Returns the value unchanged when shorter than MaxLength' {
            Limit-IAMFieldLength -Value 'abc' -MaxLength 10 | Should -Be 'abc'
        }

        It 'Returns the value unchanged when exactly MaxLength' {
            Limit-IAMFieldLength -Value 'abcde' -MaxLength 5 | Should -Be 'abcde'
        }
    }

    Context 'Truncate mode (default)' {
        It 'Truncates a value exceeding MaxLength' {
            Limit-IAMFieldLength -Value 'abcdefgh' -MaxLength 4 | Should -Be 'abcd'
        }

        It 'Truncates explicitly when OnExceed is Truncate' {
            Limit-IAMFieldLength -Value 'abcdefgh' -MaxLength 4 -OnExceed 'Truncate' | Should -Be 'abcd'
        }
    }

    Context 'Error mode' {
        It 'Throws when the value exceeds MaxLength and OnExceed is Error' {
            { Limit-IAMFieldLength -Value 'abcdefgh' -MaxLength 4 -OnExceed 'Error' } | Should -Throw
        }

        It 'Includes the Context text in the error message' {
            { Limit-IAMFieldLength -Value 'abcdefgh' -MaxLength 4 -OnExceed 'Error' -Context "CSV field 'NomEquipe'" } |
                Should -Throw "*CSV field 'NomEquipe'*"
        }

        It 'Includes the max length and actual length in the error message' {
            { Limit-IAMFieldLength -Value 'abcdefgh' -MaxLength 4 -OnExceed 'Error' } |
                Should -Throw '*4*'
        }

        It 'Does not throw when the value is within the limit' {
            { Limit-IAMFieldLength -Value 'abc' -MaxLength 4 -OnExceed 'Error' } | Should -Not -Throw
        }
    }

    Context 'Non-string values' {
        It 'Returns $true unchanged' {
            Limit-IAMFieldLength -Value $true -MaxLength 2 | Should -Be $true
        }

        It 'Returns $null unchanged' {
            Limit-IAMFieldLength -Value $null -MaxLength 2 | Should -BeNullOrEmpty
        }

        It 'Returns an empty string unchanged' {
            Limit-IAMFieldLength -Value '' -MaxLength 2 | Should -Be ''
        }
    }

    Context 'Invalid OnExceed value' {
        It 'Throws for an unrecognized OnExceed value' {
            { Limit-IAMFieldLength -Value 'abcdef' -MaxLength 4 -OnExceed 'Bizarre' } | Should -Throw
        }
    }
}

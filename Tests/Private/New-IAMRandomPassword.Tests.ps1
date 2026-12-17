BeforeAll {
    . "$PSScriptRoot\..\..\Private\New-IAMRandomPassword.ps1"

    # Charset mirroring the function's definition - used to verify output composition
    $script:Upper   = 'ABCDEFGHJKLMNPQRSTUVWXYZ'
    $script:Lower   = 'abcdefghjkmnpqrstuvwxyz'
    $script:Digits  = '23456789'
    $script:Special = '!@#$%^&*()-_=+'

    # Expected lengths: ceil(bits / log2(69))
    # log2(69) ~= 6.1084 - charset is 24+23+8+14 = 69 chars
    $script:ExpectedLength = @{
        40  = 7
        80  = 14
        128 = 21
        256 = 42
    }
}

Describe 'New-IAMRandomPassword' {

    Context 'Length generated per entropy level' {
        It 'Entropy 40 bits -> 7 characters' {
            (New-IAMRandomPassword -EntropyBits 40).Length | Should -Be 7
        }

        It 'Entropy 80 bits -> 14 characters' {
            (New-IAMRandomPassword -EntropyBits 80).Length | Should -Be 14
        }

        It 'Entropy 128 bits (default) -> 21 characters' {
            (New-IAMRandomPassword -EntropyBits 128).Length | Should -Be 21
        }

        It 'Entropy 256 bits -> 42 characters' {
            (New-IAMRandomPassword -EntropyBits 256).Length | Should -Be 42
        }

        It 'Calling without a parameter uses 128 bits by default' {
            (New-IAMRandomPassword).Length | Should -Be 21
        }
    }

    Context 'Active Directory complexity compliance' {
        BeforeAll {
            $script:Password = New-IAMRandomPassword -EntropyBits 128
        }

        It 'Contains at least one uppercase letter from the charset' {
            $script:Password | Should -Match "[$($script:Upper)]"
        }

        It 'Contains at least one lowercase letter from the charset' {
            $script:Password | Should -Match "[$($script:Lower)]"
        }

        It 'Contains at least one digit from the charset' {
            $script:Password | Should -Match "[$($script:Digits)]"
        }

        It 'Contains at least one special character from the charset' {
            $script:Password | Should -Match '[!@#$%^&*()\-_=+]'
        }

        It 'Contains only characters from the allowed charset' {
            $script:Password | Should -Match "^[$($script:Upper)$($script:Lower)$($script:Digits)!@#\$%\^&\*\(\)\-_=\+]+$"
        }
    }

    Context 'Ambiguous characters excluded from the charset' {
        It 'Does not generate the character 0 (zero)' {
            1..50 | ForEach-Object { New-IAMRandomPassword -EntropyBits 128 } |
                ForEach-Object { $_ | Should -Not -Match '0' }
        }

        It 'Does not generate the character 1 (one)' {
            1..50 | ForEach-Object { New-IAMRandomPassword -EntropyBits 128 } |
                ForEach-Object { $_ | Should -Not -Match '1' }
        }
    }

    Context 'Randomness' {
        It 'Two successive calls produce different passwords' {
            $p1 = New-IAMRandomPassword -EntropyBits 128
            $p2 = New-IAMRandomPassword -EntropyBits 128
            $p1 | Should -Not -Be $p2
        }
    }

    Context 'Parameter validation' {
        It 'Throws an error if EntropyBits is less than 40' {
            { New-IAMRandomPassword -EntropyBits 39 } | Should -Throw
        }

        It 'Throws an error if EntropyBits is greater than 512' {
            { New-IAMRandomPassword -EntropyBits 513 } | Should -Throw
        }
    }
}

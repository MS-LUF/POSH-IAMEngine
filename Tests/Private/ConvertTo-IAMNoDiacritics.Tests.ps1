BeforeAll {
    . "$PSScriptRoot\..\..\Private\ConvertTo-IAMNoDiacritics.ps1"
}

Describe 'ConvertTo-IAMNoDiacritics' {

    Context 'Removing common accents' {
        It "Removes the acute accent: é -> e" {
            ConvertTo-IAMNoDiacritics -String 'éléphant' | Should -Be 'elephant'
        }

        It "Removes the grave accent: à -> a" {
            ConvertTo-IAMNoDiacritics -String 'à' | Should -Be 'a'
        }

        It "Removes the umlaut: ü -> u" {
            ConvertTo-IAMNoDiacritics -String 'über' | Should -Be 'uber'
        }

        It "Removes the cedilla: ç -> c" {
            ConvertTo-IAMNoDiacritics -String 'façon' | Should -Be 'facon'
        }

        It "Removes the tilde: ñ -> n" {
            ConvertTo-IAMNoDiacritics -String 'señor' | Should -Be 'senor'
        }

        It "Removes the umlaut on e: ë -> e" {
            ConvertTo-IAMNoDiacritics -String 'Noël' | Should -Be 'Noel'
        }

        It 'Handles a string with several types of diacritics' {
            ConvertTo-IAMNoDiacritics -String 'Élodie Périer' | Should -Be 'Elodie Perier'
        }

        It 'Handles a string with a circumflex accent: â -> a' {
            ConvertTo-IAMNoDiacritics -String 'château' | Should -Be 'chateau'
        }
    }

    Context 'Strings without diacritics' {
        It 'Leaves an ASCII string unchanged' {
            ConvertTo-IAMNoDiacritics -String 'hello-world' | Should -Be 'hello-world'
        }

        It 'Leaves digits and special characters unchanged' {
            ConvertTo-IAMNoDiacritics -String 'n-ab123!' | Should -Be 'n-ab123!'
        }

        It 'Returns an unchanged empty string' {
            ConvertTo-IAMNoDiacritics -String '' | Should -Be ''
        }

        It 'Preserves case' {
            ConvertTo-IAMNoDiacritics -String 'DUPONT' | Should -Be 'DUPONT'
        }
    }
}

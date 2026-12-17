BeforeAll {
    . "$PSScriptRoot\..\..\Private\ConvertTo-IAMNoDiacritics.ps1"

    # Accented characters are built from their code points so this file stays ASCII
    # (Windows PowerShell 5.1 reads BOM-less UTF-8 files as ANSI).
    $script:eAcute     = [char]0x00E9   # e acute
    $script:capEAcute  = [char]0x00C9   # E acute
    $script:aGrave     = [char]0x00E0   # a grave
    $script:uUmlaut    = [char]0x00FC   # u umlaut
    $script:cCedilla   = [char]0x00E7   # c cedilla
    $script:nTilde     = [char]0x00F1   # n tilde
    $script:eUmlaut    = [char]0x00EB   # e umlaut
    $script:aCircumflex = [char]0x00E2  # a circumflex
}

Describe 'ConvertTo-IAMNoDiacritics' {

    Context 'Removing common accents' {
        It 'Removes the acute accent: e acute -> e' {
            ConvertTo-IAMNoDiacritics -String "$($eAcute)l$($eAcute)phant" | Should -Be 'elephant'
        }

        It 'Removes the grave accent: a grave -> a' {
            ConvertTo-IAMNoDiacritics -String "$aGrave" | Should -Be 'a'
        }

        It 'Removes the umlaut: u umlaut -> u' {
            ConvertTo-IAMNoDiacritics -String "$($uUmlaut)ber" | Should -Be 'uber'
        }

        It 'Removes the cedilla: c cedilla -> c' {
            ConvertTo-IAMNoDiacritics -String "fa$($cCedilla)on" | Should -Be 'facon'
        }

        It 'Removes the tilde: n tilde -> n' {
            ConvertTo-IAMNoDiacritics -String "se$($nTilde)or" | Should -Be 'senor'
        }

        It 'Removes the umlaut on e: e umlaut -> e' {
            ConvertTo-IAMNoDiacritics -String "No$($eUmlaut)l" | Should -Be 'Noel'
        }

        It 'Handles a string with several types of diacritics' {
            ConvertTo-IAMNoDiacritics -String "$($capEAcute)lodie P$($eAcute)rier" | Should -BeExactly 'Elodie Perier'
        }

        It 'Handles a string with a circumflex accent: a circumflex -> a' {
            ConvertTo-IAMNoDiacritics -String "ch$($aCircumflex)teau" | Should -Be 'chateau'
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

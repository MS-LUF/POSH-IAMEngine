BeforeAll {
    . "$PSScriptRoot\..\..\Private\Resolve-IAMConfigProfiles.ps1"
}

Describe 'Resolve-IAMConfigProfiles' {

    # -----------------------------------------------------------------------
    Context 'Simple format — ActiveDirectory key at the root level' {
        BeforeAll {
            $json = '{ "ActiveDirectory": { "DefaultOU": "OU=Test,DC=test,DC=local", "Parameters": {} } }'
            $script:SimpleConfig = $json | ConvertFrom-Json
        }

        It 'Returns a hashtable object' {
            $result = Resolve-IAMConfigProfiles -Config $script:SimpleConfig -ConfigPath 'test.json'
            $result | Should -BeOfType [hashtable]
        }

        It 'The hashtable contains a Default entry' {
            $result = Resolve-IAMConfigProfiles -Config $script:SimpleConfig -ConfigPath 'test.json'
            $result.ContainsKey('Default') | Should -BeTrue
        }

        It 'The Default profile contains the original ActiveDirectory section' {
            $result = Resolve-IAMConfigProfiles -Config $script:SimpleConfig -ConfigPath 'test.json'
            $result['Default'].ActiveDirectory | Should -Not -BeNullOrEmpty
        }
    }

    # -----------------------------------------------------------------------
    Context 'Multi-profile format — named keys at the root level' {
        BeforeAll {
            $json = @'
{
  "Default": { "ActiveDirectory": { "DefaultOU": "OU=Users,DC=test,DC=local",  "Parameters": {} } },
  "Admin0":  { "ActiveDirectory": { "DefaultOU": "OU=Admins,DC=test,DC=local", "Parameters": {} } }
}
'@
            $script:MultiConfig = $json | ConvertFrom-Json
        }

        It 'Returns a hashtable with as many entries as valid profiles' {
            $result = Resolve-IAMConfigProfiles -Config $script:MultiConfig -ConfigPath 'test.json'
            $result.Count | Should -Be 2
        }

        It 'All profile names are present in the hashtable' {
            $result = Resolve-IAMConfigProfiles -Config $script:MultiConfig -ConfigPath 'test.json'
            $result.ContainsKey('Default') | Should -BeTrue
            $result.ContainsKey('Admin0')  | Should -BeTrue
        }

        It 'Each profile exposes its own ActiveDirectory section' {
            $result = Resolve-IAMConfigProfiles -Config $script:MultiConfig -ConfigPath 'test.json'
            $result['Default'].ActiveDirectory.DefaultOU | Should -Be 'OU=Users,DC=test,DC=local'
            $result['Admin0'].ActiveDirectory.DefaultOU  | Should -Be 'OU=Admins,DC=test,DC=local'
        }
    }

    # -----------------------------------------------------------------------
    Context 'Invalid config — no profile with an ActiveDirectory section' {
        It 'Throws an exception if no valid profile is found' {
            $config = '{ "SectionSansAD": {} }' | ConvertFrom-Json
            { Resolve-IAMConfigProfiles -Config $config -ConfigPath 'test.json' } | Should -Throw
        }
    }

    # -----------------------------------------------------------------------
    Context 'Multi-profile format — profile without ActiveDirectory is skipped' {
        It 'Skips profiles lacking an ActiveDirectory section' {
            $json = @'
{
  "Default": { "ActiveDirectory": { "Parameters": {} } },
  "SansAD":  { "AutreSection": {} }
}
'@
            $config = $json | ConvertFrom-Json
            $result = Resolve-IAMConfigProfiles -Config $config -ConfigPath 'test.json'
            $result.Count          | Should -Be 1
            $result.ContainsKey('Default') | Should -BeTrue
            $result.ContainsKey('SansAD')  | Should -BeFalse
        }
    }

    # -----------------------------------------------------------------------
    Context 'Case-insensitivity of profile keys' {
        It 'ContainsKey is case-insensitive' {
            $json = '{ "Admin0": { "ActiveDirectory": { "Parameters": {} } } }' | ConvertFrom-Json
            $result = Resolve-IAMConfigProfiles -Config $json -ConfigPath 'test.json'
            $result.ContainsKey('admin0') | Should -BeTrue
            $result.ContainsKey('ADMIN0') | Should -BeTrue
            $result.ContainsKey('Admin0') | Should -BeTrue
        }
    }

}

BeforeAll {
    . "$PSScriptRoot\..\Stubs\ActiveDirectory.Stubs.ps1"
    . "$PSScriptRoot\..\..\Private\ConvertTo-IAMNoDiacritics.ps1"
    . "$PSScriptRoot\..\..\Private\Limit-IAMFieldLength.ps1"
    . "$PSScriptRoot\..\..\Private\Resolve-IAMTemplate.ps1"
    . "$PSScriptRoot\..\..\Private\Invoke-IAMValueRule.ps1"
    . "$PSScriptRoot\..\..\Private\Find-IAMIdentityCollision.ps1"
    . "$PSScriptRoot\..\..\Private\Get-IAMADIdentityEntry.ps1"
    . "$PSScriptRoot\..\..\Private\New-IAMRandomPassword.ps1"
    . "$PSScriptRoot\..\..\Private\Resolve-IAMConfigProfiles.ps1"
    . "$PSScriptRoot\..\..\Private\Test-IAMEventLogSourceExists.ps1"
    . "$PSScriptRoot\..\..\Private\Write-IAMFileLogEntry.ps1"
    . "$PSScriptRoot\..\..\Private\Write-IAMEventLogEntry.ps1"
    . "$PSScriptRoot\..\..\Private\Write-IAMLog.ps1"
    . "$PSScriptRoot\..\..\Public\Set-CustomADUser.ps1"
}

Describe 'Set-CustomADUser' {

    BeforeAll {
        $script:ConfigPath = Join-Path $TestDrive 'config.json'
        $script:CsvPath    = Join-Path $TestDrive 'users.csv'

        # Config with OtherAttributes: telephoneNumber (Field) + extensionAttribute1 (Static)
        @'
{
  "ActiveDirectory": {
    "DefaultOU": "OU=Users,DC=test,DC=local",
    "PasswordPolicy": { "EntropyBits": 40 },
    "Parameters": {
      "Name":           { "Enabled": true,  "ValueRule": { "Type": "Template", "Template": "{Prenom} {Nom}", "Transforms": [] } },
      "SamAccountName": { "Enabled": true,  "ValueRule": { "Type": "Template", "Template": "{Prenom}.{Nom}", "Transforms": ["ToLower", "RemoveSpaces"] } },
      "GivenName":      { "Enabled": true,  "ValueRule": { "Type": "Field",    "Field": "Prenom",            "Transforms": [] } },
      "Surname":        { "Enabled": true,  "ValueRule": { "Type": "Field",    "Field": "Nom",               "Transforms": [] } },
      "Path":           { "Enabled": true,  "ValueRule": { "Type": "Static",   "Value": "OU=Arch,DC=test,DC=local" } }
    },
    "OtherAttributes": {
      "telephoneNumber":     { "Enabled": true, "ValueRule": { "Type": "Field",  "Field": "Telephone",  "Transforms": [] } },
      "extensionAttribute1": { "Enabled": true, "ValueRule": { "Type": "Static", "Value": "IAMENGINE" } }
    }
  }
}
'@ | Set-Content $script:ConfigPath -Encoding UTF8

        "Prenom;Nom;Telephone`njean;dupont;+33123456701" |
            Set-Content $script:CsvPath -Encoding UTF8
    }

    # -----------------------------------------------------------------------
    Context 'Successful update' {
        BeforeAll {
            Mock 'Get-ADUser' {
                [PSCustomObject]@{
                    SamAccountName    = 'jean.dupont'
                    telephoneNumber   = $null
                    extensionAttribute1 = $null
                }
            }
            Mock 'Set-ADUser' {
                [PSCustomObject]@{ SamAccountName = 'jean.dupont'; ObjectClass = 'user' }
            }
        }

        It 'Returns an object with Status = Updated' {
            $result = Set-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath
            $result.Status | Should -Be 'Updated'
        }

        It 'SamAccountName is correct in the result object' {
            $result = Set-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath
            $result.SamAccountName | Should -Be 'jean.dupont'
        }

        It 'Calls Set-ADUser once' {
            Set-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath | Out-Null
            Should -Invoke 'Set-ADUser' -Times 1 -Exactly
        }

        It 'Uses SamAccountName as -Identity' {
            Set-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath | Out-Null
            Should -Invoke 'Set-ADUser' -Times 1 -ParameterFilter {
                $Identity -eq 'jean.dupont'
            }
        }

        It 'ADUser is null without -PassThru' {
            $result = Set-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath
            $result.ADUser | Should -BeNullOrEmpty
        }

        It 'ADUser is populated with -PassThru' {
            $result = Set-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath -PassThru
            $result.ADUser | Should -Not -BeNullOrEmpty
        }
    }

    # -----------------------------------------------------------------------
    Context 'Parameters excluded from Set-ADUser' {
        BeforeAll {
            Mock 'Get-ADUser' {
                [PSCustomObject]@{ SamAccountName = 'jean.dupont'; telephoneNumber = $null; extensionAttribute1 = $null }
            }
            Mock 'Set-ADUser' {
                [PSCustomObject]@{ SamAccountName = 'jean.dupont'; ObjectClass = 'user' }
            }
        }

        It 'Name is not passed to Set-ADUser' {
            Set-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath | Out-Null
            Should -Invoke 'Set-ADUser' -Times 1 -ParameterFilter {
                -not $PSBoundParameters.ContainsKey('Name')
            }
        }

        It 'Path is not passed to Set-ADUser' {
            Set-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath | Out-Null
            Should -Invoke 'Set-ADUser' -Times 1 -ParameterFilter {
                -not $PSBoundParameters.ContainsKey('Path')
            }
        }

        It 'SamAccountName is not passed as a modification parameter' {
            Set-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath | Out-Null
            Should -Invoke 'Set-ADUser' -Times 1 -ParameterFilter {
                -not $PSBoundParameters.ContainsKey('SamAccountName')
            }
        }
    }

    # -----------------------------------------------------------------------
    Context 'OtherAttributes routing - attribute absent on the account -> -Add' {
        BeforeAll {
            Mock 'Get-ADUser' {
                [PSCustomObject]@{
                    SamAccountName      = 'jean.dupont'
                    telephoneNumber     = $null      # absent -> -Add
                    extensionAttribute1 = $null      # absent -> -Add
                }
            }
            Mock 'Set-ADUser' {
                [PSCustomObject]@{ SamAccountName = 'jean.dupont'; ObjectClass = 'user' }
            }
        }

        It 'Calls Set-ADUser with -Add containing telephoneNumber' {
            Set-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath | Out-Null
            Should -Invoke 'Set-ADUser' -Times 1 -ParameterFilter {
                $Add -is [hashtable] -and $Add.ContainsKey('telephoneNumber')
            }
        }

        It 'Calls Set-ADUser with -Add containing extensionAttribute1' {
            Set-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath | Out-Null
            Should -Invoke 'Set-ADUser' -Times 1 -ParameterFilter {
                $Add -is [hashtable] -and $Add.ContainsKey('extensionAttribute1')
            }
        }

        It 'Does not call Set-ADUser with -Replace when all attributes are absent' {
            Set-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath | Out-Null
            Should -Invoke 'Set-ADUser' -Times 1 -ParameterFilter {
                -not $PSBoundParameters.ContainsKey('Replace')
            }
        }
    }

    # -----------------------------------------------------------------------
    Context 'OtherAttributes routing - attribute present on the account -> -Replace' {
        BeforeAll {
            Mock 'Get-ADUser' {
                [PSCustomObject]@{
                    SamAccountName      = 'jean.dupont'
                    telephoneNumber     = '+33000000000'   # present -> -Replace
                    extensionAttribute1 = 'OLD'            # present -> -Replace
                }
            }
            Mock 'Set-ADUser' {
                [PSCustomObject]@{ SamAccountName = 'jean.dupont'; ObjectClass = 'user' }
            }
        }

        It 'Calls Set-ADUser with -Replace containing telephoneNumber' {
            Set-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath | Out-Null
            Should -Invoke 'Set-ADUser' -Times 1 -ParameterFilter {
                $Replace -is [hashtable] -and $Replace.ContainsKey('telephoneNumber')
            }
        }

        It 'Calls Set-ADUser with -Replace containing the new value' {
            Set-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath | Out-Null
            Should -Invoke 'Set-ADUser' -Times 1 -ParameterFilter {
                $Replace -is [hashtable] -and $Replace['telephoneNumber'] -eq '+33123456701'
            }
        }

        It 'Does not call Set-ADUser with -Add when all attributes are present' {
            Set-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath | Out-Null
            Should -Invoke 'Set-ADUser' -Times 1 -ParameterFilter {
                -not $PSBoundParameters.ContainsKey('Add')
            }
        }
    }

    # -----------------------------------------------------------------------
    Context 'OtherAttributes routing - mixed case (some present, some absent)' {
        BeforeAll {
            Mock 'Get-ADUser' {
                [PSCustomObject]@{
                    SamAccountName      = 'jean.dupont'
                    telephoneNumber     = $null            # absent -> -Add
                    extensionAttribute1 = 'OLD'            # present -> -Replace
                }
            }
            Mock 'Set-ADUser' {
                [PSCustomObject]@{ SamAccountName = 'jean.dupont'; ObjectClass = 'user' }
            }
        }

        It 'Calls Set-ADUser with -Add for the absent attribute' {
            Set-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath | Out-Null
            Should -Invoke 'Set-ADUser' -Times 1 -ParameterFilter {
                $Add -is [hashtable] -and $Add.ContainsKey('telephoneNumber')
            }
        }

        It 'Calls Set-ADUser with -Replace for the present attribute' {
            Set-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath | Out-Null
            Should -Invoke 'Set-ADUser' -Times 1 -ParameterFilter {
                $Replace -is [hashtable] -and $Replace.ContainsKey('extensionAttribute1')
            }
        }
    }

    # -----------------------------------------------------------------------
    Context 'Get-ADUser call with -Properties' {
        BeforeAll {
            Mock 'Get-ADUser' {
                [PSCustomObject]@{ SamAccountName = 'jean.dupont'; telephoneNumber = $null; extensionAttribute1 = $null }
            }
            Mock 'Set-ADUser' {
                [PSCustomObject]@{ SamAccountName = 'jean.dupont'; ObjectClass = 'user' }
            }
        }

        It 'Calls Get-ADUser with -Properties including the OtherAttributes names' {
            Set-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath | Out-Null
            Should -Invoke 'Get-ADUser' -Times 1 -ParameterFilter {
                $Properties -contains 'telephoneNumber' -and
                $Properties -contains 'extensionAttribute1'
            }
        }
    }

    # -----------------------------------------------------------------------
    Context 'Account not found' {
        BeforeAll {
            Mock 'Get-ADUser' { return $null }
            Mock 'Set-ADUser' {}
        }

        It 'Returns an object with Status = NotFound' {
            $result = Set-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath -ErrorAction SilentlyContinue
            $result.Status | Should -Be 'NotFound'
        }

        It 'Does not call Set-ADUser' {
            Set-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath -ErrorAction SilentlyContinue | Out-Null
            Should -Invoke 'Set-ADUser' -Times 0
        }

        It 'Writes a non-terminating error' {
            $errors = @()
            Set-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath `
                -ErrorAction SilentlyContinue -ErrorVariable errors | Out-Null
            $errors.Count | Should -BeGreaterThan 0
        }

        It 'The error message mentions the SamAccountName' {
            $result = Set-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath -ErrorAction SilentlyContinue
            $result.Error | Should -Match 'jean.dupont'
        }
    }

    # -----------------------------------------------------------------------
    Context 'WhatIf mode' {
        BeforeAll {
            Mock 'Get-ADUser' {
                [PSCustomObject]@{ SamAccountName = 'jean.dupont'; telephoneNumber = $null; extensionAttribute1 = $null }
            }
            Mock 'Set-ADUser' {}
        }

        It 'Returns an object with Status = WhatIf' {
            $result = Set-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath `
                -WhatIf -InformationAction SilentlyContinue
            $result.Status | Should -Be 'WhatIf'
        }

        It 'Does not call Set-ADUser' {
            Set-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath `
                -WhatIf -InformationAction SilentlyContinue | Out-Null
            Should -Invoke 'Set-ADUser' -Times 0
        }
    }

    # -----------------------------------------------------------------------
    Context 'Set-ADUser failure' {
        BeforeAll {
            Mock 'Get-ADUser' {
                [PSCustomObject]@{ SamAccountName = 'jean.dupont'; telephoneNumber = $null; extensionAttribute1 = $null }
            }
            Mock 'Set-ADUser' { throw 'Simulated LDAP error' }
        }

        It 'Returns an object with Status = Failed' {
            $result = Set-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath -ErrorAction SilentlyContinue
            $result.Status | Should -Be 'Failed'
        }

        It 'Error contains the exception message' {
            $result = Set-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath -ErrorAction SilentlyContinue
            $result.Error | Should -Match 'Simulated LDAP error'
        }
    }

    # -----------------------------------------------------------------------
    Context 'Processing multiple users' {
        BeforeAll {
            "Prenom;Nom;Telephone`njean;dupont;+33123456701`nmarie;martin;+33123456702" |
                Set-Content (Join-Path $TestDrive 'multi.csv') -Encoding UTF8

            Mock 'Get-ADUser' {
                [PSCustomObject]@{ SamAccountName = $null; telephoneNumber = $null; extensionAttribute1 = $null }
            }
            Mock 'Set-ADUser' {
                [PSCustomObject]@{ SamAccountName = $Identity; ObjectClass = 'user' }
            }
        }

        It 'Returns as many objects as users in the CSV' {
            $results = Set-CustomADUser -ConfigPath $script:ConfigPath `
                -CsvPath (Join-Path $TestDrive 'multi.csv')
            $results.Count | Should -Be 2
        }

        It 'Calls Set-ADUser once per user' {
            Set-CustomADUser -ConfigPath $script:ConfigPath `
                -CsvPath (Join-Path $TestDrive 'multi.csv') | Out-Null
            Should -Invoke 'Set-ADUser' -Times 2 -Exactly
        }
    }

    # -----------------------------------------------------------------------
    Context 'Loading errors' {
        It 'Throws a terminating error if ConfigPath does not exist' {
            { Set-CustomADUser -ConfigPath 'C:\inexistant\config.json' -CsvPath $script:CsvPath } |
                Should -Throw
        }

        It 'Throws a terminating error if CsvPath does not exist' {
            { Set-CustomADUser -ConfigPath $script:ConfigPath -CsvPath 'C:\inexistant\users.csv' } |
                Should -Throw
        }

        It 'Throws a terminating error if the JSON is invalid' {
            $badConfig = Join-Path $TestDrive 'bad.json'
            'this is not json {{{' | Set-Content $badConfig -Encoding UTF8
            { Set-CustomADUser -ConfigPath $badConfig -CsvPath $script:CsvPath } | Should -Throw
        }

        It 'Throws a terminating error if the ActiveDirectory section is missing' {
            $noAdConfig = Join-Path $TestDrive 'noad.json'
            '{ "Other": {} }' | Set-Content $noAdConfig -Encoding UTF8
            { Set-CustomADUser -ConfigPath $noAdConfig -CsvPath $script:CsvPath } | Should -Throw
        }
    }

    # -----------------------------------------------------------------------
    Context 'Role management' {
        BeforeAll {
            $script:RolesConfigPath = Join-Path $TestDrive 'roles-config.json'
            # Multi-profile config:
            #   Default - template n-{Prenom}.{Nom}
            #   Admin0  - template a0-{Prenom}.{Nom}, OtherAttributes.telephoneNumber
            #   Admin1  - template a1-{Prenom}.{Nom}
            @'
{
  "Default": {
    "ActiveDirectory": {
      "DefaultOU": "OU=Users,DC=test,DC=local",
      "Parameters": {
        "Name":           { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom} {Nom}", "Transforms": [] } },
        "SamAccountName": { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "n-{Prenom}.{Nom}", "Transforms": ["ToLower","RemoveSpaces"] } },
        "GivenName":      { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Prenom", "Transforms": [] } },
        "Surname":        { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Nom",    "Transforms": [] } }
      }
    }
  },
  "Admin0": {
    "ActiveDirectory": {
      "DefaultOU": "OU=Admins,DC=test,DC=local",
      "Parameters": {
        "Name":           { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom} {Nom}", "Transforms": [] } },
        "SamAccountName": { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "a0-{Prenom}.{Nom}", "Transforms": ["ToLower","RemoveSpaces"] } },
        "GivenName":      { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Prenom", "Transforms": [] } },
        "Surname":        { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Nom",    "Transforms": [] } }
      },
      "OtherAttributes": {
        "telephoneNumber": { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Telephone", "Transforms": [] } }
      }
    }
  },
  "Admin1": {
    "ActiveDirectory": {
      "DefaultOU": "OU=SuperAdmins,DC=test,DC=local",
      "Parameters": {
        "Name":           { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom} {Nom}", "Transforms": [] } },
        "SamAccountName": { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "a1-{Prenom}.{Nom}", "Transforms": ["ToLower","RemoveSpaces"] } },
        "GivenName":      { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Prenom", "Transforms": [] } },
        "Surname":        { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Nom",    "Transforms": [] } }
      }
    }
  }
}
'@ | Set-Content $script:RolesConfigPath -Encoding UTF8
        }

        Context 'Single role - uses the specified profile' {
            BeforeAll {
                "Prenom;Nom;Roles`nJean;Dupont;Admin0" |
                    Set-Content (Join-Path $TestDrive 'roles-single.csv') -Encoding UTF8
                Mock 'Get-ADUser' {
                    [PSCustomObject]@{ SamAccountName = 'a0-jean.dupont'; telephoneNumber = $null }
                }
                Mock 'Set-ADUser' {
                    [PSCustomObject]@{ SamAccountName = $Identity; ObjectClass = 'user' }
                }
            }

            It 'Returns an object with Status = Updated' {
                $result = Set-CustomADUser -ConfigPath $script:RolesConfigPath `
                    -CsvPath (Join-Path $TestDrive 'roles-single.csv')
                $result.Status | Should -Be 'Updated'
            }

            It 'The Role property contains the name of the role used' {
                $result = Set-CustomADUser -ConfigPath $script:RolesConfigPath `
                    -CsvPath (Join-Path $TestDrive 'roles-single.csv')
                $result.Role | Should -Be 'Admin0'
            }

            It 'SamAccountName is resolved via the Admin0 profile template' {
                $result = Set-CustomADUser -ConfigPath $script:RolesConfigPath `
                    -CsvPath (Join-Path $TestDrive 'roles-single.csv')
                $result.SamAccountName | Should -Be 'a0-jean.dupont'
            }

            It 'Set-ADUser is called exactly once' {
                Set-CustomADUser -ConfigPath $script:RolesConfigPath `
                    -CsvPath (Join-Path $TestDrive 'roles-single.csv') | Out-Null
                Should -Invoke 'Set-ADUser' -Times 1 -Exactly
            }
        }

        Context 'Multiple roles - one account updated per role' {
            BeforeAll {
                "Prenom;Nom;Roles`nJean;Dupont;Admin0,Admin1" |
                    Set-Content (Join-Path $TestDrive 'roles-multi.csv') -Encoding UTF8
                Mock 'Get-ADUser' {
                    [PSCustomObject]@{ SamAccountName = $null; telephoneNumber = $null }
                }
                Mock 'Set-ADUser' {
                    [PSCustomObject]@{ SamAccountName = $Identity; ObjectClass = 'user' }
                }
            }

            It 'Returns 2 result objects for 1 CSV row with 2 roles' {
                $results = Set-CustomADUser -ConfigPath $script:RolesConfigPath `
                    -CsvPath (Join-Path $TestDrive 'roles-multi.csv')
                $results.Count | Should -Be 2
            }

            It 'Calls Set-ADUser once per role' {
                Set-CustomADUser -ConfigPath $script:RolesConfigPath `
                    -CsvPath (Join-Path $TestDrive 'roles-multi.csv') | Out-Null
                Should -Invoke 'Set-ADUser' -Times 2 -Exactly
            }
        }

        Context 'Empty Roles column - uses the Default profile' {
            BeforeAll {
                "Prenom;Nom;Roles`nJean;Dupont;" |
                    Set-Content (Join-Path $TestDrive 'roles-empty.csv') -Encoding UTF8
                Mock 'Get-ADUser' {
                    [PSCustomObject]@{ SamAccountName = 'n-jean.dupont' }
                }
                Mock 'Set-ADUser' {
                    [PSCustomObject]@{ SamAccountName = $Identity; ObjectClass = 'user' }
                }
            }

            It 'Role = Default when the Roles column is empty' {
                $result = Set-CustomADUser -ConfigPath $script:RolesConfigPath `
                    -CsvPath (Join-Path $TestDrive 'roles-empty.csv')
                $result.Role | Should -Be 'Default'
            }
        }

        Context 'Roles column absent from the CSV - uses the Default profile' {
            BeforeAll {
                "Prenom;Nom`nJean;Dupont" |
                    Set-Content (Join-Path $TestDrive 'roles-no-col.csv') -Encoding UTF8
                Mock 'Get-ADUser' {
                    [PSCustomObject]@{ SamAccountName = 'n-jean.dupont' }
                }
                Mock 'Set-ADUser' {
                    [PSCustomObject]@{ SamAccountName = $Identity; ObjectClass = 'user' }
                }
            }

            It 'Role = Default when the Roles column is absent from the CSV' {
                $result = Set-CustomADUser -ConfigPath $script:RolesConfigPath `
                    -CsvPath (Join-Path $TestDrive 'roles-no-col.csv')
                $result.Role | Should -Be 'Default'
            }
        }

        Context 'Unknown role - non-terminating error, row skipped' {
            BeforeAll {
                "Prenom;Nom;Roles`nJean;Dupont;RoleInconnu" |
                    Set-Content (Join-Path $TestDrive 'roles-unknown.csv') -Encoding UTF8
                Mock 'Get-ADUser' { return $null }
                Mock 'Set-ADUser' { }
            }

            It 'Writes a non-terminating error for an unknown role' {
                $errors = @()
                Set-CustomADUser -ConfigPath $script:RolesConfigPath `
                    -CsvPath (Join-Path $TestDrive 'roles-unknown.csv') `
                    -ErrorAction SilentlyContinue -ErrorVariable errors | Out-Null
                $errors.Count | Should -BeGreaterThan 0
            }

            It 'Set-ADUser is not called for an unknown role' {
                Set-CustomADUser -ConfigPath $script:RolesConfigPath `
                    -CsvPath (Join-Path $TestDrive 'roles-unknown.csv') `
                    -ErrorAction SilentlyContinue | Out-Null
                Should -Invoke 'Set-ADUser' -Times 0
            }
        }

        Context 'Role name case-insensitivity' {
            BeforeAll {
                "Prenom;Nom;Roles`nJean;Dupont;admin0" |
                    Set-Content (Join-Path $TestDrive 'roles-lowercase.csv') -Encoding UTF8
                Mock 'Get-ADUser' {
                    [PSCustomObject]@{ SamAccountName = 'a0-jean.dupont'; telephoneNumber = $null }
                }
                Mock 'Set-ADUser' {
                    [PSCustomObject]@{ SamAccountName = $Identity; ObjectClass = 'user' }
                }
            }

            It 'Lowercase admin0 matches the Admin0 profile in the JSON' {
                $result = Set-CustomADUser -ConfigPath $script:RolesConfigPath `
                    -CsvPath (Join-Path $TestDrive 'roles-lowercase.csv')
                $result.Status | Should -Be 'Updated'
            }
        }

        Context 'Get-ADUser -Properties matched to the active profile' {
            BeforeAll {
                "Prenom;Nom;Telephone;Roles`nJean;Dupont;+33123456701;Admin0" |
                    Set-Content (Join-Path $TestDrive 'roles-props.csv') -Encoding UTF8
                Mock 'Get-ADUser' {
                    [PSCustomObject]@{ SamAccountName = 'a0-jean.dupont'; telephoneNumber = $null }
                }
                Mock 'Set-ADUser' {
                    [PSCustomObject]@{ SamAccountName = $Identity; ObjectClass = 'user' }
                }
            }

            It 'Get-ADUser is called with the Admin0 profile OtherAttributes in -Properties' {
                Set-CustomADUser -ConfigPath $script:RolesConfigPath `
                    -CsvPath (Join-Path $TestDrive 'roles-props.csv') | Out-Null
                Should -Invoke 'Get-ADUser' -Times 1 -ParameterFilter {
                    $Properties -contains 'telephoneNumber'
                }
            }
        }
    }

    # -----------------------------------------------------------------------
    Context 'Advanced security parameters' {
        BeforeAll {
            $script:SecConfigPath = Join-Path $TestDrive 'sec-config.json'
            @'
{
  "ActiveDirectory": {
    "DefaultOU": "OU=Users,DC=test,DC=local",
    "Parameters": {
      "Name":                    { "Enabled": true,  "ValueRule": { "Type": "Template", "Template": "{Prenom} {Nom}", "Transforms": [] } },
      "SamAccountName":          { "Enabled": true,  "ValueRule": { "Type": "Template", "Template": "{Prenom}.{Nom}", "Transforms": ["ToLower","RemoveSpaces"] } },
      "GivenName":               { "Enabled": true,  "ValueRule": { "Type": "Field",    "Field": "Prenom",           "Transforms": [] } },
      "Surname":                 { "Enabled": true,  "ValueRule": { "Type": "Field",    "Field": "Nom",              "Transforms": [] } },
      "AccountNotDelegated":     { "Enabled": true,  "ValueRule": { "Type": "Static",   "Value": true } },
      "SmartcardLogonRequired":  { "Enabled": true,  "ValueRule": { "Type": "Static",   "Value": true } },
      "CompoundIdentitySupported": { "Enabled": true, "ValueRule": { "Type": "Static",  "Value": true } },
      "KerberosEncryptionType":  { "Enabled": true,  "ValueRule": { "Type": "Static",   "Value": "AES256" } },
      "AuthenticationPolicy":    { "Enabled": true,  "ValueRule": { "Type": "Static",   "Value": "MyAuthPolicy" } },
      "AuthenticationPolicySilo": { "Enabled": true, "ValueRule": { "Type": "Static",   "Value": "MyAuthPolicySilo" } }
    }
  }
}
'@ | Set-Content $script:SecConfigPath -Encoding UTF8

            "Prenom;Nom`nJean;Dupont" |
                Set-Content (Join-Path $TestDrive 'sec-users.csv') -Encoding UTF8

            Mock 'Get-ADUser' {
                [PSCustomObject]@{ SamAccountName = 'jean.dupont' }
            }
            Mock 'Set-ADUser' {
                [PSCustomObject]@{ SamAccountName = $Identity; ObjectClass = 'user' }
            }
        }

        It 'AccountNotDelegated = true is passed to Set-ADUser' {
            Set-CustomADUser -ConfigPath $script:SecConfigPath `
                -CsvPath (Join-Path $TestDrive 'sec-users.csv') | Out-Null
            Should -Invoke 'Set-ADUser' -Times 1 -ParameterFilter {
                $AccountNotDelegated -eq $true
            }
        }

        It 'SmartcardLogonRequired = true is passed to Set-ADUser' {
            Set-CustomADUser -ConfigPath $script:SecConfigPath `
                -CsvPath (Join-Path $TestDrive 'sec-users.csv') | Out-Null
            Should -Invoke 'Set-ADUser' -Times 1 -ParameterFilter {
                $SmartcardLogonRequired -eq $true
            }
        }

        It 'CompoundIdentitySupported = true is passed to Set-ADUser' {
            Set-CustomADUser -ConfigPath $script:SecConfigPath `
                -CsvPath (Join-Path $TestDrive 'sec-users.csv') | Out-Null
            Should -Invoke 'Set-ADUser' -Times 1 -ParameterFilter {
                $CompoundIdentitySupported -eq $true
            }
        }

        It 'KerberosEncryptionType = AES256 is passed to Set-ADUser' {
            Set-CustomADUser -ConfigPath $script:SecConfigPath `
                -CsvPath (Join-Path $TestDrive 'sec-users.csv') | Out-Null
            Should -Invoke 'Set-ADUser' -Times 1 -ParameterFilter {
                $KerberosEncryptionType -eq 'AES256'
            }
        }

        It 'AuthenticationPolicy = MyAuthPolicy is passed to Set-ADUser' {
            Set-CustomADUser -ConfigPath $script:SecConfigPath `
                -CsvPath (Join-Path $TestDrive 'sec-users.csv') | Out-Null
            Should -Invoke 'Set-ADUser' -Times 1 -ParameterFilter {
                $AuthenticationPolicy -eq 'MyAuthPolicy'
            }
        }

        It 'AuthenticationPolicySilo = MyAuthPolicySilo is passed to Set-ADUser' {
            Set-CustomADUser -ConfigPath $script:SecConfigPath `
                -CsvPath (Join-Path $TestDrive 'sec-users.csv') | Out-Null
            Should -Invoke 'Set-ADUser' -Times 1 -ParameterFilter {
                $AuthenticationPolicySilo -eq 'MyAuthPolicySilo'
            }
        }

        It 'A boolean value of false is passed through (not filtered out) to Set-ADUser' {
            $falseConfig = Join-Path $TestDrive 'false-config.json'
            @'
{
  "ActiveDirectory": {
    "DefaultOU": "OU=Users,DC=test,DC=local",
    "Parameters": {
      "Name":                   { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom} {Nom}", "Transforms": [] } },
      "SamAccountName":         { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom}.{Nom}", "Transforms": ["ToLower","RemoveSpaces"] } },
      "GivenName":              { "Enabled": true, "ValueRule": { "Type": "Field",    "Field": "Prenom",            "Transforms": [] } },
      "Surname":                { "Enabled": true, "ValueRule": { "Type": "Field",    "Field": "Nom",               "Transforms": [] } },
      "SmartcardLogonRequired": { "Enabled": true, "ValueRule": { "Type": "Static",   "Value": false } }
    }
  }
}
'@ | Set-Content $falseConfig -Encoding UTF8
            Set-CustomADUser -ConfigPath $falseConfig `
                -CsvPath (Join-Path $TestDrive 'sec-users.csv') | Out-Null
            Should -Invoke 'Set-ADUser' -Times 1 -ParameterFilter {
                $SmartcardLogonRequired -eq $false
            }
        }
    }

    # -----------------------------------------------------------------------
    Context 'FieldConstraints and MaxLength transform' {
        BeforeAll {
            $script:FcConfigPath = Join-Path $TestDrive 'fc-config.json'
            @'
{
  "ActiveDirectory": {
    "DefaultOU": "OU=Users,DC=test,DC=local",
    "FieldConstraints": {
      "NomEquipe": { "MaxLength": 5, "OnExceed": "Truncate" }
    },
    "Parameters": {
      "Name":           { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom} {Nom}", "Transforms": [] } },
      "SamAccountName": { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom}.{Nom}", "Transforms": ["ToLower", "RemoveSpaces", { "Type": "MaxLength", "Length": 8, "OnExceed": "Truncate" }] } },
      "Department":     { "Enabled": true, "ValueRule": { "Type": "Field",    "Field": "NomEquipe",         "Transforms": [] } }
    }
  }
}
'@ | Set-Content $script:FcConfigPath -Encoding UTF8

            $script:FcCsvPath = Join-Path $TestDrive 'fc-users.csv'
            "Prenom;Nom;NomEquipe`njean;dupont;Informatique" |
                Set-Content $script:FcCsvPath -Encoding UTF8

            Mock 'Get-ADUser' { [PSCustomObject]@{ SamAccountName = 'jean.dup' } }
            Mock 'Set-ADUser' { [PSCustomObject]@{ SamAccountName = 'jean.dup'; ObjectClass = 'user' } }
        }

        It 'Truncates a Field-type parameter per FieldConstraints (Truncate mode)' {
            Set-CustomADUser -ConfigPath $script:FcConfigPath -CsvPath $script:FcCsvPath | Out-Null
            Should -Invoke 'Set-ADUser' -Times 1 -ParameterFilter {
                $Department -eq 'Infor'
            }
        }

        It 'Truncates the resolved attribute value per an attribute-level MaxLength transform' {
            Set-CustomADUser -ConfigPath $script:FcConfigPath -CsvPath $script:FcCsvPath | Out-Null
            Should -Invoke 'Set-ADUser' -Times 1 -ParameterFilter {
                $Identity -eq 'jean.dup'
            }
        }

        It 'Writes a non-terminating error and skips the row when FieldConstraints OnExceed is Error and the field exceeds MaxLength' {
            $errCfg = Join-Path $TestDrive 'fc-error-field.json'
            @'
{
  "ActiveDirectory": {
    "DefaultOU": "OU=Users,DC=test,DC=local",
    "FieldConstraints": {
      "NomEquipe": { "MaxLength": 5, "OnExceed": "Error" }
    },
    "Parameters": {
      "Name":           { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom} {Nom}", "Transforms": [] } },
      "SamAccountName": { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom}.{Nom}", "Transforms": ["ToLower", "RemoveSpaces"] } },
      "Department":     { "Enabled": true, "ValueRule": { "Type": "Field",    "Field": "NomEquipe",         "Transforms": [] } }
    }
  }
}
'@ | Set-Content $errCfg -Encoding UTF8

            $resultErrors = @()
            $result = Set-CustomADUser -ConfigPath $errCfg -CsvPath $script:FcCsvPath -ErrorAction SilentlyContinue -ErrorVariable resultErrors
            $result | Should -BeNullOrEmpty
            $resultErrors.Count | Should -BeGreaterThan 0
            $resultErrors[0]    | Should -Match "CSV field 'NomEquipe'"
        }
    }
}

     # -----------------------------------------------------------------------
      Context 'ADGroupMember' {

          BeforeAll {
              $script:GrpAddConfigPath = Join-Path $TestDrive 'grp-add-config.json'
              @'
  {
    "ActiveDirectory": {
      "DefaultOU": "OU=Users,DC=test,DC=local",
      "Parameters": {
        "Name":           { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom} {Nom}", "Transforms":
  [] } },
        "SamAccountName": { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom}.{Nom}", "Transforms":
  ["ToLower","RemoveSpaces"] } },
        "GivenName":      { "Enabled": true, "ValueRule": { "Type": "Field",    "Field": "Prenom", "Transforms": [] } },
        "Surname":        { "Enabled": true, "ValueRule": { "Type": "Field",    "Field": "Nom",    "Transforms": [] } }
      },
      "ADGroupMember": {
        "Enabled": true,
        "Behavior": "add",
        "Membership": [
          { "ValueRule": { "Type": "Static", "Value": "GRP-TEST-1" } },
          { "ValueRule": { "Type": "Static", "Value": "GRP-TEST-2" } }
        ]
      }
    }
  }
'@ | Set-Content $script:GrpAddConfigPath -Encoding UTF8

              "Prenom;Nom`njean;dupont" |
                  Set-Content (Join-Path $TestDrive 'grp-users.csv') -Encoding UTF8
          }

          Context 'ADGroupMember section disabled or absent' {
              BeforeAll {
                  $noGrpCfg = Join-Path $TestDrive 'no-grp-config.json'
                  @'
  {
    "ActiveDirectory": {
      "DefaultOU": "OU=Users,DC=test,DC=local",
      "Parameters": {
        "Name":           { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom} {Nom}", "Transforms": [] } },
        "SamAccountName": { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom}.{Nom}", "Transforms": ["ToLower","RemoveSpaces"] } },
        "GivenName":      { "Enabled": true, "ValueRule": { "Type": "Field",    "Field": "Prenom", "Transforms": [] } },
        "Surname":        { "Enabled": true, "ValueRule": { "Type": "Field",    "Field": "Nom",    "Transforms": [] } }
      }
    }
  }
'@ | Set-Content $noGrpCfg -Encoding UTF8

                  "Prenom;Nom`njean;dupont" |
                      Set-Content (Join-Path $TestDrive 'no-grp-users.csv') -Encoding UTF8

                  Mock 'Get-ADUser' { [PSCustomObject]@{ SamAccountName = 'jean.dupont' } }
                  Mock 'Set-ADUser' { [PSCustomObject]@{ SamAccountName = $Identity; ObjectClass = 'user' } }
                  Mock 'Add-ADGroupMember' {}
                  Mock 'Get-ADGroupMember' {}
              }

              It 'Does not call Add-ADGroupMember if the section is absent' {
                  Set-CustomADUser -ConfigPath $noGrpCfg `
                      -CsvPath (Join-Path $TestDrive 'no-grp-users.csv') | Out-Null
                  Should -Invoke 'Add-ADGroupMember' -Times 0
              }

              It 'Does not call Get-ADGroupMember if the section is absent' {
                  Set-CustomADUser -ConfigPath $noGrpCfg `
                      -CsvPath (Join-Path $TestDrive 'no-grp-users.csv') | Out-Null
                  Should -Invoke 'Get-ADGroupMember' -Times 0
              }

              It 'GroupMembership is null if the section is absent' {
                  $result = Set-CustomADUser -ConfigPath $noGrpCfg `
                      -CsvPath (Join-Path $TestDrive 'no-grp-users.csv')
                  $result.GroupMembership | Should -BeNullOrEmpty
              }
          }

          Context 'add mode - Get-ADGroupMember for verification' {
              BeforeAll {
                  Mock 'Get-ADUser' { [PSCustomObject]@{ SamAccountName = 'jean.dupont' } }
                  Mock 'Set-ADUser' { [PSCustomObject]@{ SamAccountName = $Identity; ObjectClass = 'user' } }
                  Mock 'Add-ADGroupMember' {}
                  Mock 'Get-ADGroupMember' {
                      @([PSCustomObject]@{ SamAccountName = 'other.user' })
                  }
              }

              It 'Get-ADGroupMember is called for each resolved group' {
                  Set-CustomADUser -ConfigPath $script:GrpAddConfigPath `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv') | Out-Null
                  Should -Invoke 'Get-ADGroupMember' -Times 2 -Exactly
              }

              It 'Add-ADGroupMember is called if the user is not yet a member' {
                  Set-CustomADUser -ConfigPath $script:GrpAddConfigPath `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv') | Out-Null
                  Should -Invoke 'Add-ADGroupMember' -Times 2 -Exactly
              }

              It 'GroupMembership.Added contains the 2 groups' {
                  $result = Set-CustomADUser -ConfigPath $script:GrpAddConfigPath `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv')
                  $result.GroupMembership.Added | Should -Contain 'GRP-TEST-1'
                  $result.GroupMembership.Added | Should -Contain 'GRP-TEST-2'
              }

              It 'GroupMembership.Behavior = add' {
                  $result = Set-CustomADUser -ConfigPath $script:GrpAddConfigPath `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv')
                  $result.GroupMembership.Behavior | Should -Be 'add'
              }
          }

          Context 'add mode - already a member, Add-ADGroupMember not called' {
              BeforeAll {
                  Mock 'Get-ADUser' { [PSCustomObject]@{ SamAccountName = 'jean.dupont' } }
                  Mock 'Set-ADUser' { [PSCustomObject]@{ SamAccountName = $Identity; ObjectClass = 'user' } }
                  Mock 'Add-ADGroupMember' {}
                  Mock 'Get-ADGroupMember' {
                      @([PSCustomObject]@{ SamAccountName = 'jean.dupont' })
                  }
              }

              It 'Add-ADGroupMember is not called if the user is already a member' {
                  Set-CustomADUser -ConfigPath $script:GrpAddConfigPath `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv') | Out-Null
                  Should -Invoke 'Add-ADGroupMember' -Times 0
              }

              It 'GroupMembership.Added still contains the groups (visited)' {
                  $result = Set-CustomADUser -ConfigPath $script:GrpAddConfigPath `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv')
                  $result.GroupMembership.Added.Count | Should -Be 2
              }
          }

          Context 'replace mode - Remove + Add' {
              BeforeAll {
                  $replCfg = Join-Path $TestDrive 'grp-replace.json'
                  @'
  {
    "ActiveDirectory": {
      "DefaultOU": "OU=Users,DC=test,DC=local",
      "Parameters": {
        "Name":           { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom} {Nom}", "Transforms":
  [] } },
        "SamAccountName": { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom}.{Nom}", "Transforms":
  ["ToLower","RemoveSpaces"] } },
        "GivenName":      { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Prenom", "Transforms": [] } },
        "Surname":        { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Nom",    "Transforms": [] } }
      },
      "ADGroupMember": {
        "Enabled": true,
        "Behavior": "replace",
        "Membership": [
          { "ValueRule": { "Type": "Static", "Value": "GRP-CIBLE" } }
        ]
      }
    }
  }
'@ | Set-Content $replCfg -Encoding UTF8

                  Mock 'Get-ADUser' {
                      [PSCustomObject]@{
                          SamAccountName = 'jean.dupont'
                          MemberOf       = @('CN=GRP-OLD1,DC=test,DC=local', 'CN=GRP-OLD2,DC=test,DC=local')
                      }
                  }
                  Mock 'Set-ADUser' { [PSCustomObject]@{ SamAccountName = $Identity; ObjectClass = 'user' } }
                  Mock 'Add-ADGroupMember' {}
                  Mock 'Remove-ADGroupMember' {}
              }

              It 'Get-ADUser is called with MemberOf in -Properties' {
                  Set-CustomADUser -ConfigPath $replCfg `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv') | Out-Null
                  Should -Invoke 'Get-ADUser' -Times 1 -ParameterFilter {
                      $Properties -contains 'MemberOf'
                  }
              }

              It 'Remove-ADGroupMember is called for each current group' {
                  Set-CustomADUser -ConfigPath $replCfg `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv') | Out-Null
                  Should -Invoke 'Remove-ADGroupMember' -Times 2 -Exactly
              }

              It 'Remove-ADGroupMember is called with the correct DN' {
                  Set-CustomADUser -ConfigPath $replCfg `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv') | Out-Null
                  Should -Invoke 'Remove-ADGroupMember' -Times 1 -ParameterFilter {
                      $Identity -eq 'CN=GRP-OLD1,DC=test,DC=local'
                  }
              }

              It 'Add-ADGroupMember is called for the desired group' {
                  Set-CustomADUser -ConfigPath $replCfg `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv') | Out-Null
                  Should -Invoke 'Add-ADGroupMember' -Times 1 -ParameterFilter {
                      $Identity -eq 'GRP-CIBLE'
                  }
              }

              It 'GroupMembership.Removed contains the 2 removed DNs' {
                  $result = Set-CustomADUser -ConfigPath $replCfg `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv')
                  $result.GroupMembership.Removed.Count | Should -Be 2
              }

              It 'GroupMembership.Added contains the desired group' {
                  $result = Set-CustomADUser -ConfigPath $replCfg `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv')
                  $result.GroupMembership.Added | Should -Contain 'GRP-CIBLE'
              }

              It 'GroupMembership.Behavior = replace' {
                  $result = Set-CustomADUser -ConfigPath $replCfg `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv')
                  $result.GroupMembership.Behavior | Should -Be 'replace'
              }
          }

          Context 'replace mode - no current membership' {
              BeforeAll {
                  $replCfg = Join-Path $TestDrive 'grp-replace-empty.json'
                  @'
  {
    "ActiveDirectory": {
      "DefaultOU": "OU=Users,DC=test,DC=local",
      "Parameters": {
        "Name":           { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom} {Nom}", "Transforms":
  [] } },
        "SamAccountName": { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom}.{Nom}", "Transforms":
  ["ToLower","RemoveSpaces"] } },
        "GivenName":      { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Prenom", "Transforms": [] } },
        "Surname":        { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Nom",    "Transforms": [] } }
      },
      "ADGroupMember": {
        "Enabled": true,
        "Behavior": "replace",
        "Membership": [
          { "ValueRule": { "Type": "Static", "Value": "GRP-CIBLE" } }
        ]
      }
    }
  }
'@ | Set-Content $replCfg -Encoding UTF8

                  Mock 'Get-ADUser' {
                      [PSCustomObject]@{
                          SamAccountName = 'jean.dupont'
                          MemberOf       = @()
                      }
                  }
                  Mock 'Set-ADUser' { [PSCustomObject]@{ SamAccountName = $Identity; ObjectClass = 'user' } }
                  Mock 'Add-ADGroupMember' {}
                  Mock 'Remove-ADGroupMember' {}
              }

              It 'Remove-ADGroupMember is not called if MemberOf is empty' {
                  Set-CustomADUser -ConfigPath $replCfg `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv') | Out-Null
                  Should -Invoke 'Remove-ADGroupMember' -Times 0
              }

              It 'Add-ADGroupMember is called for the desired group' {
                  Set-CustomADUser -ConfigPath $replCfg `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv') | Out-Null
                  Should -Invoke 'Add-ADGroupMember' -Times 1 -ParameterFilter {
                      $Identity -eq 'GRP-CIBLE'
                  }
              }
          }

          Context 'WhatIf mode - no AD group call' {
              BeforeAll {
                  Mock 'Get-ADUser' { [PSCustomObject]@{ SamAccountName = 'jean.dupont' } }
                  Mock 'Set-ADUser' {}
                  Mock 'Add-ADGroupMember' {}
                  Mock 'Remove-ADGroupMember' {}
                  Mock 'Get-ADGroupMember' {}
              }

              It 'Does not call Add-ADGroupMember in WhatIf mode' {
                  Set-CustomADUser -ConfigPath $script:GrpAddConfigPath `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv') `
                      -WhatIf -InformationAction SilentlyContinue | Out-Null
                  Should -Invoke 'Add-ADGroupMember' -Times 0
              }

              It 'Does not call Get-ADGroupMember in WhatIf mode' {
                  Set-CustomADUser -ConfigPath $script:GrpAddConfigPath `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv') `
                      -WhatIf -InformationAction SilentlyContinue | Out-Null
                  Should -Invoke 'Get-ADGroupMember' -Times 0
              }

              It 'Shows a group value rule that fails as unresolved in the WhatIf preview' {
                  $cfg = Get-Content $script:GrpAddConfigPath -Raw | ConvertFrom-Json
                  $cfg.ActiveDirectory.ADGroupMember.Membership += [PSCustomObject]@{ ValueRule = [PSCustomObject]@{ Type = 'Field' } }
                  $badCfg = Join-Path $TestDrive 'grp-whatif-unresolved.json'
                  $cfg | ConvertTo-Json -Depth 10 | Set-Content $badCfg -Encoding UTF8

                  Set-CustomADUser -ConfigPath $badCfg -CsvPath (Join-Path $TestDrive 'grp-users.csv') `
                      -WhatIf -InformationAction SilentlyContinue -InformationVariable iv | Out-Null

                  $preview = ($iv | ForEach-Object { "$($_.MessageData)" }) -join "`n"
                  $preview | Should -Match 'ADGroupMember \(add\): GRP-TEST-1, GRP-TEST-2, <unresolved: .*Field'
                  Should -Invoke 'Add-ADGroupMember' -Times 0
              }
          }

          Context 'Remove-ADGroupMember error - non-terminating' {
              BeforeAll {
                  $replCfg = Join-Path $TestDrive 'grp-replace-err.json'
                  @'
  {
    "ActiveDirectory": {
      "DefaultOU": "OU=Users,DC=test,DC=local",
      "Parameters": {
        "Name":           { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom} {Nom}", "Transforms":
  [] } },
        "SamAccountName": { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom}.{Nom}", "Transforms":
  ["ToLower","RemoveSpaces"] } },
        "GivenName":      { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Prenom", "Transforms": [] } },
        "Surname":        { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Nom",    "Transforms": [] } }
      },
      "ADGroupMember": {
        "Enabled": true,
        "Behavior": "replace",
        "Membership": [
          { "ValueRule": { "Type": "Static", "Value": "GRP-CIBLE" } }
        ]
      }
    }
  }
'@ | Set-Content $replCfg -Encoding UTF8

                  Mock 'Get-ADUser' {
                      [PSCustomObject]@{
                          SamAccountName = 'jean.dupont'
                          MemberOf       = @('CN=GRP-OLD,DC=test,DC=local')
                      }
                  }
                  Mock 'Set-ADUser' { [PSCustomObject]@{ SamAccountName = $Identity; ObjectClass = 'user' } }
                  Mock 'Add-ADGroupMember' {}
                  Mock 'Remove-ADGroupMember' { throw 'Access denied to group' }
              }

              It 'Writes a non-terminating error if Remove-ADGroupMember fails' {
                  $errors = @()
                  Set-CustomADUser -ConfigPath $replCfg `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv') `
                      -ErrorAction SilentlyContinue -ErrorVariable errors | Out-Null
                  $errors.Count | Should -BeGreaterThan 0
              }

              It 'Status remains Updated despite the group removal error' {
                  $result = Set-CustomADUser -ConfigPath $replCfg `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv') `
                      -ErrorAction SilentlyContinue
                  $result.Status | Should -Be 'Updated'
              }

              It 'GroupMembership.Errors contains the error message' {
                  $result = Set-CustomADUser -ConfigPath $replCfg `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv') `
                      -ErrorAction SilentlyContinue
                  $result.GroupMembership.Errors.Count | Should -BeGreaterThan 0
              }
          }
      }

Describe 'Set-CustomADUser - batch pre-flight' {
    BeforeAll {
        # SamAccountName is the last name only, so two Duponts are namesakes; EmployeeID is the HR key.
        $script:PfConfigPath = Join-Path $TestDrive 'preflight.json'
        $script:PfCsvPath    = Join-Path $TestDrive 'preflight.csv'
        @'
{
  "ActiveDirectory": {
    "Parameters": {
      "SamAccountName": { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Nom}", "Transforms": ["ToLower"] } },
      "GivenName":      { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Prenom", "Transforms": [] } },
      "EmployeeID":     { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "IdentifiantRH", "Transforms": [] } }
    }
  }
}
'@ | Set-Content $script:PfConfigPath -Encoding UTF8

        Mock 'Get-ADUser' { [PSCustomObject]@{ SamAccountName = 'someone' } }
        Mock 'Set-ADUser' { [PSCustomObject]@{ SamAccountName = 'someone'; ObjectClass = 'user' } }
    }

    It 'Updates neither namesake, under -WhatIf too, and updates the other rows' -ForEach @(
        @{ WhatIf = $false }
        @{ WhatIf = $true }
    ) {
        Set-Content -Path $script:PfCsvPath -Value 'Prenom;Nom;IdentifiantRH', 'Jean;Dupont;RH1', 'Anna;Smith;RH2', 'Marie;Dupont;RH3' -Encoding UTF8

        $output = @(Set-CustomADUser -ConfigPath $script:PfConfigPath -CsvPath $script:PfCsvPath -WhatIf:$WhatIf 2>&1)

        $errors = @($output | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] })
        @($errors.FullyQualifiedErrorId) | Should -Be @('IdentityCollision,Set-CustomADUser', 'IdentityCollision,Set-CustomADUser')
        $errors[1].Exception.Message | Should -BeLike "AD account 'dupont' (CSV line 4, Role: Default) is also the identity of CSV line 2 (Role: Default),*"
        @($output | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] } | ForEach-Object { $_.SamAccountName }) | Should -Be @('smith')
        Should -Invoke 'Get-ADUser' -Times 1 -Exactly
    }

    It 'Is not a collision when the EmployeeID is the same' {
        Set-Content -Path $script:PfCsvPath -Value 'Prenom;Nom;IdentifiantRH', 'Jean;Dupont;RH1', 'Jean;Dupont;rh1' -Encoding UTF8

        $output = @(Set-CustomADUser -ConfigPath $script:PfConfigPath -CsvPath $script:PfCsvPath 2>&1)

        @($output | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] }) | Should -HaveCount 0
        Should -Invoke 'Set-ADUser' -Times 2 -Exactly
    }
}

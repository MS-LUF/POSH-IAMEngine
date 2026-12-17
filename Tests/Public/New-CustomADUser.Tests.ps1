BeforeAll {
    . "$PSScriptRoot\..\Stubs\ActiveDirectory.Stubs.ps1"
    . "$PSScriptRoot\..\..\Private\ConvertTo-IAMNoDiacritics.ps1"
    . "$PSScriptRoot\..\..\Private\Limit-IAMFieldLength.ps1"
    . "$PSScriptRoot\..\..\Private\Resolve-IAMTemplate.ps1"
    . "$PSScriptRoot\..\..\Private\Invoke-IAMValueRule.ps1"
    . "$PSScriptRoot\..\..\Private\Find-IAMIdentityCollision.ps1"
    . "$PSScriptRoot\..\..\Private\Get-IAMADIdentityEntry.ps1"
    . "$PSScriptRoot\..\..\Private\New-IAMRandomPassword.ps1"
    . "$PSScriptRoot\..\..\Private\ConvertTo-IAMSecureString.ps1"
    . "$PSScriptRoot\..\..\Private\Resolve-IAMConfigProfiles.ps1"
    . "$PSScriptRoot\..\..\Private\Test-IAMEventLogSourceExists.ps1"
    . "$PSScriptRoot\..\..\Private\Write-IAMFileLogEntry.ps1"
    . "$PSScriptRoot\..\..\Private\Write-IAMEventLogEntry.ps1"
    . "$PSScriptRoot\..\..\Private\Write-IAMLog.ps1"
    . "$PSScriptRoot\..\..\Public\New-CustomADUser.ps1"
}

Describe 'New-CustomADUser' {

    BeforeAll {
        $script:ConfigPath = Join-Path $TestDrive 'config.json'
        $script:CsvPath    = Join-Path $TestDrive 'users.csv'

        # Minimal valid config with OtherAttributes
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
      "Enabled":        { "Enabled": true,  "ValueRule": { "Type": "Static",   "Value": true } },
      "Description":    { "Enabled": false, "ValueRule": { "Type": "Static",   "Value": "ignored" } }
    },
    "OtherAttributes": {
      "telephoneNumber":     { "Enabled": true, "ValueRule": { "Type": "Field",  "Field": "Telephone",  "Transforms": [] } },
      "extensionAttribute1": { "Enabled": true, "ValueRule": { "Type": "Static", "Value": "IAMENGINE" } }
    }
  }
}
'@ | Set-Content $script:ConfigPath -Encoding UTF8

        # Base CSV - a single user
        "Prenom;Nom;Telephone`nJean;Dupont;+33123456701" |
            Set-Content $script:CsvPath -Encoding UTF8
    }

    # -----------------------------------------------------------------------
    Context 'Successful creation' {
        BeforeAll {
            Mock 'Get-ADUser' { return $null }
            Mock 'New-ADUser' {
                [PSCustomObject]@{ SamAccountName = $SamAccountName; ObjectClass = 'user' }
            }
        }

        It 'Returns a result object with Status = Created' {
            $result = New-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath
            $result.Status | Should -Be 'Created'
        }

        It 'SamAccountName is correctly resolved from the template' {
            $result = New-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath
            $result.SamAccountName | Should -Be 'jean.dupont'
        }

        It 'GeneratedPassword is not null and not empty' {
            $result = New-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath
            $result.GeneratedPassword | Should -Not -BeNullOrEmpty
        }

        It 'Calls New-ADUser once' {
            New-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath | Out-Null
            Should -Invoke 'New-ADUser' -Times 1 -Exactly
        }

        It 'Passes the Path from DefaultOU to New-ADUser' {
            New-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath | Out-Null
            Should -Invoke 'New-ADUser' -Times 1 -ParameterFilter {
                $Path -eq 'OU=Users,DC=test,DC=local'
            }
        }

        It 'Passes OtherAttributes to New-ADUser' {
            New-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath | Out-Null
            Should -Invoke 'New-ADUser' -Times 1 -ParameterFilter {
                $OtherAttributes -is [hashtable] -and
                $OtherAttributes.ContainsKey('telephoneNumber') -and
                $OtherAttributes.ContainsKey('extensionAttribute1')
            }
        }

        It 'ADUser is null without -PassThru' {
            $result = New-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath
            $result.ADUser | Should -BeNullOrEmpty
        }

        It 'ADUser is populated with -PassThru' {
            $result = New-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath -PassThru
            $result.ADUser | Should -Not -BeNullOrEmpty
        }

        It 'Disabled parameters (Enabled=false) are not passed' {
            New-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath | Out-Null
            Should -Invoke 'New-ADUser' -Times 1 -ParameterFilter {
                -not $PSBoundParameters.ContainsKey('Description')
            }
        }
    }

    # -----------------------------------------------------------------------
    Context 'Account already exists' {
        BeforeAll {
            Mock 'Get-ADUser' {
                [PSCustomObject]@{ SamAccountName = 'jean.dupont' }
            }
            Mock 'New-ADUser' {}
        }

        It 'Returns an object with Status = AlreadyExists' {
            $result = New-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath -ErrorAction SilentlyContinue
            $result.Status | Should -Be 'AlreadyExists'
        }

        It 'Does not call New-ADUser' {
            New-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath -ErrorAction SilentlyContinue | Out-Null
            Should -Invoke 'New-ADUser' -Times 0
        }

        It 'GeneratedPassword is null' {
            $result = New-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath -ErrorAction SilentlyContinue
            $result.GeneratedPassword | Should -BeNullOrEmpty
        }

        It 'Writes a non-terminating error' {
            $errors = @()
            New-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath `
                -ErrorAction SilentlyContinue -ErrorVariable errors | Out-Null
            $errors.Count | Should -BeGreaterThan 0
        }
    }

    # -----------------------------------------------------------------------
    Context 'WhatIf mode' {
        BeforeAll {
            Mock 'Get-ADUser' { return $null }
            Mock 'New-ADUser' {}
        }

        It 'Returns an object with Status = WhatIf' {
            $result = New-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath `
                -WhatIf -InformationAction SilentlyContinue
            $result.Status | Should -Be 'WhatIf'
        }

        It 'Does not call New-ADUser' {
            New-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath `
                -WhatIf -InformationAction SilentlyContinue | Out-Null
            Should -Invoke 'New-ADUser' -Times 0
        }
    }

    # -----------------------------------------------------------------------
    Context 'New-ADUser failure' {
        BeforeAll {
            Mock 'Get-ADUser' { return $null }
            Mock 'New-ADUser' { throw 'Simulated LDAP error' }
        }

        It 'Returns an object with Status = Failed' {
            $result = New-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath -ErrorAction SilentlyContinue
            $result.Status | Should -Be 'Failed'
        }

        It 'Error contains the exception message' {
            $result = New-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath -ErrorAction SilentlyContinue
            $result.Error | Should -Match 'Simulated LDAP error'
        }
    }

    # -----------------------------------------------------------------------
    Context 'Processing multiple users' {
        BeforeAll {
            "Prenom;Nom;Telephone`nJean;Dupont;+33123456701`nMarie;Martin;+33123456702" |
                Set-Content (Join-Path $TestDrive 'multi.csv') -Encoding UTF8

            Mock 'Get-ADUser' { return $null }
            Mock 'New-ADUser' {
                [PSCustomObject]@{ SamAccountName = $SamAccountName; ObjectClass = 'user' }
            }
        }

        It 'Returns as many objects as users in the CSV' {
            $results = New-CustomADUser -ConfigPath $script:ConfigPath `
                -CsvPath (Join-Path $TestDrive 'multi.csv')
            $results.Count | Should -Be 2
        }

        It 'Calls New-ADUser once per user' {
            New-CustomADUser -ConfigPath $script:ConfigPath `
                -CsvPath (Join-Path $TestDrive 'multi.csv') | Out-Null
            Should -Invoke 'New-ADUser' -Times 2 -Exactly
        }
    }

    # -----------------------------------------------------------------------
    Context 'Entropy override via cmdlet parameter' {
        BeforeAll {
            Mock 'Get-ADUser' { return $null }
            Mock 'New-ADUser' {
                [PSCustomObject]@{ SamAccountName = $SamAccountName; ObjectClass = 'user' }
            }
        }

        It 'Uses the entropy provided as a parameter (256 bits -> 42 chars)' {
            $result = New-CustomADUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath `
                -PasswordEntropyBits 256
            $result.GeneratedPassword.Length | Should -Be 42
        }
    }

    # -----------------------------------------------------------------------
    Context 'Loading errors' {
        It 'Throws a terminating error if ConfigPath does not exist' {
            { New-CustomADUser -ConfigPath 'C:\inexistant\config.json' -CsvPath $script:CsvPath } |
                Should -Throw
        }

        It 'Throws a terminating error if CsvPath does not exist' {
            { New-CustomADUser -ConfigPath $script:ConfigPath -CsvPath 'C:\inexistant\users.csv' } |
                Should -Throw
        }

        It 'Throws a terminating error if the JSON is invalid' {
            $badConfig = Join-Path $TestDrive 'bad.json'
            'this is not json {{{' | Set-Content $badConfig -Encoding UTF8
            { New-CustomADUser -ConfigPath $badConfig -CsvPath $script:CsvPath } | Should -Throw
        }

        It 'Throws a terminating error if the ActiveDirectory section is missing' {
            $noAdConfig = Join-Path $TestDrive 'noad.json'
            '{ "Other": {} }' | Set-Content $noAdConfig -Encoding UTF8
            { New-CustomADUser -ConfigPath $noAdConfig -CsvPath $script:CsvPath } | Should -Throw
        }
    }

    # -----------------------------------------------------------------------
    Context 'Role management' {
        BeforeAll {
            $script:RolesConfigPath = Join-Path $TestDrive 'roles-config.json'
            # Multi-profile config:
            #   Default - template n-{Prenom}.{Nom}, entropy 40 bits
            #   Admin0  - template a0-{Prenom}.{Nom}, entropy 40 bits, OtherAttributes.telephoneNumber
            #   Admin1  - template a1-{Prenom}.{Nom}, entropy 256 bits
            @'
{
  "Default": {
    "ActiveDirectory": {
      "DefaultOU": "OU=Users,DC=test,DC=local",
      "PasswordPolicy": { "EntropyBits": 40 },
      "Parameters": {
        "Name":           { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom} {Nom}", "Transforms": [] } },
        "SamAccountName": { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "n-{Prenom}.{Nom}", "Transforms": ["ToLower","RemoveSpaces"] } },
        "GivenName":      { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Prenom", "Transforms": [] } },
        "Surname":        { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Nom",    "Transforms": [] } },
        "Enabled":        { "Enabled": true, "ValueRule": { "Type": "Static", "Value": true } }
      }
    }
  },
  "Admin0": {
    "ActiveDirectory": {
      "DefaultOU": "OU=Admins,DC=test,DC=local",
      "PasswordPolicy": { "EntropyBits": 40 },
      "Parameters": {
        "Name":           { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom} {Nom}", "Transforms": [] } },
        "SamAccountName": { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "a0-{Prenom}.{Nom}", "Transforms": ["ToLower","RemoveSpaces"] } },
        "GivenName":      { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Prenom", "Transforms": [] } },
        "Surname":        { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Nom",    "Transforms": [] } },
        "Enabled":        { "Enabled": true, "ValueRule": { "Type": "Static", "Value": true } }
      },
      "OtherAttributes": {
        "telephoneNumber": { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Telephone", "Transforms": [] } }
      }
    }
  },
  "Admin1": {
    "ActiveDirectory": {
      "DefaultOU": "OU=SuperAdmins,DC=test,DC=local",
      "PasswordPolicy": { "EntropyBits": 256 },
      "Parameters": {
        "Name":           { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom} {Nom}", "Transforms": [] } },
        "SamAccountName": { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "a1-{Prenom}.{Nom}", "Transforms": ["ToLower","RemoveSpaces"] } },
        "GivenName":      { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Prenom", "Transforms": [] } },
        "Surname":        { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Nom",    "Transforms": [] } },
        "Enabled":        { "Enabled": true, "ValueRule": { "Type": "Static", "Value": true } }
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
                Mock 'Get-ADUser' { return $null }
                Mock 'New-ADUser' {
                    [PSCustomObject]@{ SamAccountName = $SamAccountName; ObjectClass = 'user' }
                }
            }

            It 'Returns an object with Status = Created' {
                $result = New-CustomADUser -ConfigPath $script:RolesConfigPath `
                    -CsvPath (Join-Path $TestDrive 'roles-single.csv')
                $result.Status | Should -Be 'Created'
            }

            It 'The Role property contains the name of the role used' {
                $result = New-CustomADUser -ConfigPath $script:RolesConfigPath `
                    -CsvPath (Join-Path $TestDrive 'roles-single.csv')
                $result.Role | Should -Be 'Admin0'
            }

            It 'SamAccountName is resolved via the Admin0 profile template' {
                $result = New-CustomADUser -ConfigPath $script:RolesConfigPath `
                    -CsvPath (Join-Path $TestDrive 'roles-single.csv')
                $result.SamAccountName | Should -Be 'a0-jean.dupont'
            }

            It 'New-ADUser is called with the DefaultOU of the Admin0 profile' {
                New-CustomADUser -ConfigPath $script:RolesConfigPath `
                    -CsvPath (Join-Path $TestDrive 'roles-single.csv') | Out-Null
                Should -Invoke 'New-ADUser' -Times 1 -ParameterFilter {
                    $Path -eq 'OU=Admins,DC=test,DC=local'
                }
            }

            It 'New-ADUser is called exactly once' {
                New-CustomADUser -ConfigPath $script:RolesConfigPath `
                    -CsvPath (Join-Path $TestDrive 'roles-single.csv') | Out-Null
                Should -Invoke 'New-ADUser' -Times 1 -Exactly
            }
        }

        Context 'Multiple roles - one account per role' {
            BeforeAll {
                "Prenom;Nom;Roles`nJean;Dupont;Admin0,Admin1" |
                    Set-Content (Join-Path $TestDrive 'roles-multi.csv') -Encoding UTF8
                Mock 'Get-ADUser' { return $null }
                Mock 'New-ADUser' {
                    [PSCustomObject]@{ SamAccountName = $SamAccountName; ObjectClass = 'user' }
                }
            }

            It 'Returns 2 result objects for 1 CSV row with 2 roles' {
                $results = New-CustomADUser -ConfigPath $script:RolesConfigPath `
                    -CsvPath (Join-Path $TestDrive 'roles-multi.csv')
                $results.Count | Should -Be 2
            }

            It 'Calls New-ADUser once per role' {
                New-CustomADUser -ConfigPath $script:RolesConfigPath `
                    -CsvPath (Join-Path $TestDrive 'roles-multi.csv') | Out-Null
                Should -Invoke 'New-ADUser' -Times 2 -Exactly
            }

            It 'Results contain both roles in the Role property' {
                $results = New-CustomADUser -ConfigPath $script:RolesConfigPath `
                    -CsvPath (Join-Path $TestDrive 'roles-multi.csv')
                $results.Role | Should -Contain 'Admin0'
                $results.Role | Should -Contain 'Admin1'
            }

            It 'SamAccountNames are distinct for each role' {
                $results = New-CustomADUser -ConfigPath $script:RolesConfigPath `
                    -CsvPath (Join-Path $TestDrive 'roles-multi.csv')
                $results[0].SamAccountName | Should -Not -Be $results[1].SamAccountName
            }
        }

        Context 'Empty Roles column - uses the Default profile' {
            BeforeAll {
                "Prenom;Nom;Roles`nJean;Dupont;" |
                    Set-Content (Join-Path $TestDrive 'roles-empty.csv') -Encoding UTF8
                Mock 'Get-ADUser' { return $null }
                Mock 'New-ADUser' {
                    [PSCustomObject]@{ SamAccountName = $SamAccountName; ObjectClass = 'user' }
                }
            }

            It 'Role = Default when the Roles column is empty' {
                $result = New-CustomADUser -ConfigPath $script:RolesConfigPath `
                    -CsvPath (Join-Path $TestDrive 'roles-empty.csv')
                $result.Role | Should -Be 'Default'
            }

            It 'SamAccountName is resolved via the Default profile template' {
                $result = New-CustomADUser -ConfigPath $script:RolesConfigPath `
                    -CsvPath (Join-Path $TestDrive 'roles-empty.csv')
                $result.SamAccountName | Should -Be 'n-jean.dupont'
            }
        }

        Context 'Roles column absent from the CSV - uses the Default profile' {
            BeforeAll {
                "Prenom;Nom`nJean;Dupont" |
                    Set-Content (Join-Path $TestDrive 'roles-no-col.csv') -Encoding UTF8
                Mock 'Get-ADUser' { return $null }
                Mock 'New-ADUser' {
                    [PSCustomObject]@{ SamAccountName = $SamAccountName; ObjectClass = 'user' }
                }
            }

            It 'Role = Default when the Roles column is absent from the CSV' {
                $result = New-CustomADUser -ConfigPath $script:RolesConfigPath `
                    -CsvPath (Join-Path $TestDrive 'roles-no-col.csv')
                $result.Role | Should -Be 'Default'
            }
        }

        Context 'Unknown role - non-terminating error, row skipped' {
            BeforeAll {
                "Prenom;Nom;Roles`nJean;Dupont;RoleInconnu" |
                    Set-Content (Join-Path $TestDrive 'roles-unknown.csv') -Encoding UTF8
                Mock 'Get-ADUser' { return $null }
                Mock 'New-ADUser' { }
            }

            It 'Writes a non-terminating error for an unknown role' {
                $errors = @()
                New-CustomADUser -ConfigPath $script:RolesConfigPath `
                    -CsvPath (Join-Path $TestDrive 'roles-unknown.csv') `
                    -ErrorAction SilentlyContinue -ErrorVariable errors | Out-Null
                $errors.Count | Should -BeGreaterThan 0
            }

            It 'New-ADUser is not called for an unknown role' {
                New-CustomADUser -ConfigPath $script:RolesConfigPath `
                    -CsvPath (Join-Path $TestDrive 'roles-unknown.csv') `
                    -ErrorAction SilentlyContinue | Out-Null
                Should -Invoke 'New-ADUser' -Times 0
            }
        }

        Context 'Role name case-insensitivity' {
            BeforeAll {
                "Prenom;Nom;Roles`nJean;Dupont;admin0" |
                    Set-Content (Join-Path $TestDrive 'roles-lowercase.csv') -Encoding UTF8
                Mock 'Get-ADUser' { return $null }
                Mock 'New-ADUser' {
                    [PSCustomObject]@{ SamAccountName = $SamAccountName; ObjectClass = 'user' }
                }
            }

            It 'Lowercase admin0 matches the Admin0 profile in the JSON' {
                $result = New-CustomADUser -ConfigPath $script:RolesConfigPath `
                    -CsvPath (Join-Path $TestDrive 'roles-lowercase.csv')
                $result.Status | Should -Be 'Created'
            }
        }

        Context 'Entropy defined per profile' {
            BeforeAll {
                "Prenom;Nom;Roles`nJean;Dupont;Admin0,Admin1" |
                    Set-Content (Join-Path $TestDrive 'roles-entropy.csv') -Encoding UTF8
                Mock 'Get-ADUser' { return $null }
                Mock 'New-ADUser' {
                    [PSCustomObject]@{ SamAccountName = $SamAccountName; ObjectClass = 'user' }
                }
            }

            It 'Admin0 (40 bits) generates a 7-character password' {
                $results = New-CustomADUser -ConfigPath $script:RolesConfigPath `
                    -CsvPath (Join-Path $TestDrive 'roles-entropy.csv')
                ($results | Where-Object Role -eq 'Admin0').GeneratedPassword.Length | Should -Be 7
            }

            It 'Admin1 (256 bits) generates a 42-character password' {
                $results = New-CustomADUser -ConfigPath $script:RolesConfigPath `
                    -CsvPath (Join-Path $TestDrive 'roles-entropy.csv')
                ($results | Where-Object Role -eq 'Admin1').GeneratedPassword.Length | Should -Be 42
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
    "PasswordPolicy": { "EntropyBits": 40 },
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

            Mock 'Get-ADUser' { return $null }
            Mock 'New-ADUser' {
                [PSCustomObject]@{ SamAccountName = $SamAccountName; ObjectClass = 'user' }
            }
        }

        It 'AccountNotDelegated = true is passed to New-ADUser' {
            New-CustomADUser -ConfigPath $script:SecConfigPath `
                -CsvPath (Join-Path $TestDrive 'sec-users.csv') | Out-Null
            Should -Invoke 'New-ADUser' -Times 1 -ParameterFilter {
                $AccountNotDelegated -eq $true
            }
        }

        It 'SmartcardLogonRequired = true is passed to New-ADUser' {
            New-CustomADUser -ConfigPath $script:SecConfigPath `
                -CsvPath (Join-Path $TestDrive 'sec-users.csv') | Out-Null
            Should -Invoke 'New-ADUser' -Times 1 -ParameterFilter {
                $SmartcardLogonRequired -eq $true
            }
        }

        It 'CompoundIdentitySupported = true is passed to New-ADUser' {
            New-CustomADUser -ConfigPath $script:SecConfigPath `
                -CsvPath (Join-Path $TestDrive 'sec-users.csv') | Out-Null
            Should -Invoke 'New-ADUser' -Times 1 -ParameterFilter {
                $CompoundIdentitySupported -eq $true
            }
        }

        It 'KerberosEncryptionType = AES256 is passed to New-ADUser' {
            New-CustomADUser -ConfigPath $script:SecConfigPath `
                -CsvPath (Join-Path $TestDrive 'sec-users.csv') | Out-Null
            Should -Invoke 'New-ADUser' -Times 1 -ParameterFilter {
                $KerberosEncryptionType -eq 'AES256'
            }
        }

        It 'AuthenticationPolicy = MyAuthPolicy is passed to New-ADUser' {
            New-CustomADUser -ConfigPath $script:SecConfigPath `
                -CsvPath (Join-Path $TestDrive 'sec-users.csv') | Out-Null
            Should -Invoke 'New-ADUser' -Times 1 -ParameterFilter {
                $AuthenticationPolicy -eq 'MyAuthPolicy'
            }
        }

        It 'AuthenticationPolicySilo = MyAuthPolicySilo is passed to New-ADUser' {
            New-CustomADUser -ConfigPath $script:SecConfigPath `
                -CsvPath (Join-Path $TestDrive 'sec-users.csv') | Out-Null
            Should -Invoke 'New-ADUser' -Times 1 -ParameterFilter {
                $AuthenticationPolicySilo -eq 'MyAuthPolicySilo'
            }
        }

        It 'A boolean value of false is passed through (not filtered out) to New-ADUser' {
            $falseConfig = Join-Path $TestDrive 'false-config.json'
            @'
{
  "ActiveDirectory": {
    "DefaultOU": "OU=Users,DC=test,DC=local",
    "PasswordPolicy": { "EntropyBits": 40 },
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
            New-CustomADUser -ConfigPath $falseConfig `
                -CsvPath (Join-Path $TestDrive 'sec-users.csv') | Out-Null
            Should -Invoke 'New-ADUser' -Times 1 -ParameterFilter {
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
    "PasswordPolicy": { "EntropyBits": 40 },
    "FieldConstraints": {
      "NomEquipe": { "MaxLength": 5, "OnExceed": "Truncate" }
    },
    "Parameters": {
      "Name":           { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom} {Nom}", "Transforms": [] } },
      "SamAccountName": { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom}.{Nom}", "Transforms": ["ToLower", "RemoveSpaces", { "Type": "MaxLength", "Length": 8, "OnExceed": "Truncate" }] } },
      "GivenName":      { "Enabled": true, "ValueRule": { "Type": "Field",    "Field": "Prenom",            "Transforms": [] } },
      "Surname":        { "Enabled": true, "ValueRule": { "Type": "Field",    "Field": "Nom",               "Transforms": [] } },
      "Department":     { "Enabled": true, "ValueRule": { "Type": "Field",    "Field": "NomEquipe",         "Transforms": [] } }
    },
    "OtherAttributes": {
      "info": { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "Team: {NomEquipe}", "Transforms": [] } }
    }
  }
}
'@ | Set-Content $script:FcConfigPath -Encoding UTF8

            $script:FcCsvPath = Join-Path $TestDrive 'fc-users.csv'
            "Prenom;Nom;NomEquipe`nJean;Dupont;Informatique" |
                Set-Content $script:FcCsvPath -Encoding UTF8

            Mock 'Get-ADUser' { return $null }
            Mock 'New-ADUser' {
                [PSCustomObject]@{ SamAccountName = $SamAccountName; ObjectClass = 'user' }
            }
        }

        It 'Truncates a Field-type parameter per FieldConstraints (Truncate mode)' {
            New-CustomADUser -ConfigPath $script:FcConfigPath -CsvPath $script:FcCsvPath | Out-Null
            Should -Invoke 'New-ADUser' -Times 1 -ParameterFilter {
                $Department -eq 'Infor'
            }
        }

        It 'Applies FieldConstraints to a field referenced inside an OtherAttributes template' {
            New-CustomADUser -ConfigPath $script:FcConfigPath -CsvPath $script:FcCsvPath | Out-Null
            Should -Invoke 'New-ADUser' -Times 1 -ParameterFilter {
                $OtherAttributes -is [hashtable] -and $OtherAttributes['info'] -eq 'Team: Infor'
            }
        }

        It 'Truncates the resolved attribute value per an attribute-level MaxLength transform' {
            $result = New-CustomADUser -ConfigPath $script:FcConfigPath -CsvPath $script:FcCsvPath
            $result.SamAccountName | Should -Be 'jean.dup'
        }

        It 'Writes a non-terminating error and skips the row when FieldConstraints OnExceed is Error and the field exceeds MaxLength' {
            $errCfg = Join-Path $TestDrive 'fc-error-field.json'
            @'
{
  "ActiveDirectory": {
    "DefaultOU": "OU=Users,DC=test,DC=local",
    "PasswordPolicy": { "EntropyBits": 40 },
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
            $result = New-CustomADUser -ConfigPath $errCfg -CsvPath $script:FcCsvPath -ErrorAction SilentlyContinue -ErrorVariable resultErrors
            $result | Should -BeNullOrEmpty
            $resultErrors.Count | Should -BeGreaterThan 0
            $resultErrors[0]    | Should -Match "CSV field 'NomEquipe'"
        }

        It 'Writes a non-terminating error and skips the row when an attribute-level MaxLength transform OnExceed is Error and exceeded' {
            $errCfg2 = Join-Path $TestDrive 'fc-error-attribute.json'
            @'
{
  "ActiveDirectory": {
    "DefaultOU": "OU=Users,DC=test,DC=local",
    "PasswordPolicy": { "EntropyBits": 40 },
    "Parameters": {
      "Name":           { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom} {Nom}", "Transforms": [] } },
      "SamAccountName": { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom}.{Nom}", "Transforms": ["ToLower", "RemoveSpaces", { "Type": "MaxLength", "Length": 5, "OnExceed": "Error" }] } }
    }
  }
}
'@ | Set-Content $errCfg2 -Encoding UTF8

            $resultErrors = @()
            $result = New-CustomADUser -ConfigPath $errCfg2 -CsvPath $script:FcCsvPath -ErrorAction SilentlyContinue -ErrorVariable resultErrors
            $result | Should -BeNullOrEmpty
            $resultErrors.Count | Should -BeGreaterThan 0
            $resultErrors[0]    | Should -Match 'exceeds the maximum allowed length'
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
      "PasswordPolicy": { "EntropyBits": 40 },
      "Parameters": {
        "Name":           { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom} {Nom}", "Transforms":
  [] } },
        "SamAccountName": { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom}.{Nom}", "Transforms":
  ["ToLower","RemoveSpaces"] } },
        "GivenName":      { "Enabled": true, "ValueRule": { "Type": "Field",    "Field": "Prenom", "Transforms": [] } },
        "Surname":        { "Enabled": true, "ValueRule": { "Type": "Field",    "Field": "Nom",    "Transforms": [] } },
        "Enabled":        { "Enabled": true, "ValueRule": { "Type": "Static",   "Value": true } }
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

              "Prenom;Nom`nJean;Dupont" |
                  Set-Content (Join-Path $TestDrive 'grp-users.csv') -Encoding UTF8
          }

          Context 'ADGroupMember section disabled (Enabled = false)' {
              BeforeAll {
                  $disabledCfg = Join-Path $TestDrive 'grp-disabled.json'
                  @'
  {
    "ActiveDirectory": {
      "DefaultOU": "OU=Users,DC=test,DC=local",
      "PasswordPolicy": { "EntropyBits": 40 },
      "Parameters": {
        "Name":           { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom} {Nom}", "Transforms":
  [] } },
        "SamAccountName": { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom}.{Nom}", "Transforms":
  ["ToLower","RemoveSpaces"] } },
        "GivenName":      { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Prenom", "Transforms": [] } },
        "Surname":        { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Nom",    "Transforms": [] } },
        "Enabled":        { "Enabled": true, "ValueRule": { "Type": "Static", "Value": true } }
      },
      "ADGroupMember": {
        "Enabled": false,
        "Behavior": "add",
        "Membership": [
          { "ValueRule": { "Type": "Static", "Value": "GRP-IGNORED" } }
        ]
      }
    }
  }
'@ | Set-Content $disabledCfg -Encoding UTF8

                  Mock 'Get-ADUser' { return $null }
                  Mock 'New-ADUser' { [PSCustomObject]@{ SamAccountName = $SamAccountName; ObjectClass = 'user' } }
                  Mock 'Add-ADGroupMember' {}
              }

              It 'Does not call Add-ADGroupMember when Enabled = false' {
                  New-CustomADUser -ConfigPath $disabledCfg `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv') | Out-Null
                  Should -Invoke 'Add-ADGroupMember' -Times 0
              }

              It 'GroupMembership is null in the result when Enabled = false' {
                  $result = New-CustomADUser -ConfigPath $disabledCfg `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv')
                  $result.GroupMembership | Should -BeNullOrEmpty
              }
          }

          Context 'ADGroupMember section absent from the JSON' {
              BeforeAll {
                  $noGrpCfg = Join-Path $TestDrive 'no-grp-config.json'
                  @'
  {
    "ActiveDirectory": {
      "DefaultOU": "OU=Users,DC=test,DC=local",
      "PasswordPolicy": { "EntropyBits": 40 },
      "Parameters": {
        "Name":           { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom} {Nom}", "Transforms": [] } },
        "SamAccountName": { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom}.{Nom}", "Transforms": ["ToLower","RemoveSpaces"] } },
        "GivenName":      { "Enabled": true, "ValueRule": { "Type": "Field",    "Field": "Prenom", "Transforms": [] } },
        "Surname":        { "Enabled": true, "ValueRule": { "Type": "Field",    "Field": "Nom",    "Transforms": [] } },
        "Enabled":        { "Enabled": true, "ValueRule": { "Type": "Static",   "Value": true } }
      }
    }
  }
'@ | Set-Content $noGrpCfg -Encoding UTF8

                  "Prenom;Nom`nJean;Dupont" |
                      Set-Content (Join-Path $TestDrive 'no-grp-users.csv') -Encoding UTF8

                  Mock 'Get-ADUser' { return $null }
                  Mock 'New-ADUser' { [PSCustomObject]@{ SamAccountName = $SamAccountName; ObjectClass = 'user' } }
                  Mock 'Add-ADGroupMember' {}
              }

              It 'Does not call Add-ADGroupMember if the section is absent' {
                  New-CustomADUser -ConfigPath $noGrpCfg `
                      -CsvPath (Join-Path $TestDrive 'no-grp-users.csv') | Out-Null
                  Should -Invoke 'Add-ADGroupMember' -Times 0
              }

              It 'GroupMembership is null if the section is absent' {
                  $result = New-CustomADUser -ConfigPath $noGrpCfg `
                      -CsvPath (Join-Path $TestDrive 'no-grp-users.csv')
                  $result.GroupMembership | Should -BeNullOrEmpty
              }
          }

          Context 'add mode - Static ValueRule' {
              BeforeAll {
                  Mock 'Get-ADUser' { return $null }
                  Mock 'New-ADUser' { [PSCustomObject]@{ SamAccountName = $SamAccountName; ObjectClass = 'user' } }
                  Mock 'Add-ADGroupMember' {}
              }

              It 'Add-ADGroupMember is called 2 times (once per group)' {
                  New-CustomADUser -ConfigPath $script:GrpAddConfigPath `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv') | Out-Null
                  Should -Invoke 'Add-ADGroupMember' -Times 2 -Exactly
              }

              It 'Add-ADGroupMember is called with GRP-TEST-1' {
                  New-CustomADUser -ConfigPath $script:GrpAddConfigPath `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv') | Out-Null
                  Should -Invoke 'Add-ADGroupMember' -Times 1 -ParameterFilter {
                      $Identity -eq 'GRP-TEST-1'
                  }
              }

              It 'Add-ADGroupMember is called with GRP-TEST-2' {
                  New-CustomADUser -ConfigPath $script:GrpAddConfigPath `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv') | Out-Null
                  Should -Invoke 'Add-ADGroupMember' -Times 1 -ParameterFilter {
                      $Identity -eq 'GRP-TEST-2'
                  }
              }

              It 'Add-ADGroupMember receives the correct SamAccountName in -Members' {
                  New-CustomADUser -ConfigPath $script:GrpAddConfigPath `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv') | Out-Null
                  Should -Invoke 'Add-ADGroupMember' -Times 2 -ParameterFilter {
                      $Members -contains 'jean.dupont'
                  }
              }

              It 'GroupMembership.Behavior = add' {
                  $result = New-CustomADUser -ConfigPath $script:GrpAddConfigPath `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv')
                  $result.GroupMembership.Behavior | Should -Be 'add'
              }

              It 'GroupMembership.Added contains the 2 groups' {
                  $result = New-CustomADUser -ConfigPath $script:GrpAddConfigPath `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv')
                  $result.GroupMembership.Added | Should -Contain 'GRP-TEST-1'
                  $result.GroupMembership.Added | Should -Contain 'GRP-TEST-2'
              }

              It 'GroupMembership.Removed is empty for a new account' {
                  $result = New-CustomADUser -ConfigPath $script:GrpAddConfigPath `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv')
                  $result.GroupMembership.Removed.Count | Should -Be 0
              }
          }

          Context 'replace mode - same behavior as add for a new account' {
              BeforeAll {
                  $replCfg = Join-Path $TestDrive 'grp-replace.json'
                  @'
  {
    "ActiveDirectory": {
      "DefaultOU": "OU=Users,DC=test,DC=local",
      "PasswordPolicy": { "EntropyBits": 40 },
      "Parameters": {
        "Name":           { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom} {Nom}", "Transforms":
  [] } },
        "SamAccountName": { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom}.{Nom}", "Transforms":
  ["ToLower","RemoveSpaces"] } },
        "GivenName":      { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Prenom", "Transforms": [] } },
        "Surname":        { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Nom",    "Transforms": [] } },
        "Enabled":        { "Enabled": true, "ValueRule": { "Type": "Static", "Value": true } }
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

                  Mock 'Get-ADUser' { return $null }
                  Mock 'New-ADUser' { [PSCustomObject]@{ SamAccountName = $SamAccountName; ObjectClass = 'user' } }
                  Mock 'Add-ADGroupMember' {}
                  Mock 'Remove-ADGroupMember' {}
              }

              It 'Add-ADGroupMember is called for the desired groups' {
                  New-CustomADUser -ConfigPath $replCfg `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv') | Out-Null
                  Should -Invoke 'Add-ADGroupMember' -Times 1 -ParameterFilter {
                      $Identity -eq 'GRP-CIBLE'
                  }
              }

              It 'Remove-ADGroupMember is not called for a new account' {
                  New-CustomADUser -ConfigPath $replCfg `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv') | Out-Null
                  Should -Invoke 'Remove-ADGroupMember' -Times 0
              }

              It 'GroupMembership.Behavior = replace' {
                  $result = New-CustomADUser -ConfigPath $replCfg `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv')
                  $result.GroupMembership.Behavior | Should -Be 'replace'
              }
          }

          Context 'Conditional ValueRule - null FalseValue skipped' {
              BeforeAll {
                  $condCfg = Join-Path $TestDrive 'grp-cond.json'
                  @'
  {
    "ActiveDirectory": {
      "DefaultOU": "OU=Users,DC=test,DC=local",
      "PasswordPolicy": { "EntropyBits": 40 },
      "Parameters": {
        "Name":           { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom} {Nom}", "Transforms":
  [] } },
        "SamAccountName": { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom}.{Nom}", "Transforms":
  ["ToLower","RemoveSpaces"] } },
        "GivenName":      { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Prenom", "Transforms": [] } },
        "Surname":        { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Nom",    "Transforms": [] } },
        "Enabled":        { "Enabled": true, "ValueRule": { "Type": "Static", "Value": true } }
      },
      "ADGroupMember": {
        "Enabled": true,
        "Behavior": "add",
        "Membership": [
          { "ValueRule": { "Type": "Static", "Value": "GRP-TOUJOURS" } },
          {
            "ValueRule": {
              "Type": "Conditional",
              "Condition": { "Field": "Statut", "Operator": "Equals", "Value": "Actif" },
              "TrueValue": "GRP-ACTIFS",
              "FalseValue": null
            }
          }
        ]
      }
    }
  }
'@ | Set-Content $condCfg -Encoding UTF8

                  "Prenom;Nom;Statut`nJean;Dupont;Inactif" |
                      Set-Content (Join-Path $TestDrive 'grp-inactif.csv') -Encoding UTF8

                  Mock 'Get-ADUser' { return $null }
                  Mock 'New-ADUser' { [PSCustomObject]@{ SamAccountName = $SamAccountName; ObjectClass = 'user' } }
                  Mock 'Add-ADGroupMember' {}
              }

              It 'Only calls Add-ADGroupMember for the group whose value is not null' {
                  New-CustomADUser -ConfigPath $condCfg `
                      -CsvPath (Join-Path $TestDrive 'grp-inactif.csv') | Out-Null
                  Should -Invoke 'Add-ADGroupMember' -Times 1 -Exactly
              }

              It 'GRP-TOUJOURS is added (non-null result)' {
                  New-CustomADUser -ConfigPath $condCfg `
                      -CsvPath (Join-Path $TestDrive 'grp-inactif.csv') | Out-Null
                  Should -Invoke 'Add-ADGroupMember' -Times 1 -ParameterFilter {
                      $Identity -eq 'GRP-TOUJOURS'
                  }
              }

              It 'GroupMembership.Resolved contains only the non-null group' {
                  $result = New-CustomADUser -ConfigPath $condCfg `
                      -CsvPath (Join-Path $TestDrive 'grp-inactif.csv')
                  $result.GroupMembership.Resolved.Count | Should -Be 1
                  $result.GroupMembership.Resolved | Should -Contain 'GRP-TOUJOURS'
              }
          }

          Context 'WhatIf mode - no AD group call' {
              BeforeAll {
                  Mock 'Get-ADUser' { return $null }
                  Mock 'New-ADUser' {}
                  Mock 'Add-ADGroupMember' {}
              }

              It 'Does not call Add-ADGroupMember in WhatIf mode' {
                  New-CustomADUser -ConfigPath $script:GrpAddConfigPath `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv') `
                      -WhatIf -InformationAction SilentlyContinue | Out-Null
                  Should -Invoke 'Add-ADGroupMember' -Times 0
              }

              It 'GroupMembership remains null in WhatIf mode' {
                  $result = New-CustomADUser -ConfigPath $script:GrpAddConfigPath `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv') `
                      -WhatIf -InformationAction SilentlyContinue
                  $result.GroupMembership | Should -BeNullOrEmpty
              }

              It 'Shows a group value rule that fails as unresolved in the WhatIf preview' {
                  $cfg = Get-Content $script:GrpAddConfigPath -Raw | ConvertFrom-Json
                  $cfg.ActiveDirectory.ADGroupMember.Membership += [PSCustomObject]@{ ValueRule = [PSCustomObject]@{ Type = 'Field' } }
                  $badCfg = Join-Path $TestDrive 'grp-whatif-unresolved.json'
                  $cfg | ConvertTo-Json -Depth 10 | Set-Content $badCfg -Encoding UTF8

                  New-CustomADUser -ConfigPath $badCfg -CsvPath (Join-Path $TestDrive 'grp-users.csv') `
                      -WhatIf -InformationAction SilentlyContinue -InformationVariable iv | Out-Null

                  $preview = ($iv | ForEach-Object { "$($_.MessageData)" }) -join "`n"
                  $preview | Should -Match 'ADGroupMember \(add\): GRP-TEST-1, GRP-TEST-2, <unresolved: .*Field'
                  Should -Invoke 'Add-ADGroupMember' -Times 0
              }
          }

          Context 'Add-ADGroupMember error - non-terminating' {
              BeforeAll {
                  Mock 'Get-ADUser' { return $null }
                  Mock 'New-ADUser' { [PSCustomObject]@{ SamAccountName = $SamAccountName; ObjectClass = 'user' } }
                  Mock 'Add-ADGroupMember' { throw 'Group not found' }
              }

              It 'Writes a non-terminating error for each failed group' {
                  $errors = @()
                  New-CustomADUser -ConfigPath $script:GrpAddConfigPath `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv') `
                      -ErrorAction SilentlyContinue -ErrorVariable errors | Out-Null
                  $errors.Count | Should -BeGreaterThan 0
              }

              It 'Status remains Created despite the group error' {
                  $result = New-CustomADUser -ConfigPath $script:GrpAddConfigPath `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv') `
                      -ErrorAction SilentlyContinue
                  $result.Status | Should -Be 'Created'
              }

              It 'GroupMembership.Errors contains the error message' {
                  $result = New-CustomADUser -ConfigPath $script:GrpAddConfigPath `
                      -CsvPath (Join-Path $TestDrive 'grp-users.csv') `
                      -ErrorAction SilentlyContinue
                  $result.GroupMembership.Errors.Count | Should -BeGreaterThan 0
              }
          }
      }

Describe 'New-CustomADUser - batch pre-flight' {
    BeforeAll {
        # SamAccountName is the last name only, so two Duponts are namesakes; EmployeeID is the HR key.
        $script:PfConfigPath = Join-Path $TestDrive 'preflight.json'
        $script:PfCsvPath    = Join-Path $TestDrive 'preflight.csv'
        @'
{
  "Default": {
    "ActiveDirectory": {
      "DefaultOU": "OU=Users,DC=test,DC=local",
      "PasswordPolicy": { "EntropyBits": 40 },
      "Parameters": {
        "Name":           { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom} {Nom}", "Transforms": [] } },
        "SamAccountName": { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Nom}", "Transforms": ["ToLower"] } },
        "EmployeeID":     { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "IdentifiantRH", "Transforms": [] } }
      }
    }
  },
  "Admin0": {
    "ActiveDirectory": {
      "Parameters": {
        "Name":           { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom} {Nom} adm", "Transforms": [] } },
        "SamAccountName": { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Nom}", "Transforms": ["ToLower"] } }
      }
    }
  }
}
'@ | Set-Content $script:PfConfigPath -Encoding UTF8

        function script:Set-PreflightCsv {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Writes test input to TestDrive only.')]
            param([string[]]$Row)
            Set-Content -Path $script:PfCsvPath -Value (@('Prenom;Nom;IdentifiantRH;Roles') + $Row) -Encoding UTF8
        }

        Mock 'Get-ADUser' { return $null }
        Mock 'New-ADUser' { [PSCustomObject]@{ SamAccountName = $SamAccountName; ObjectClass = 'user' } }
    }

    It 'Creates neither namesake, writes IdentityCollision for each, and creates the other rows' {
        Set-PreflightCsv -Row 'Jean;Dupont;RH1;', 'Anna;Smith;RH2;', 'Marie;Dupont;RH3;'

        $output = @(New-CustomADUser -ConfigPath $script:PfConfigPath -CsvPath $script:PfCsvPath 2>&1)

        $errors = @($output | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] })
        @($errors.FullyQualifiedErrorId) | Should -Be @('IdentityCollision,New-CustomADUser', 'IdentityCollision,New-CustomADUser')
        $errors[0].Exception.Message | Should -Be ("AD account 'dupont' (CSV line 2, Role: Default) is also the identity of CSV line 4 (Role: Default), " +
            'with a different or missing HR key: none of these rows is processed. Check for namesakes.')
        $errors | ForEach-Object { $_.Exception.Message | Should -Not -BeLike '*RH*' }
        @($output | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] } | ForEach-Object { $_.SamAccountName }) | Should -Be @('smith')
        Should -Invoke 'New-ADUser' -Times 1 -Exactly
        Should -Invoke 'Get-ADUser' -Times 1 -Exactly
    }

    It 'Stops namesakes under -WhatIf too' {
        Set-PreflightCsv -Row 'Jean;Dupont;RH1;', 'Marie;Dupont;RH3;'

        $output = @(New-CustomADUser -ConfigPath $script:PfConfigPath -CsvPath $script:PfCsvPath -WhatIf 2>&1)

        @($output | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] }) | Should -HaveCount 2
        @($output | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] }) | Should -HaveCount 0
    }

    It 'Is not a collision when the EmployeeID is the same (the same person twice)' {
        Set-PreflightCsv -Row 'Jean;Dupont;RH1;', 'Jean;Dupont;RH1;'

        $output = @(New-CustomADUser -ConfigPath $script:PfConfigPath -CsvPath $script:PfCsvPath 2>&1)

        @($output | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] }) | Should -HaveCount 0
        Should -Invoke 'New-ADUser' -Times 2 -Exactly
    }

    It 'Is a collision when a profile has no EmployeeID, but not for one line under two roles' {
        Set-PreflightCsv -Row 'Jean;Dupont;RH1;Default,Admin0', 'Marie;Dupont;RH3;Admin0'

        $output = @(New-CustomADUser -ConfigPath $script:PfConfigPath -CsvPath $script:PfCsvPath 2>&1)

        $errors = @($output | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] })
        $errors | Should -HaveCount 3
        $errors[0].Exception.Message | Should -BeLike "*(CSV line 2, Role: Default) is also the identity of CSV line 3 (Role: Admin0),*"
        Should -Invoke 'New-ADUser' -Times 0 -Exactly
    }

    It 'Counts the collisions as Failed in the summary' {
        $logFolder = Join-Path $TestDrive 'pflogs'
        $config = (Get-Content $script:PfConfigPath -Raw) -replace '^\{', ('{ "Logging": { "Enabled": true, "Mode": "File", "File": { "Path": "' + ($logFolder -replace '\\', '\\') + '", "FileName": "run.log" } },')
        $loggedConfig = Join-Path $TestDrive 'preflight-log.json'
        Set-Content -Path $loggedConfig -Value $config -Encoding UTF8
        Set-PreflightCsv -Row 'Jean;Dupont;RH1;', 'Marie;Dupont;RH3;'

        $null = New-CustomADUser -ConfigPath $loggedConfig -CsvPath $script:PfCsvPath 2>&1

        Get-Content -Path (Join-Path $logFolder 'run.log') -Raw | Should -BeLike '*Created=0, AlreadyExists=0, Failed=2, WhatIf=0*'
    }
}

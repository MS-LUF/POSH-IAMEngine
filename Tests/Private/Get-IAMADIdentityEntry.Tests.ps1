BeforeAll {
    . "$PSScriptRoot\..\..\Private\ConvertTo-IAMNoDiacritics.ps1"
    . "$PSScriptRoot\..\..\Private\Limit-IAMFieldLength.ps1"
    . "$PSScriptRoot\..\..\Private\Resolve-IAMTemplate.ps1"
    . "$PSScriptRoot\..\..\Private\Invoke-IAMValueRule.ps1"
    . "$PSScriptRoot\..\..\Private\Resolve-IAMConfigProfiles.ps1"
    . "$PSScriptRoot\..\..\Private\Get-IAMADIdentityEntry.ps1"

    $script:Config = @'
{
  "Default": {
    "ActiveDirectory": {
      "FieldConstraints": { "Nom": { "MaxLength": 4 } },
      "Parameters": {
        "SamAccountName": { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom}.{Nom}", "Transforms": ["ToLower"] } },
        "EmployeeID":     { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "IdentifiantRH" } }
      }
    }
  },
  "Admin0": {
    "ActiveDirectory": {
      "Parameters": {
        "SamAccountName": { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "adm-{Nom}", "Transforms": ["ToLower"] } },
        "EmployeeID":     { "Enabled": false, "ValueRule": { "Type": "Field", "Field": "IdentifiantRH" } }
      }
    }
  },
  "Broken": {
    "ActiveDirectory": {
      "Parameters": {
        "SamAccountName": { "Enabled": true, "ValueRule": { "Type": "Unknown" } }
      }
    }
  }
}
'@ | ConvertFrom-Json

    $script:Profiles = Resolve-IAMConfigProfiles -Config $script:Config -ConfigPath 'config.json'

    function script:Get-TestUser {
        param([string]$Prenom, [string]$Nom, [string]$Id, [string]$Roles)
        [PSCustomObject]@{ Prenom = $Prenom; Nom = $Nom; IdentifiantRH = $Id; Roles = $Roles }
    }
}

Describe 'Get-IAMADIdentityEntry' {

    It 'Gives each row its CSV line, SamAccountName and EmployeeID, with the FieldConstraints applied' {
        $entries = @(Get-IAMADIdentityEntry -Profiles $script:Profiles -Users @(
                (Get-TestUser -Prenom 'Jean' -Nom 'Dupont' -Id 'RH1')
                (Get-TestUser -Prenom 'Anna' -Nom 'Smith' -Id 'RH2')
            ))

        $entries | Should -HaveCount 2
        $entries[0].Line | Should -Be 2
        $entries[0].Role | Should -Be 'Default'
        $entries[0].Identity | Should -Be 'jean.dupo'
        $entries[0].Key | Should -Be 'RH1'
        $entries[1].Line | Should -Be 3
    }

    It 'Gives one entry per role, and no key when the profile does not enable EmployeeID' {
        $entries = @(Get-IAMADIdentityEntry -Profiles $script:Profiles -Users @(
                (Get-TestUser -Prenom 'Jean' -Nom 'Dupont' -Id 'RH1' -Roles 'Default, admin0')
            ))

        @($entries.Role) | Should -Be @('Default', 'admin0')
        $entries[1].Identity | Should -Be 'adm-dupont'
        $entries[1].Key | Should -BeNullOrEmpty
    }

    It 'Gives no entry for an unknown role or a rule that fails, and keeps counting the lines' {
        $entries = @(Get-IAMADIdentityEntry -Profiles $script:Profiles -Users @(
                (Get-TestUser -Prenom 'Jean' -Nom 'Dupont' -Id 'RH1' -Roles 'Nobody')
                (Get-TestUser -Prenom 'Anna' -Nom 'Smith' -Id 'RH2' -Roles 'Broken')
                (Get-TestUser -Prenom 'Marie' -Nom 'Martin' -Id 'RH3')
            ))

        $entries | Should -HaveCount 1
        $entries[0].Line | Should -Be 4
    }

    It 'Gives no key for an empty EmployeeID' {
        $entries = @(Get-IAMADIdentityEntry -Profiles $script:Profiles -Users @((Get-TestUser -Prenom 'Jean' -Nom 'Dupont' -Id ' ')))

        $entries[0].Key | Should -BeNullOrEmpty
    }

    It 'Returns nothing for no row' {
        @(Get-IAMADIdentityEntry -Profiles $script:Profiles -Users @()) | Should -HaveCount 0
    }
}

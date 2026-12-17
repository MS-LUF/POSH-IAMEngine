BeforeAll {
    . "$PSScriptRoot\..\..\Private\ConvertTo-IAMNoDiacritics.ps1"
    . "$PSScriptRoot\..\..\Private\Limit-IAMFieldLength.ps1"
    . "$PSScriptRoot\..\..\Private\Resolve-IAMTemplate.ps1"
    . "$PSScriptRoot\..\..\Private\Invoke-IAMValueRule.ps1"
    . "$PSScriptRoot\..\..\Private\Find-IAMIdentityCollision.ps1"
    . "$PSScriptRoot\..\..\Private\Resolve-IAMConfigProfiles.ps1"
    . "$PSScriptRoot\..\..\Private\Import-IAMBackendPlugin.ps1"
    . "$PSScriptRoot\..\..\Private\Invoke-IAMBackendRun.ps1"
    . "$PSScriptRoot\..\..\Private\Test-IAMEventLogSourceExists.ps1"
    . "$PSScriptRoot\..\..\Private\Write-IAMFileLogEntry.ps1"
    . "$PSScriptRoot\..\..\Private\Write-IAMEventLogEntry.ps1"
    . "$PSScriptRoot\..\..\Private\Write-IAMLog.ps1"
    . "$PSScriptRoot\..\..\Public\New-CustomBackendUser.ps1"

    # The fake plugin (Tests\Stubs\Modules\IAMENGINE.FakeBackend) implements the plugin contract and records
    # every call: these tests run the real dispatch without any backend.
    $script:OriginalModulePath = $env:PSModulePath
    $stubModules = (Resolve-Path "$PSScriptRoot\..\Stubs\Modules").ProviderPath
    $env:PSModulePath = $stubModules + [System.IO.Path]::PathSeparator + $env:PSModulePath
    Import-Module 'IAMENGINE.FakeBackend' -Force

    $script:ConfigPath = Join-Path $TestDrive 'config.json'
    $script:CsvPath    = Join-Path $TestDrive 'users.csv'

    $script:BaseConfig = @'
{
  "Backends": {
    "Fake": { "Module": "IAMENGINE.FakeBackend", "Domain": "contoso.example" }
  },
  "Default": {
    "Fake": {
      "Parameters": {
        "FirstName":   { "Enabled": true,  "ValueRule": { "Type": "Field",    "Field": "Prenom" } },
        "LastName":    { "Enabled": true,  "ValueRule": { "Type": "Field",    "Field": "Nom" } },
        "Email":       { "Enabled": true,  "ValueRule": { "Type": "Template", "Template": "{Prenom}.{Nom}@contoso.example", "Transforms": ["ToLower", "RemoveDiacritics"] } },
        "Phone":       { "Enabled": true,  "ValueRule": { "Type": "Field",    "Field": "Telephone" } },
        "Description": { "Enabled": false, "ValueRule": { "Type": "Static",   "Value": "ignored" } }
      }
    }
  },
  "Admin0": {
    "Fake": {
      "Parameters": {
        "FirstName": { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Prenom" } },
        "LastName":  { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Nom}-adm" } }
      }
    }
  }
}
'@

    # Writes the config (optionally changed) and the CSV for one test.
    function script:Set-TestInput {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Writes test input to TestDrive only.')]
        param([string]$Config = $script:BaseConfig, [string[]]$Row = @('Jean;Dupont;+33100000001;'))
        Set-Content -Path $script:ConfigPath -Value $Config -Encoding UTF8
        Set-Content -Path $script:CsvPath -Value (@('Prenom;Nom;Telephone;Roles') + $Row) -Encoding UTF8
    }

    # Runs the cmdlet and splits its output: result objects, error records and warnings.
    function script:Invoke-TestRun {
        param([hashtable]$Extra = @{})
        $output = @(New-CustomBackendUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath @Extra 2>&1 3>&1)
        @{
            Results  = @($output | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] -and $_ -isnot [System.Management.Automation.WarningRecord] })
            Errors   = @($output | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] })
            Warnings = @($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
        }
    }
}

AfterAll {
    Remove-Module -Name 'IAMENGINE.FakeBackend' -Force -ErrorAction SilentlyContinue
    $env:PSModulePath = $script:OriginalModulePath
}

Describe 'New-CustomBackendUser' {

    BeforeEach {
        Initialize-FakeBackend
        Set-TestInput
    }

    # -----------------------------------------------------------------------
    Context 'Successful creation' {
        It 'Returns the plugin result for each account, with Status = Created' {
            $run = Invoke-TestRun

            $run.Errors | Should -HaveCount 0
            $run.Results | Should -HaveCount 1
            $run.Results[0].Status | Should -Be 'Created'
            $run.Results[0].Identity | Should -Be 'f-jean'
            $run.Results[0].Role | Should -Be 'Default'
        }

        It 'Sets InputRow to the CSV row' {
            $run = Invoke-TestRun

            $run.Results[0].InputRow.Prenom | Should -Be 'Jean'
            $run.Results[0].InputRow.Telephone | Should -Be '+33100000001'
        }

        It 'Passes the resolved values of the enabled parameters only' {
            $null = Invoke-TestRun

            $account = @(Get-FakeBackendCall -Name 'New-IAMBackendAccount')[0].Parameters.Account
            $account['FirstName'] | Should -Be 'Jean'
            $account['LastName'] | Should -Be 'Dupont'
            $account['Email'] | Should -Be 'jean.dupont@contoso.example'
            $account['Phone'] | Should -Be '+33100000001'
            $account.ContainsKey('Description') | Should -BeFalse
        }

        It 'Does not pass parameters whose value resolves to an empty string' {
            Set-TestInput -Row 'Jean;Dupont;;'

            $null = Invoke-TestRun

            @(Get-FakeBackendCall -Name 'New-IAMBackendAccount')[0].Parameters.Account.ContainsKey('Phone') | Should -BeFalse
        }

        It 'Runs the contract in order: describe, check the configuration, find the identities, connect, create, disconnect' {
            Set-TestInput -Row 'Jean;Dupont;;', 'Anna;Smith;;'

            $null = Invoke-TestRun

            @(Get-FakeBackendCall | ForEach-Object { $_.Name }) | Should -Be @(
                'Get-IAMBackendInfo', 'Test-IAMBackendConfiguration', 'Get-IAMBackendIdentity', 'Get-IAMBackendIdentity',
                'Connect-IAMBackend', 'New-IAMBackendAccount', 'New-IAMBackendAccount', 'Disconnect-IAMBackend'
            )
        }

        It 'Gives the plugin the Backends block and a map of role to profile block' {
            $null = Invoke-TestRun

            $check = @(Get-FakeBackendCall -Name 'Test-IAMBackendConfiguration')[0].Parameters
            $check.BackendConfiguration.Domain | Should -Be 'contoso.example'
            @($check.ProfileConfiguration.Keys | Sort-Object) | Should -Be @('Admin0', 'Default')
            $check.ProfileConfiguration['Default'].Parameters.FirstName.Enabled | Should -BeTrue
            @(Get-FakeBackendCall -Name 'Connect-IAMBackend')[0].Parameters.BackendConfiguration.Module | Should -Be 'IAMENGINE.FakeBackend'
        }

        It 'Passes WhatIf = $false explicitly outside a preview' {
            $null = Invoke-TestRun

            @(Get-FakeBackendCall -Name 'New-IAMBackendAccount')[0].Parameters.WhatIf | Should -BeFalse
        }
    }

    # -----------------------------------------------------------------------
    Context 'Roles' {
        It 'Creates one account per role listed in the Roles column, with that role profile' {
            Set-TestInput -Row 'Jean;Dupont;;Default,Admin0'

            $run = Invoke-TestRun

            $run.Results | Should -HaveCount 2
            $calls = @(Get-FakeBackendCall -Name 'New-IAMBackendAccount')
            $calls[0].Parameters.Role | Should -Be 'Default'
            $calls[1].Parameters.Role | Should -Be 'Admin0'
            $calls[1].Parameters.Account['LastName'] | Should -Be 'Dupont-adm'
            $calls[1].Parameters.Account.ContainsKey('Email') | Should -BeFalse
        }

        It 'Writes RoleNotFoundInConfig for an unknown role and processes the other roles' {
            Set-TestInput -Row 'Jean;Dupont;;Admin9,Admin0'

            $run = Invoke-TestRun

            $run.Results | Should -HaveCount 1
            $run.Results[0].Role | Should -Be 'Admin0'
            $run.Errors | Should -HaveCount 1
            $run.Errors[0].FullyQualifiedErrorId | Should -BeLike 'RoleNotFoundInConfig*'
        }

        It 'Matches role names case-insensitively' {
            Set-TestInput -Row 'Jean;Dupont;;admin0'

            (Invoke-TestRun).Results[0].Role | Should -Be 'admin0'
        }
    }

    # -----------------------------------------------------------------------
    Context 'Per-account failures do not stop the run' {
        It 'Returns AlreadyExists and Failed results with the plugin errors, and goes on' {
            Initialize-FakeBackend -Outcome @{ Jean = 'AlreadyExists'; Anna = 'Failed' }
            Set-TestInput -Row 'Jean;Dupont;;', 'Anna;Smith;;', 'Marie;Martin;;'

            $run = Invoke-TestRun

            @($run.Results | ForEach-Object { $_.Status }) | Should -Be @('AlreadyExists', 'Failed', 'Created')
            @($run.Errors | ForEach-Object { ($_.FullyQualifiedErrorId -split ',')[0] }) | Should -Be @('FakeBackendAlreadyExists', 'FakeBackendFailed')
        }

        It 'Writes ValueRuleResolutionFailed for a value rule that fails, without calling the plugin for that row' {
            $config = $script:BaseConfig -replace '"Type": "Field",    "Field": "Telephone"', '"Type": "Unknown"'
            Set-TestInput -Config $config -Row 'Jean;Dupont;;', 'Anna;Smith;;Admin0'

            $run = Invoke-TestRun

            $run.Errors | Should -HaveCount 1
            $run.Errors[0].FullyQualifiedErrorId | Should -BeLike 'ValueRuleResolutionFailed*'
            $run.Errors[0].Exception.Message | Should -BeLike "*Jean Dupont*Parameter 'Phone'*"
            $run.Results | Should -HaveCount 1
            $run.Results[0].Role | Should -Be 'Admin0'
        }

        It 'Writes BackendNoResult when the plugin returns nothing' {
            Initialize-FakeBackend -Outcome @{ Jean = 'None' }

            $run = Invoke-TestRun

            $run.Results | Should -HaveCount 0
            $run.Errors[0].FullyQualifiedErrorId | Should -BeLike 'BackendNoResult*'
        }
    }

    # -----------------------------------------------------------------------
    Context '-ErrorAction reaches the plugin' {
        BeforeEach {
            Initialize-FakeBackend -Outcome @{ Anna = 'Failed' }
            Set-TestInput -Row 'Jean;Dupont;;', 'Anna;Smith;;', 'Marie;Martin;;'
        }

        It 'Does not pass -ErrorAction when it is not given' {
            $null = Invoke-TestRun

            @(Get-FakeBackendCall -Name 'New-IAMBackendAccount')[0].Parameters.ContainsKey('ErrorAction') | Should -BeFalse
        }

        It 'SilentlyContinue silences the plugin errors, and every result is still returned' {
            $run = Invoke-TestRun -Extra @{ ErrorAction = 'SilentlyContinue' }

            $run.Errors | Should -HaveCount 0
            @($run.Results | ForEach-Object { $_.Status }) | Should -Be @('Created', 'Failed', 'Created')
            @(Get-FakeBackendCall -Name 'New-IAMBackendAccount')[0].Parameters.ErrorAction | Should -Be 'SilentlyContinue'
        }

        It 'Stop stops the run at the first refused account, after disconnecting' {
            $thrown = { New-CustomBackendUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath -ErrorAction Stop } |
                Should -Throw -PassThru

            $thrown.FullyQualifiedErrorId | Should -BeLike 'FakeBackendFailed*'
            @(Get-FakeBackendCall -Name 'New-IAMBackendAccount') | Should -HaveCount 2
            (@(Get-FakeBackendCall) | Select-Object -Last 1).Name | Should -Be 'Disconnect-IAMBackend'
        }
    }

    # -----------------------------------------------------------------------
    Context 'A plugin error that stops the run' {
        It 'Stops with the plugin error, after disconnecting, and processes no further row' {
            Initialize-FakeBackend -Outcome @{ Anna = 'Throw' }
            Set-TestInput -Row 'Jean;Dupont;;', 'Anna;Smith;;', 'Marie;Martin;;'

            { New-CustomBackendUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath } |
                Should -Throw -ErrorId 'FakeBackendAuthenticationFailed,New-CustomBackendUser'

            @(Get-FakeBackendCall -Name 'New-IAMBackendAccount') | Should -HaveCount 2
            @(Get-FakeBackendCall -Name 'Disconnect-IAMBackend') | Should -HaveCount 1
            (@(Get-FakeBackendCall) | Select-Object -Last 1).Name | Should -Be 'Disconnect-IAMBackend'
        }
    }

    # -----------------------------------------------------------------------
    Context 'WhatIf and Confirm' {
        It 'Passes -WhatIf to the plugin, which returns WhatIf results; connects and disconnects anyway' {
            $run = Invoke-TestRun -Extra @{ WhatIf = $true }

            $run.Results[0].Status | Should -Be 'WhatIf'
            @(Get-FakeBackendCall -Name 'New-IAMBackendAccount')[0].Parameters.WhatIf | Should -BeTrue
            @(Get-FakeBackendCall -Name 'Connect-IAMBackend') | Should -HaveCount 1
            @(Get-FakeBackendCall -Name 'Disconnect-IAMBackend') | Should -HaveCount 1
        }

        It 'Passes -Confirm to the plugin when it is given' {
            $null = Invoke-TestRun -Extra @{ Confirm = $false }

            @(Get-FakeBackendCall -Name 'New-IAMBackendAccount')[0].Parameters.Confirm | Should -BeFalse
        }

        It 'Does not pass -Confirm when it is not given' {
            $null = Invoke-TestRun

            @(Get-FakeBackendCall -Name 'New-IAMBackendAccount')[0].Parameters.Confirm | Should -BeNullOrEmpty
        }
    }

    # -----------------------------------------------------------------------
    Context 'Backend selection' {
        It 'Uses -Backend, matched case-insensitively' {
            $null = New-CustomBackendUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath -Backend 'fake'

            @(Get-FakeBackendCall -Name 'New-IAMBackendAccount') | Should -HaveCount 1
        }

        It 'Requires -Backend when several backends are declared' {
            $config = $script:BaseConfig -replace '"Backends": \{', '"Backends": { "Other": { "Module": "x" },'
            Set-TestInput -Config $config

            { New-CustomBackendUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath } |
                Should -Throw -ErrorId 'BackendNotDefined,New-CustomBackendUser' -ExpectedMessage '*exactly one backend*declared: Other, Fake*'
        }

        It 'Refuses a backend that is not declared' {
            { New-CustomBackendUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath -Backend 'EntraID' } |
                Should -Throw -ErrorId 'BackendNotDefined,New-CustomBackendUser' -ExpectedMessage "*Backend 'EntraID' is not declared*"
        }

        It 'Refuses a configuration without a Backends section' {
            Set-TestInput -Config '{ "Default": { "Fake": { "Parameters": {} } } }'

            { New-CustomBackendUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath } |
                Should -Throw -ErrorId 'BackendNotDefined,New-CustomBackendUser' -ExpectedMessage '*declared: none*'
        }

        It 'Refuses a backend that no profile uses (MissingConfigSection)' {
            $config = $script:BaseConfig -replace '"Fake": \{\s*"Parameters"', '"Other": { "Parameters"'
            Set-TestInput -Config $config

            { New-CustomBackendUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath } |
                Should -Throw -ErrorId 'MissingConfigSection,New-CustomBackendUser' -ExpectedMessage "*no profile with a*'Fake' section*"
        }
    }

    # -----------------------------------------------------------------------
    Context 'Refusals before any account' {
        It 'Stops with BackendPluginRejected when the plugin lacks the NewAccount capability' {
            Initialize-FakeBackend -Capabilities @('SetAccount')

            { New-CustomBackendUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath } |
                Should -Throw -ErrorId 'BackendPluginRejected,New-CustomBackendUser' -ExpectedMessage "*'NewAccount' capability*"
            @(Get-FakeBackendCall -Name 'Connect-IAMBackend') | Should -HaveCount 0
        }

        It 'Stops with BackendPluginRejected when the plugin module cannot be loaded' {
            Set-TestInput -Config ($script:BaseConfig -replace 'IAMENGINE.FakeBackend', 'IAMENGINE.NoSuchBackend')

            { New-CustomBackendUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath } |
                Should -Throw -ErrorId 'BackendPluginRejected,New-CustomBackendUser' -ExpectedMessage '*IAMENGINE.NoSuchBackend*'
        }

        It 'Stops with BackendInvalidConfiguration when the plugin refuses the configuration, before connecting' {
            Initialize-FakeBackend -ConfigurationError 'Synthetic: Domain is required.'

            { New-CustomBackendUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath } |
                Should -Throw -ErrorId 'BackendInvalidConfiguration,New-CustomBackendUser' -ExpectedMessage '*Synthetic: Domain is required.*'
            @(Get-FakeBackendCall -Name 'Connect-IAMBackend') | Should -HaveCount 0
        }

        It 'Stops with the plugin connection error, and creates nothing' {
            Initialize-FakeBackend -ConnectionError 'Synthetic: no smart card.'

            { New-CustomBackendUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath } |
                Should -Throw -ErrorId 'FakeBackendConnectionFailed,New-CustomBackendUser' -ExpectedMessage '*no smart card*'
            @(Get-FakeBackendCall -Name 'New-IAMBackendAccount') | Should -HaveCount 0
        }

        It 'Stops with InvalidConfig when the file is not JSON' {
            Set-TestInput -Config '{ not json'

            { New-CustomBackendUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath } |
                Should -Throw -ErrorId 'InvalidConfig,New-CustomBackendUser'
        }
    }

    # -----------------------------------------------------------------------
    Context 'Group membership' {
        BeforeAll {
            # The Default profile with a GroupMember section: a Static group, a Template group, and an empty name.
            function script:Get-GroupConfig {
                param([string]$Enabled = 'true', [string]$Membership = (
                        '{ "ValueRule": { "Type": "Static", "Value": "GRP-STAFF" } }, ' +
                        '{ "ValueRule": { "Type": "Template", "Template": "GRP-{Nom}", "Transforms": ["ToUpper"] } }, ' +
                        '{ "ValueRule": { "Type": "Static", "Value": "" } }'), [string]$Logging = '')
                $section = '"Description": { "Enabled": false } }, "GroupMember": { "Enabled": ' + $Enabled +
                    ', "Behavior": "add", "Membership": [ ' + $Membership + ' ] '
                $config = $script:BaseConfig -replace '"Description": \{ "Enabled": false, "ValueRule": \{ "Type": "Static",   "Value": "ignored" \} \}', $section
                if ($Logging) { $config = $config -replace '^\{', ('{' + $Logging) }
                $config
            }
        }

        It 'Adds a created account to the resolved groups, skipping empty names, and sets GroupMembership' {
            Set-TestInput -Config (Get-GroupConfig) -Row 'Jean;Dupont;;'

            $run = Invoke-TestRun

            $run.Errors | Should -HaveCount 0
            $run.Warnings | Should -HaveCount 0
            $call = @(Get-FakeBackendCall -Name 'Add-IAMBackendGroupMember')
            $call | Should -HaveCount 1
            $call[0].Parameters.Identity | Should -Be 'f-jean'
            $call[0].Parameters.Role | Should -Be 'Default'
            $call[0].Parameters.Group | Should -Be @('GRP-STAFF', 'GRP-DUPONT')
            $call[0].Parameters.Account['FirstName'] | Should -Be 'Jean'
            $run.Results[0].Status | Should -Be 'Created'
            $run.Results[0].GroupMembership.Added | Should -Be @('GRP-STAFF', 'GRP-DUPONT')
        }

        It 'Adds the groups after the account, in the contract order' {
            Set-TestInput -Config (Get-GroupConfig) -Row 'Jean;Dupont;;'

            $null = Invoke-TestRun

            @(Get-FakeBackendCall | ForEach-Object { $_.Name }) | Should -Be @(
                'Get-IAMBackendInfo', 'Test-IAMBackendConfiguration', 'Get-IAMBackendIdentity', 'Connect-IAMBackend',
                'New-IAMBackendAccount', 'Add-IAMBackendGroupMember', 'Disconnect-IAMBackend'
            )
        }

        It 'Keeps the account Created when a group is pending or fails, and goes on' {
            Initialize-FakeBackend -GroupOutcome @{ 'GRP-STAFF' = 'Pending'; 'GRP-DUPONT' = 'Failed' }
            Set-TestInput -Config (Get-GroupConfig) -Row 'Jean;Dupont;;', 'Anna;Smith;;'

            $run = Invoke-TestRun

            @($run.Results | ForEach-Object { $_.Status }) | Should -Be @('Created', 'Created')
            $run.Results[0].GroupMembership.Pending | Should -Be @('GRP-STAFF')
            $run.Results[0].GroupMembership.Failed | Should -Be @('GRP-DUPONT')
            $run.Results[1].GroupMembership.Added | Should -Be @('GRP-SMITH')
            $run.Errors | Should -HaveCount 1
            $run.Errors[0].FullyQualifiedErrorId | Should -BeLike 'FakeBackendGroupFailed*'
        }

        It 'Adds no group to an account that was not created: <Outcome>' -TestCases @(@{ Outcome = 'AlreadyExists' }, @{ Outcome = 'Failed' }) {
            param($Outcome)
            Initialize-FakeBackend -Outcome @{ Jean = $Outcome }
            Set-TestInput -Config (Get-GroupConfig) -Row 'Jean;Dupont;;'

            $run = Invoke-TestRun

            @(Get-FakeBackendCall -Name 'Add-IAMBackendGroupMember') | Should -HaveCount 0
            $run.Results[0].GroupMembership | Should -BeNullOrEmpty
        }

        It 'Adds no group when GroupMember is disabled' {
            Set-TestInput -Config (Get-GroupConfig -Enabled 'false') -Row 'Jean;Dupont;;'

            $null = Invoke-TestRun

            @(Get-FakeBackendCall -Name 'Add-IAMBackendGroupMember') | Should -HaveCount 0
        }

        It 'Sends no group request under -WhatIf' {
            Set-TestInput -Config (Get-GroupConfig) -Row 'Jean;Dupont;;'

            $run = Invoke-TestRun -Extra @{ WhatIf = $true }

            $run.Results[0].Status | Should -Be 'WhatIf'
            @(Get-FakeBackendCall -Name 'Add-IAMBackendGroupMember') | Should -HaveCount 0
        }

        It 'Records a group value rule that fails in GroupMembership.Errors, and adds the other groups' {
            Set-TestInput -Config (Get-GroupConfig -Membership '{ "ValueRule": { "Type": "Unknown" } }, { "ValueRule": { "Type": "Static", "Value": "GRP-STAFF" } }') -Row 'Jean;Dupont;;'

            $run = Invoke-TestRun

            $run.Results[0].Status | Should -Be 'Created'
            $run.Results[0].GroupMembership.Added | Should -Be @('GRP-STAFF')
            @($run.Results[0].GroupMembership.Errors) | Should -HaveCount 1
            $run.Results[0].GroupMembership.Errors[0] | Should -BeLike "ValueRule: Unknown ValueRule type*"
        }

        It 'Stops the run on a plugin error while adding groups, after disconnecting' {
            Initialize-FakeBackend -GroupOutcome @{ 'GRP-STAFF' = 'Throw' }
            Set-TestInput -Config (Get-GroupConfig) -Row 'Jean;Dupont;;', 'Anna;Smith;;'

            { New-CustomBackendUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath } |
                Should -Throw -ErrorId 'FakeBackendAuthenticationFailed,New-CustomBackendUser'

            @(Get-FakeBackendCall -Name 'New-IAMBackendAccount') | Should -HaveCount 1
            (@(Get-FakeBackendCall) | Select-Object -Last 1).Name | Should -Be 'Disconnect-IAMBackend'
        }

        It 'Warns that groups are skipped when the plugin lacks the GroupMember capability' {
            Initialize-FakeBackend -Capabilities @('NewAccount', 'SetAccount', 'Identity')
            Set-TestInput -Config (Get-GroupConfig) -Row 'Jean;Dupont;;'

            $run = Invoke-TestRun

            $run.Warnings | Should -HaveCount 1
            $run.Warnings[0].Message | Should -BeLike "Profile 'Default': GroupMember is enabled, but plugin IAMENGINE.FakeBackend 1.0.0 does not provide the GroupMember capability; groups are skipped."
            @(Get-FakeBackendCall -Name 'Add-IAMBackendGroupMember') | Should -HaveCount 0
            $run.Results[0].Status | Should -Be 'Created'
        }

        It 'Logs added, pending and failed groups, and the groups a preview would add' {
            $logFolder = Join-Path $TestDrive 'grouplogs'
            Remove-Item -Path $logFolder -Recurse -Force -ErrorAction SilentlyContinue
            $logging = '"Logging": { "Enabled": true, "Mode": "File", "File": { "Path": "' + ($logFolder -replace '\\', '\\') + '", "FileName": "run.log" } },'
            Initialize-FakeBackend -GroupOutcome @{ 'GRP-STAFF' = 'Pending'; 'GRP-SMITH' = 'Failed' }
            Set-TestInput -Config (Get-GroupConfig -Logging $logging) -Row 'Jean;Dupont;;', 'Anna;Smith;;'

            $null = Invoke-TestRun
            $null = Invoke-TestRun -Extra @{ WhatIf = $true }

            $log = Get-Content -Path (Join-Path $logFolder 'run.log') -Raw
            $log | Should -BeLike "*Added Fake account 'f-jean' to groups: GRP-DUPONT (Role: Default).*"
            $log | Should -BeLike "*Fake account 'f-jean': membership pending approval for groups: GRP-STAFF (Role: Default).*"
            $log | Should -BeLike "*Fake account 'f-anna' could not be added to groups: GRP-SMITH (Role: Default): f-anna: group GRP-SMITH failed: synthetic.*"
            $log | Should -BeLike "*WhatIf: would add Fake account 'f-jean' to groups: GRP-STAFF, GRP-DUPONT (Role: Default).*"
        }
    }

    # -----------------------------------------------------------------------
    Context 'Stages and the statuses that are not failures (contract 1.1)' {
        BeforeAll {
            # The Default profile with one static group, and a file log, for the stage tests.
            $script:StageLogFolder = Join-Path $TestDrive 'stage-logs'
            $logging = '"Logging": { "Enabled": true, "MinimumLevel": "Information", "Mode": "File", "File": { "Path": "' +
                ($script:StageLogFolder -replace '\\', '\\') + '", "FileName": "run.log" } },'
            $section = '"Description": { "Enabled": false } }, "GroupMember": { "Enabled": true, "Behavior": "add", ' +
                '"Membership": [ { "ValueRule": { "Type": "Static", "Value": "GRP-STAFF" } } ] '
            $script:StageConfig = ($script:BaseConfig -replace '"Description": \{ "Enabled": false, "ValueRule": \{ "Type": "Static",   "Value": "ignored" \} \}', $section) -replace '^\{', ('{' + $logging)
            function script:Get-StageLog { Get-Content -Path (Join-Path $script:StageLogFolder 'run.log') -Raw }
        }

        BeforeEach {
            Remove-Item -Path $script:StageLogFolder -Recurse -Force -ErrorAction SilentlyContinue
            Set-TestInput -Config $script:StageConfig -Row 'Jean;Dupont;;', 'Anna;Smith;;'
        }

        It 'Prepare calls Initialize-IAMBackendAccount for each account, never New-IAMBackendAccount, and adds no group' {
            $run = Invoke-TestRun -Extra @{ Stage = 'Prepare' }

            $run.Errors | Should -HaveCount 0
            $run.Warnings | Should -HaveCount 0
            @($run.Results.Status) | Should -Be @('Staged', 'Staged')
            @(Get-FakeBackendCall -Name 'Initialize-IAMBackendAccount') | Should -HaveCount 2
            @(Get-FakeBackendCall -Name 'New-IAMBackendAccount') | Should -HaveCount 0
            @(Get-FakeBackendCall -Name 'Add-IAMBackendGroupMember') | Should -HaveCount 0
            Get-StageLog | Should -BeLike "*stage=Prepare*Staged Fake account 'f-jean'*completed (backend 'Fake', stage=Prepare): Staged=2, AlreadyExists=0, Failed=0, WhatIf=0.*"
        }

        It 'Prepare passes -WhatIf to the plugin' {
            $run = Invoke-TestRun -Extra @{ Stage = 'Prepare'; WhatIf = $true }

            $run.Results[0].Status | Should -Be 'WhatIf'
            @(Get-FakeBackendCall -Name 'Initialize-IAMBackendAccount')[0].Parameters.WhatIf | Should -BeTrue
        }

        It 'Prepare counts the plugin''s AlreadyExists and Failed, and goes on' {
            Initialize-FakeBackend -PrepareOutcome @{ Jean = 'AlreadyExists'; Anna = 'Failed' }

            $run = Invoke-TestRun -Extra @{ Stage = 'Prepare' }

            @($run.Results.Status) | Should -Be @('AlreadyExists', 'Failed')
            Get-StageLog | Should -BeLike '*Staged=0, AlreadyExists=1, Failed=1, WhatIf=0.*'
        }

        It 'Complete calls New-IAMBackendAccount -Prepared, and adds the groups of a created account' {
            $run = Invoke-TestRun -Extra @{ Stage = 'Complete' }

            @($run.Results.Status) | Should -Be @('Created', 'Created')
            @(Get-FakeBackendCall -Name 'New-IAMBackendAccount' | ForEach-Object { $_.Parameters.Prepared }) | Should -Be @($true, $true)
            @(Get-FakeBackendCall -Name 'Initialize-IAMBackendAccount') | Should -HaveCount 0
            @(Get-FakeBackendCall -Name 'Add-IAMBackendGroupMember') | Should -HaveCount 2
        }

        It 'All (the default) calls New-IAMBackendAccount without -Prepared' {
            $null = Invoke-TestRun

            @(Get-FakeBackendCall -Name 'New-IAMBackendAccount')[0].Parameters.Prepared | Should -BeFalse
        }

        It 'Counts a Deferred account apart, adds no group to it, and ends with a warning to run Complete again' {
            Initialize-FakeBackend -Outcome @{ Anna = 'Deferred' }

            $run = Invoke-TestRun -Extra @{ Stage = 'Complete' }

            $run.Errors | Should -HaveCount 0
            @($run.Results.Status) | Should -Be @('Created', 'Deferred')
            $run.Results[1].GroupMembership | Should -BeNullOrEmpty
            @(Get-FakeBackendCall -Name 'Add-IAMBackendGroupMember') | Should -HaveCount 1
            @($run.Warnings | ForEach-Object { $_.Message }) | Should -Contain '1 Fake account(s) deferred: their prerequisites are not ready yet. Run New-CustomBackendUser -Stage Complete again later (see each account''s message).'
            $log = Get-StageLog
            $log | Should -BeLike "*Fake account 'f-anna' deferred (Role: Default): f-anna: synthetic Deferred: prerequisites not ready.*"
            $log | Should -BeLike '*Created=1, AlreadyExists=0, Failed=0, WhatIf=0, Deferred=1.*'
            $log | Should -BeLike '*1 Fake account(s) deferred*'
        }

        It 'Counts a Conflict apart, logs it as an error, and adds no group to it' {
            Initialize-FakeBackend -Outcome @{ Anna = 'Conflict' }

            $run = Invoke-TestRun

            @($run.Results.Status) | Should -Be @('Created', 'Conflict')
            $run.Errors | Should -HaveCount 1
            @(Get-FakeBackendCall -Name 'Add-IAMBackendGroupMember') | Should -HaveCount 1
            $log = Get-StageLog
            $log | Should -BeLike "*Fake account 'f-anna' conflicts with an existing account (Role: Default): f-anna: synthetic Conflict.*"
            $log | Should -BeLike '*Created=1, AlreadyExists=0, Failed=0, WhatIf=0, Conflict=1.*'
        }

        It 'Stops with BackendPluginRejected before any call when the plugin lacks PrepareAccount, for -Stage <Stage>' -ForEach @(
            @{ Stage = 'Prepare' }
            @{ Stage = 'Complete' }
        ) {
            Initialize-FakeBackend -ContractVersion '1.0' -Capabilities @('NewAccount', 'SetAccount', 'GroupMember')

            { New-CustomBackendUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath -Stage $Stage } |
                Should -Throw -ErrorId 'BackendPluginRejected,New-CustomBackendUser' -ExpectedMessage "*'PrepareAccount' capability*"
            @(Get-FakeBackendCall -Name 'Connect-IAMBackend') | Should -HaveCount 0
        }

        It 'Runs a contract 1.0 plugin as before with the default stage' {
            Initialize-FakeBackend -ContractVersion '1.0' -Capabilities @('NewAccount', 'SetAccount', 'GroupMember')

            $run = Invoke-TestRun

            @($run.Results.Status) | Should -Be @('Created', 'Created')
        }
    }

    # -----------------------------------------------------------------------
    Context 'Batch pre-flight (contract 1.2)' {
        BeforeAll {
            # The fake's identity is f-<firstname>; its HR key is the HRKey value, taken here from the Telephone column.
            $script:KeyConfig = $script:BaseConfig -replace '"Phone":', '"HRKey": { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Telephone" } }, "Phone":'
        }

        It 'Stops both namesakes with IdentityCollision before any call for them, and creates the other rows' {
            Set-TestInput -Config $script:KeyConfig -Row 'Jean;Dupont;K1;', 'Anna;Smith;K2;', 'Jean;Durand;K3;'

            $run = Invoke-TestRun

            $collisions = @($run.Errors | Where-Object { $_.FullyQualifiedErrorId -eq 'IdentityCollision,New-CustomBackendUser' })
            $collisions | Should -HaveCount 2
            $collisions[0].Exception.Message | Should -Be ("Fake identity 'f-jean' (CSV line 2, Role: Default) is also the identity of CSV line 4 (Role: Default), " +
                'with a different or missing HR key: none of these rows is processed. Check for namesakes.')
            $collisions[1].Exception.Message | Should -BeLike "Fake identity 'f-jean' (CSV line 4, Role: Default) is also the identity of CSV line 2 (Role: Default),*"
            @(Get-FakeBackendCall -Name 'New-IAMBackendAccount' | ForEach-Object { $_.Parameters.Account['FirstName'] }) | Should -Be @('Anna')
            @($run.Results.Identity) | Should -Be @('f-anna')
        }

        It 'Never puts the HR keys in the message' {
            Set-TestInput -Config $script:KeyConfig -Row 'Jean;Dupont;KEY-ONE;', 'Jean;Durand;KEY-TWO;'

            $run = Invoke-TestRun

            $run.Errors | ForEach-Object { $_.Exception.Message | Should -Not -BeLike '*KEY-*' }
        }

        It 'Runs under -WhatIf too, before the connection' {
            Set-TestInput -Config $script:KeyConfig -Row 'Jean;Dupont;K1;', 'Jean;Durand;K2;'

            $run = Invoke-TestRun -Extra @{ WhatIf = $true }

            @($run.Errors | Where-Object { $_.FullyQualifiedErrorId -eq 'IdentityCollision,New-CustomBackendUser' }) | Should -HaveCount 2
            @(Get-FakeBackendCall -Name 'New-IAMBackendAccount') | Should -HaveCount 0
            @(Get-FakeBackendCall | ForEach-Object { $_.Name }) | Should -Be @(
                'Get-IAMBackendInfo', 'Test-IAMBackendConfiguration', 'Get-IAMBackendIdentity', 'Get-IAMBackendIdentity',
                'Connect-IAMBackend', 'Disconnect-IAMBackend'
            )
        }

        It 'Is not a collision when two lines share the identity and the key (the same person twice)' {
            Set-TestInput -Config $script:KeyConfig -Row 'Jean;Dupont;K1;', 'Jean;Dupont;k1;'

            $run = Invoke-TestRun

            @($run.Errors | Where-Object { $_.FullyQualifiedErrorId -like 'IdentityCollision*' }) | Should -HaveCount 0
            @(Get-FakeBackendCall -Name 'New-IAMBackendAccount') | Should -HaveCount 2
        }

        It 'Is a collision when a key is missing' {
            Set-TestInput -Row 'Jean;Dupont;;', 'Jean;Durand;;'

            $run = Invoke-TestRun

            @($run.Errors | Where-Object { $_.FullyQualifiedErrorId -eq 'IdentityCollision,New-CustomBackendUser' }) | Should -HaveCount 2
            @(Get-FakeBackendCall -Name 'New-IAMBackendAccount') | Should -HaveCount 0
        }

        It 'Is not a collision for one line under two roles (one person)' {
            Set-TestInput -Row 'Jean;Dupont;;Default,Admin0'

            $run = Invoke-TestRun

            @($run.Errors | Where-Object { $_.FullyQualifiedErrorId -like 'IdentityCollision*' }) | Should -HaveCount 0
            @(Get-FakeBackendCall -Name 'New-IAMBackendAccount') | Should -HaveCount 2
        }

        It 'Gives the plugin the resolved values and the role, with -ErrorAction SilentlyContinue and no -WhatIf' {
            Set-TestInput -Config $script:KeyConfig -Row 'Jean;Dupont;K1;'

            $null = Invoke-TestRun -Extra @{ WhatIf = $true }

            $call = @(Get-FakeBackendCall -Name 'Get-IAMBackendIdentity')[0].Parameters
            $call.Account['FirstName'] | Should -Be 'Jean'
            $call.Account['HRKey'] | Should -Be 'K1'
            $call.Role | Should -Be 'Default'
            $call.ErrorAction | Should -Be 'SilentlyContinue'
            $call.ContainsKey('WhatIf') | Should -BeFalse
        }

        It 'Leaves out the rows whose value rules fail; they are reported as before' {
            $config = $script:BaseConfig -replace '"Type": "Field",    "Field": "Telephone"', '"Type": "Unknown"'
            Set-TestInput -Config $config -Row 'Jean;Dupont;;', 'Anna;Smith;;Admin0'

            $run = Invoke-TestRun

            @(Get-FakeBackendCall -Name 'Get-IAMBackendIdentity' | ForEach-Object { $_.Parameters.Role }) | Should -Be @('Admin0')
            @($run.Errors.FullyQualifiedErrorId) | Should -Be @('ValueRuleResolutionFailed,New-CustomBackendUser')
        }

        It 'Silences a plugin error for one row: the account call reports that row' {
            Initialize-FakeBackend -IdentityOutcome @{ Jean = 'None' }
            Set-TestInput -Config $script:KeyConfig -Row 'Jean;Dupont;K1;', 'Anna;Smith;K2;'

            $run = Invoke-TestRun

            @($run.Errors | Where-Object { $_.FullyQualifiedErrorId -like 'FakeBackendNoIdentity*' }) | Should -HaveCount 0
            @(Get-FakeBackendCall -Name 'New-IAMBackendAccount') | Should -HaveCount 2
        }

        It 'Stops the run before connecting when the plugin throws' {
            Initialize-FakeBackend -IdentityOutcome @{ Anna = 'Throw' }
            Set-TestInput -Config $script:KeyConfig -Row 'Jean;Dupont;K1;', 'Anna;Smith;K2;'

            { New-CustomBackendUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath } |
                Should -Throw -ErrorId 'FakeBackendIdentityFailed,New-CustomBackendUser'

            @(Get-FakeBackendCall -Name 'Connect-IAMBackend') | Should -HaveCount 0
            @(Get-FakeBackendCall -Name 'New-IAMBackendAccount') | Should -HaveCount 0
        }

        It 'Stops namesakes in the <Stage> stage too' -ForEach @(
            @{ Stage = 'Prepare'; Command = 'Initialize-IAMBackendAccount' }
            @{ Stage = 'Complete'; Command = 'New-IAMBackendAccount' }
        ) {
            Set-TestInput -Config $script:KeyConfig -Row 'Jean;Dupont;K1;', 'Jean;Durand;K2;'

            $run = Invoke-TestRun -Extra @{ Stage = $Stage }

            @($run.Errors | Where-Object { $_.FullyQualifiedErrorId -eq 'IdentityCollision,New-CustomBackendUser' }) | Should -HaveCount 2
            @(Get-FakeBackendCall -Name $Command) | Should -HaveCount 0
        }

        It 'Runs a plugin without the Identity capability as before, with one warning' {
            Initialize-FakeBackend -ContractVersion '1.1' -Capabilities @('NewAccount', 'SetAccount', 'GroupMember', 'PrepareAccount')
            Set-TestInput -Row 'Jean;Dupont;;', 'Jean;Durand;;'

            $run = Invoke-TestRun

            $run.Warnings | Should -HaveCount 1
            $run.Warnings[0].Message | Should -Be ('Plugin IAMENGINE.FakeBackend 1.0.0 does not provide the Identity capability (contract 1.2): no batch pre-flight, ' +
                'rows that resolve to the same Fake identity are not detected before the run.')
            @(Get-FakeBackendCall -Name 'Get-IAMBackendIdentity') | Should -HaveCount 0
            @(Get-FakeBackendCall -Name 'New-IAMBackendAccount') | Should -HaveCount 2
        }

        It 'Logs each collision as an error and counts it as Failed' {
            $logFolder = Join-Path $TestDrive 'preflightlogs'
            Remove-Item -Path $logFolder -Recurse -Force -ErrorAction SilentlyContinue
            $logging = '"Logging": { "Enabled": true, "MinimumLevel": "Information", "Mode": "File", "File": { "Path": "' +
                ($logFolder -replace '\\', '\\') + '", "FileName": "run.log" } },'
            Set-TestInput -Config ($script:KeyConfig -replace '^\{', ('{' + $logging)) -Row 'Jean;Dupont;K1;', 'Jean;Durand;K2;', 'Anna;Smith;K3;'

            $null = Invoke-TestRun

            $log = Get-Content -Path (Join-Path $logFolder 'run.log') -Raw
            $log | Should -BeLike "*ERROR*Fake identity 'f-jean' (CSV line 2, Role: Default) is also the identity of CSV line 3*"
            $log | Should -BeLike '*completed (backend ''Fake''): Created=1, AlreadyExists=0, Failed=2, WhatIf=0*'
        }
    }

    # -----------------------------------------------------------------------
    Context 'Logging' {
        BeforeAll {
            $script:LogFolder = Join-Path $TestDrive 'logs'
        }

        BeforeEach {
            Remove-Item -Path $script:LogFolder -Recurse -Force -ErrorAction SilentlyContinue
            $logging = '"Logging": { "Enabled": true, "MinimumLevel": "Information", "Mode": "File", "File": { "Path": "' +
                ($script:LogFolder -replace '\\', '\\') + '", "FileName": "run.log" } },'
            Initialize-FakeBackend -Outcome @{ Anna = 'Failed' }
            Set-TestInput -Config ($script:BaseConfig -replace '^\{', ('{' + $logging)) -Row 'Jean;Dupont;;', 'Anna;Smith;;'
        }

        It 'Counts a one-row CSV as 1 user (a single object has no Count on Windows PowerShell 5.1)' {
            $logging = '"Logging": { "Enabled": true, "Mode": "File", "File": { "Path": "' +
                ($script:LogFolder -replace '\\', '\\') + '", "FileName": "run.log" } },'
            Set-TestInput -Config ($script:BaseConfig -replace '^\{', ('{' + $logging)) -Row 'Jean;Dupont;;'

            $null = Invoke-TestRun

            Get-Content -Path (Join-Path $script:LogFolder 'run.log') -Raw | Should -BeLike '*users.csv'' (1 user(s))*'
        }

        It 'Logs the start, each result and the summary, from the result only' {
            $null = Invoke-TestRun

            $log = Get-Content -Path (Join-Path $script:LogFolder 'run.log') -Raw
            $log | Should -BeLike "*New-CustomBackendUser started: backend='Fake' (IAMENGINE.FakeBackend 1.0.0)*"
            $log | Should -BeLike "*Created Fake account 'f-jean' (Role: Default, request R-f-jean)*"
            $log | Should -BeLike "*Fake account 'f-anna' failed (Role: Default, Status: Failed): f-anna: synthetic Failed.*"
            $log | Should -BeLike '*completed (backend ''Fake''): Created=1, AlreadyExists=0, Failed=1, WhatIf=0*'
        }

        It 'Never logs the generated password or the resolved values' {
            $null = Invoke-TestRun

            $log = Get-Content -Path (Join-Path $script:LogFolder 'run.log') -Raw
            $log | Should -Not -BeLike '*Synthetic-1*'
            $log | Should -Not -BeLike '*SecureString*'
            $log | Should -Not -BeLike '*jean.dupont@contoso.example*'
        }
    }

    # -----------------------------------------------------------------------
    Context 'Simple format' {
        It 'Accepts the backend block at the root level, as the Default profile' {
            $config = '{ "Backends": { "Fake": { "Module": "IAMENGINE.FakeBackend" } }, "Fake": { "Parameters": { "FirstName": { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Prenom" } } } } }'
            Set-TestInput -Config $config

            $run = Invoke-TestRun

            $run.Results[0].Role | Should -Be 'Default'
            $run.Results[0].Status | Should -Be 'Created'
        }
    }
}

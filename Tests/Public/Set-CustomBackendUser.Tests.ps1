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
    . "$PSScriptRoot\..\..\Public\Set-CustomBackendUser.ps1"

    # The fake plugin (Tests\Stubs\Modules\IAMENGINE.FakeBackend) implements the plugin contract and records
    # every call. The run itself is shared with New-CustomBackendUser (Invoke-IAMBackendRun), whose tests cover
    # backend selection, roles, value rules and refusals; these tests cover what the update changes.
    $script:OriginalModulePath = $env:PSModulePath
    $stubModules = (Resolve-Path "$PSScriptRoot\..\Stubs\Modules").ProviderPath
    $env:PSModulePath = $stubModules + [System.IO.Path]::PathSeparator + $env:PSModulePath
    Import-Module 'IAMENGINE.FakeBackend' -Force

    $script:ConfigPath = Join-Path $TestDrive 'config.json'
    $script:CsvPath    = Join-Path $TestDrive 'users.csv'
    $script:LogFolder  = Join-Path $TestDrive 'logs'

    $script:BaseConfig = @'
{
  "Backends": {
    "Fake": { "Module": "IAMENGINE.FakeBackend", "Domain": "contoso.example" }
  },
  "Default": {
    "Fake": {
      "Parameters": {
        "FirstName": { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Prenom" } },
        "LastName":  { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Nom" } },
        "Enabled":   { "Enabled": true, "ValueRule": { "Type": "Conditional", "Condition": { "Field": "StatutRH", "Operator": "Equals", "Value": "Actif" }, "TrueValue": "true", "FalseValue": "false" } }
      }
    }
  }
}
'@

    # Writes the config (optionally with a log section) and the CSV for one test.
    function script:Set-TestInput {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Writes test input to TestDrive only.')]
        param([string[]]$Row = @('Jean;Dupont;Actif'), [switch]$Logging)
        $config = $script:BaseConfig
        if ($Logging) {
            $section = '"Logging": { "Enabled": true, "Mode": "File", "File": { "Path": "' + ($script:LogFolder -replace '\\', '\\') + '", "FileName": "run.log" } },'
            $config = $config -replace '^\{', ('{' + $section)
        }
        Set-Content -Path $script:ConfigPath -Value $config -Encoding UTF8
        Set-Content -Path $script:CsvPath -Value (@('Prenom;Nom;StatutRH') + $Row) -Encoding UTF8
    }

    # Runs the cmdlet and splits its output: result objects, error records and warnings.
    function script:Invoke-TestRun {
        param([hashtable]$Extra = @{})
        $output = @(Set-CustomBackendUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath @Extra 2>&1 3>&1)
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

Describe 'Set-CustomBackendUser' {

    BeforeEach {
        Initialize-FakeBackend
        Remove-Item -Path $script:LogFolder -Recurse -Force -ErrorAction SilentlyContinue
        Set-TestInput
    }

    # -----------------------------------------------------------------------
    Context 'Successful update' {
        It 'Returns the plugin result for each account, with Status = Updated and InputRow set' {
            $run = Invoke-TestRun

            $run.Errors | Should -HaveCount 0
            $run.Results | Should -HaveCount 1
            $run.Results[0].Status | Should -Be 'Updated'
            $run.Results[0].Identity | Should -Be 'f-jean'
            $run.Results[0].InputRow.StatutRH | Should -Be 'Actif'
        }

        It 'Calls Set-IAMBackendAccount, never New-IAMBackendAccount, in the contract order' {
            $null = Invoke-TestRun

            @(Get-FakeBackendCall | ForEach-Object { $_.Name }) | Should -Be @(
                'Get-IAMBackendInfo', 'Test-IAMBackendConfiguration', 'Get-IAMBackendIdentity', 'Connect-IAMBackend', 'Set-IAMBackendAccount',
                'Disconnect-IAMBackend'
            )
        }

        It 'Passes the resolved values, such as Enabled from a Conditional rule' {
            Set-TestInput -Row 'Jean;Dupont;Actif', 'Anna;Smith;Sorti'

            $null = Invoke-TestRun

            $calls = @(Get-FakeBackendCall -Name 'Set-IAMBackendAccount')
            $calls[0].Parameters.Account['Enabled'] | Should -Be 'true'
            $calls[1].Parameters.Account['Enabled'] | Should -Be 'false'
            $calls[1].Parameters.Account['LastName'] | Should -Be 'Smith'
        }
    }

    # -----------------------------------------------------------------------
    Context 'Per-account outcomes do not stop the run' {
        It 'Returns NotFound and Failed results with the plugin errors, and goes on' {
            Initialize-FakeBackend -Outcome @{ Jean = 'NotFound'; Anna = 'Failed' }
            Set-TestInput -Row 'Jean;Dupont;Actif', 'Anna;Smith;Actif', 'Marie;Martin;Actif'

            $run = Invoke-TestRun

            @($run.Results | ForEach-Object { $_.Status }) | Should -Be @('NotFound', 'Failed', 'Updated')
            @($run.Errors | ForEach-Object { ($_.FullyQualifiedErrorId -split ',')[0] }) | Should -Be @('FakeBackendNotFound', 'FakeBackendFailed')
        }
    }

    # -----------------------------------------------------------------------
    Context 'Batch pre-flight (contract 1.2)' {
        It 'Updates neither namesake (no HR key here), under -WhatIf too, and updates the other rows' -ForEach @(
            @{ WhatIf = $false }
            @{ WhatIf = $true }
        ) {
            Set-TestInput -Row 'Jean;Dupont;Actif', 'Anna;Smith;Actif', 'Jean;Durand;Sorti'

            $run = Invoke-TestRun -Extra @{ WhatIf = $WhatIf }

            $collisions = @($run.Errors | Where-Object { $_.FullyQualifiedErrorId -eq 'IdentityCollision,Set-CustomBackendUser' })
            $collisions | Should -HaveCount 2
            $collisions[0].Exception.Message | Should -BeLike "Fake identity 'f-jean' (CSV line 2, Role: Default) is also the identity of CSV line 4 (Role: Default),*"
            @(Get-FakeBackendCall -Name 'Set-IAMBackendAccount' | ForEach-Object { $_.Parameters.Account['FirstName'] }) | Should -Be @('Anna')
        }

        It 'Runs a plugin without the Identity capability as before, with one warning' {
            Initialize-FakeBackend -ContractVersion '1.0' -Capabilities @('NewAccount', 'SetAccount')
            Set-TestInput -Row 'Jean;Dupont;Actif', 'Jean;Durand;Sorti'

            $run = Invoke-TestRun

            @($run.Warnings.Message) | Should -Be @('Plugin IAMENGINE.FakeBackend 1.0.0 does not provide the Identity capability (contract 1.2): no batch pre-flight, rows that resolve to the same Fake identity are not detected before the run.')
            @(Get-FakeBackendCall -Name 'Set-IAMBackendAccount') | Should -HaveCount 2
        }
    }

    # -----------------------------------------------------------------------
    Context 'Plugin requirements' {
        It 'Stops with BackendPluginRejected when the plugin lacks the SetAccount capability, before connecting' {
            Initialize-FakeBackend -Capabilities @('NewAccount')

            { Set-CustomBackendUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath } |
                Should -Throw -ErrorId 'BackendPluginRejected,Set-CustomBackendUser' -ExpectedMessage "*'SetAccount' capability*"
            @(Get-FakeBackendCall -Name 'Connect-IAMBackend') | Should -HaveCount 0
        }

        It 'Stops with the plugin error that stops the run, after disconnecting' {
            Initialize-FakeBackend -Outcome @{ Anna = 'Throw' }
            Set-TestInput -Row 'Jean;Dupont;Actif', 'Anna;Smith;Actif', 'Marie;Martin;Actif'

            { Set-CustomBackendUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath } |
                Should -Throw -ErrorId 'FakeBackendAuthenticationFailed,Set-CustomBackendUser'

            @(Get-FakeBackendCall -Name 'Set-IAMBackendAccount') | Should -HaveCount 2
            (@(Get-FakeBackendCall) | Select-Object -Last 1).Name | Should -Be 'Disconnect-IAMBackend'
        }
    }

    # -----------------------------------------------------------------------
    Context 'WhatIf, Confirm and ErrorAction' {
        It 'Passes -WhatIf to the plugin, which returns WhatIf results' {
            $run = Invoke-TestRun -Extra @{ WhatIf = $true }

            $run.Results[0].Status | Should -Be 'WhatIf'
            @(Get-FakeBackendCall -Name 'Set-IAMBackendAccount')[0].Parameters.WhatIf | Should -BeTrue
        }

        It 'Passes -Confirm and -ErrorAction when they are given' {
            $null = Invoke-TestRun -Extra @{ Confirm = $false; ErrorAction = 'SilentlyContinue' }

            $call = @(Get-FakeBackendCall -Name 'Set-IAMBackendAccount')[0].Parameters
            $call.Confirm | Should -BeFalse
            $call.ErrorAction | Should -Be 'SilentlyContinue'
        }

        It 'Stops at the first account the plugin refuses with -ErrorAction Stop' {
            Initialize-FakeBackend -Outcome @{ Anna = 'NotFound' }
            Set-TestInput -Row 'Jean;Dupont;Actif', 'Anna;Smith;Actif', 'Marie;Martin;Actif'

            $thrown = { Set-CustomBackendUser -ConfigPath $script:ConfigPath -CsvPath $script:CsvPath -ErrorAction Stop } |
                Should -Throw -PassThru

            $thrown.FullyQualifiedErrorId | Should -BeLike 'FakeBackendNotFound*'
            @(Get-FakeBackendCall -Name 'Set-IAMBackendAccount') | Should -HaveCount 2
        }
    }

    # -----------------------------------------------------------------------
    Context 'Logging and warnings' {
        It 'Logs Updated, not found and a summary with the update statuses' {
            Initialize-FakeBackend -Outcome @{ Anna = 'NotFound' }
            Set-TestInput -Row 'Jean;Dupont;Actif', 'Anna;Smith;Actif' -Logging

            $null = Invoke-TestRun

            $log = Get-Content -Path (Join-Path $script:LogFolder 'run.log') -Raw
            $log | Should -BeLike "*Set-CustomBackendUser started: backend='Fake'*(2 user(s))*"
            $log | Should -BeLike "*Updated Fake account 'f-jean' (Role: Default, request U-f-jean)*"
            $log | Should -BeLike "*Fake account 'f-anna' was not found (Role: Default): f-anna: synthetic NotFound.*"
            $log | Should -BeLike "*Set-CustomBackendUser completed (backend 'Fake'): Updated=1, NotFound=1, Failed=0, WhatIf=0.*"
        }

        It 'Logs a preview as "would update"' {
            Set-TestInput -Logging

            $null = Invoke-TestRun -Extra @{ WhatIf = $true }

            Get-Content -Path (Join-Path $script:LogFolder 'run.log') -Raw | Should -BeLike "*WhatIf: would update Fake account 'f-jean' (Role: Default)*"
        }

        It 'Warns that groups are skipped when a profile enables GroupMember' {
            $config = $script:BaseConfig -replace '"FalseValue": "false" \} \}', '"FalseValue": "false" } } }, "GroupMember": { "Enabled": true, "Behavior": "add", "Membership": [] '
            Set-Content -Path $script:ConfigPath -Value $config -Encoding UTF8

            $run = Invoke-TestRun

            $run.Warnings | Should -HaveCount 1
            $run.Warnings[0].Message | Should -BeLike "Profile 'Default': GroupMember is enabled, but Set-CustomBackendUser does not handle groups: groups are added only when an account is created; groups are skipped.*"
        }
    }
}

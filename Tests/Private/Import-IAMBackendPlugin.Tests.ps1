BeforeAll {
    . "$PSScriptRoot\..\..\Private\Import-IAMBackendPlugin.ps1"

    # Test doubles of backend plugins live in Tests\Stubs\Modules: make them importable by name.
    $script:OriginalModulePath = $env:PSModulePath
    $stubModules = (Resolve-Path "$PSScriptRoot\..\Stubs\Modules").ProviderPath
    $env:PSModulePath = $stubModules + [System.IO.Path]::PathSeparator + $env:PSModulePath

    function script:Get-TestBackendConfig {
        param([string]$Module = 'IAMENGINE.FakeBackend', [string]$MinimumVersion)
        $json = @{ Module = $Module }
        if ($MinimumVersion) { $json['MinimumVersion'] = $MinimumVersion }
        $json | ConvertTo-Json | ConvertFrom-Json
    }
}

AfterAll {
    Remove-Module -Name 'IAMENGINE.FakeBackend', 'IAMENGINE.PartialBackend' -Force -ErrorAction SilentlyContinue
    $env:PSModulePath = $script:OriginalModulePath
}

Describe 'Import-IAMBackendPlugin' {

    BeforeEach {
        Remove-Module -Name 'IAMENGINE.FakeBackend', 'IAMENGINE.PartialBackend' -Force -ErrorAction SilentlyContinue
    }

    # -----------------------------------------------------------------------
    Context 'A plugin that honours the contract' {
        It 'Imports the module named in Module, globally, and returns it with its description' {
            $plugin = Import-IAMBackendPlugin -BackendName 'Fake' -BackendConfig (Get-TestBackendConfig) -RequiredCapability 'NewAccount'

            $plugin.Module.Name | Should -Be 'IAMENGINE.FakeBackend'
            $plugin.Info.Name | Should -Be 'Fake'
            $plugin.Info.ContractVersion | Should -Be ([version]'1.0')
            Get-Module -Name 'IAMENGINE.FakeBackend' | Should -Not -BeNullOrEmpty
        }

        It 'Exposes the contract functions through the module, for module-qualified calls' {
            $plugin = Import-IAMBackendPlugin -BackendName 'Fake' -BackendConfig (Get-TestBackendConfig)

            foreach ($name in 'Test-IAMBackendConfiguration', 'Connect-IAMBackend', 'Disconnect-IAMBackend', 'New-IAMBackendAccount') {
                $plugin.Module.ExportedCommands.ContainsKey($name) | Should -BeTrue -Because $name
            }
        }

        It 'Reuses a module that is already loaded' {
            $loaded = Import-Module 'IAMENGINE.FakeBackend' -PassThru
            Initialize-FakeBackend

            $plugin = Import-IAMBackendPlugin -BackendName 'Fake' -BackendConfig (Get-TestBackendConfig)

            $plugin.Module.Guid | Should -Be $loaded.Guid
            @(Get-FakeBackendCall -Name 'Get-IAMBackendInfo') | Should -HaveCount 1 -Because 'the recorded calls survive: the module was not reloaded'
        }

        It 'Accepts a MinimumVersion the module meets' {
            { Import-IAMBackendPlugin -BackendName 'Fake' -BackendConfig (Get-TestBackendConfig -MinimumVersion '1.0.0') } | Should -Not -Throw
        }
    }

    # -----------------------------------------------------------------------
    Context 'Refusals' {
        It 'Requires Backends.<name>.Module' {
            $config = '{ "Domain": "x" }' | ConvertFrom-Json
            { Import-IAMBackendPlugin -BackendName 'Fake' -BackendConfig $config } |
                Should -Throw -ExceptionType ([System.InvalidOperationException]) -ExpectedMessage '*Backends.Fake.Module is required*'
            { Import-IAMBackendPlugin -BackendName 'Fake' -BackendConfig $null } | Should -Throw '*Backends.Fake.Module is required*'
        }

        It 'Refuses a MinimumVersion that is not a version' {
            { Import-IAMBackendPlugin -BackendName 'Fake' -BackendConfig (Get-TestBackendConfig -MinimumVersion 'latest') } |
                Should -Throw "*MinimumVersion 'latest' is not a version*"
        }

        It 'Refuses a module that cannot be found, saying how to fix it' {
            { Import-IAMBackendPlugin -BackendName 'Fake' -BackendConfig (Get-TestBackendConfig -Module 'IAMENGINE.NoSuchBackend') } |
                Should -Throw "*Cannot load the plugin module 'IAMENGINE.NoSuchBackend'*PSModulePath*"
        }

        It 'Refuses a module older than MinimumVersion' {
            { Import-IAMBackendPlugin -BackendName 'Fake' -BackendConfig (Get-TestBackendConfig -MinimumVersion '2.0') } |
                Should -Throw "*Cannot load the plugin module 'IAMENGINE.FakeBackend'*"
        }

        It 'Refuses a module that is not a plugin' {
            { Import-IAMBackendPlugin -BackendName 'Fake' -BackendConfig (Get-TestBackendConfig -Module 'Microsoft.PowerShell.Utility') } |
                Should -Throw '*is not an IAMENGINE backend plugin*'
        }

        It 'Refuses another contract major version' {
            Import-Module 'IAMENGINE.FakeBackend'
            Initialize-FakeBackend -ContractVersion '2.0'

            { Import-IAMBackendPlugin -BackendName 'Fake' -BackendConfig (Get-TestBackendConfig) } |
                Should -Throw '*implements contract version 2.0; IAMENGINE supports 1.x*'
        }

        It 'Refuses a plugin without a required capability, listing what it provides' {
            Import-Module 'IAMENGINE.FakeBackend'
            Initialize-FakeBackend -Capabilities @('SetAccount')

            { Import-IAMBackendPlugin -BackendName 'Fake' -BackendConfig (Get-TestBackendConfig) -RequiredCapability 'NewAccount' } |
                Should -Throw "*does not provide the 'NewAccount' capability (it provides: SetAccount)*"
        }

        It 'Refuses a plugin that does not export the run-level contract functions' {
            { Import-IAMBackendPlugin -BackendName 'Partial' -BackendConfig (Get-TestBackendConfig -Module 'IAMENGINE.PartialBackend') } |
                Should -Throw '*does not export the contract function Test-IAMBackendConfiguration*'
        }
    }
}

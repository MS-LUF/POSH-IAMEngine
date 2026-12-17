@{
    RootModule        = 'IAMENGINE.FakeBackend.psm1'
    ModuleVersion     = '1.0.0'
    GUID              = '5b1d2c4e-7f0a-4b8e-9c3d-2a6e8f1b0c47'
    Author            = 'Lucas CUEFF'
    Description       = 'Test double of an IAMENGINE backend plugin: implements the plugin contract, records every call. Tests only.'
    PowerShellVersion = '5.1'
    FunctionsToExport = @(
        'Get-IAMBackendInfo'
        'Test-IAMBackendConfiguration'
        'Connect-IAMBackend'
        'Disconnect-IAMBackend'
        'New-IAMBackendAccount'
        'Set-IAMBackendAccount'
        'Add-IAMBackendGroupMember'
        'Initialize-IAMBackendAccount'
        'Get-IAMBackendIdentity'
        'Initialize-FakeBackend'
        'Get-FakeBackendCall'
    )
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()
}

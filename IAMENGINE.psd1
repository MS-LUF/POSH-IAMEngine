@{
    ModuleVersion     = '0.3.1'
    GUID              = 'c3282c60-71bd-4b6b-ad39-21ee26a3007d'
    Author            = 'Lucas CUEFF'
    CompanyName       = 'lucas-cueff.com'
    Copyright         = '(c) Lucas CUEFF. Licensed under the Artistic License (https://perldoc.perl.org/perlartistic).'
    Description       = 'Identity and Access Management Engine — PowerShell module for provisioning users across Active Directory, Entra ID, and REST-based identity backends.'
    PowerShellVersion = '5.1'

    RootModule        = 'IAMENGINE.psm1'

    FunctionsToExport = @(
        'New-CustomADUser'
        'Set-CustomADUser'
    )
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()

    PrivateData = @{
        PSData = @{
            Tags       = @('IAM', 'ActiveDirectory', 'EntraID', 'Identity', 'Provisioning')
            ProjectUri = 'https://github.com/MS-LUF/POSH-IAMEngine'
            LicenseUri = 'https://perldoc.perl.org/perlartistic'
        }
    }
}

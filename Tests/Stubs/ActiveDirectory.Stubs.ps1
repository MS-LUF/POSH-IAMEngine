# Stub definitions for Active Directory cmdlets.
  # Loaded by public cmdlet tests to provide mockable targets without requiring the RSAT module.

  function Get-ADUser {
      [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Test stub: declares the parameters of the real cmdlet so Pester mocks can bind and assert them; the body is always mocked.')]
      [CmdletBinding()]
      param(
          [string]$Filter,
          [string]$Identity,
          [string[]]$Properties
      )
  }

  function New-ADUser {
      [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '', Justification = 'Test stub: always replaced by a Pester mock; it only declares the parameters and -WhatIf of the real cmdlet.')]
      [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Test stub: declares the parameters of the real cmdlet so Pester mocks can bind and assert them; the body is always mocked.')]
      [CmdletBinding(SupportsShouldProcess)]
      param(
          [string]$Name,
          [string]$SamAccountName,
          [string]$GivenName,
          [string]$Surname,
          [string]$DisplayName,
          [string]$UserPrincipalName,
          [string]$EmailAddress,
          [string]$EmployeeID,
          [string]$Department,
          [bool]$Enabled,
          [datetime]$AccountExpirationDate,
          [string]$Description,
          [bool]$ChangePasswordAtLogon,
          [bool]$AccountNotDelegated,
          [bool]$SmartcardLogonRequired,
          [bool]$CompoundIdentitySupported,
          [string]$KerberosEncryptionType,
          [string]$AuthenticationPolicy,
          [string]$AuthenticationPolicySilo,
          [string]$Path,
          [hashtable]$OtherAttributes,
          [System.Security.SecureString]$AccountPassword,
          [switch]$PassThru
      )
  }

  function Set-ADUser {
      [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '', Justification = 'Test stub: always replaced by a Pester mock; it only declares the parameters and -WhatIf of the real cmdlet.')]
      [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Test stub: declares the parameters of the real cmdlet so Pester mocks can bind and assert them; the body is always mocked.')]
      [CmdletBinding(SupportsShouldProcess)]
      param(
          [string]$Identity,
          [string]$GivenName,
          [string]$Surname,
          [string]$DisplayName,
          [string]$UserPrincipalName,
          [string]$EmailAddress,
          [string]$EmployeeID,
          [string]$Department,
          [bool]$Enabled,
          [datetime]$AccountExpirationDate,
          [string]$Description,
          [bool]$ChangePasswordAtLogon,
          [bool]$AccountNotDelegated,
          [bool]$SmartcardLogonRequired,
          [bool]$CompoundIdentitySupported,
          [string]$KerberosEncryptionType,
          [string]$AuthenticationPolicy,
          [string]$AuthenticationPolicySilo,
          [hashtable]$Add,
          [hashtable]$Replace,
          [hashtable]$Remove,
          [string[]]$Clear,
          [switch]$PassThru
      )
  }

  function Get-ADGroupMember {
      [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Test stub: declares the parameters of the real cmdlet so Pester mocks can bind and assert them; the body is always mocked.')]
      [CmdletBinding()]
      param(
          [string]$Identity,
          [switch]$Recursive
      )
  }

  function Add-ADGroupMember {
      [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '', Justification = 'Test stub: always replaced by a Pester mock; it only declares the parameters and -WhatIf of the real cmdlet.')]
      [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Test stub: declares the parameters of the real cmdlet so Pester mocks can bind and assert them; the body is always mocked.')]
      [CmdletBinding(SupportsShouldProcess)]
      param(
          [string]$Identity,
          [string[]]$Members,
          [switch]$PassThru
      )
  }

  function Remove-ADGroupMember {
      [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '', Justification = 'Test stub: always replaced by a Pester mock; it only declares the parameters and -WhatIf of the real cmdlet.')]
      [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Test stub: declares the parameters of the real cmdlet so Pester mocks can bind and assert them; the body is always mocked.')]
      [CmdletBinding(SupportsShouldProcess)]
      param(
          [string]$Identity,
          [string[]]$Members,
          [switch]$PassThru
      )
  }
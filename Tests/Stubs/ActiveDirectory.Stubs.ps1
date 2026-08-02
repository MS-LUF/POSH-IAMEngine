# Stub definitions for Active Directory cmdlets.
  # Loaded by public cmdlet tests to provide mockable targets without requiring the RSAT module.

  function Get-ADUser {
      [CmdletBinding()]
      param(
          [string]$Filter,
          [string]$Identity,
          [string[]]$Properties
      )
  }

  function New-ADUser {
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
      [CmdletBinding()]
      param(
          [string]$Identity,
          [switch]$Recursive
      )
  }

  function Add-ADGroupMember {
      [CmdletBinding(SupportsShouldProcess)]
      param(
          [string]$Identity,
          [string[]]$Members,
          [switch]$PassThru
      )
  }

  function Remove-ADGroupMember {
      [CmdletBinding(SupportsShouldProcess)]
      param(
          [string]$Identity,
          [string[]]$Members,
          [switch]$PassThru
      )
  }
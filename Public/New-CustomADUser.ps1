 function New-CustomADUser {
      <#
      .SYNOPSIS
          Creates Active Directory users from a CSV file using a JSON configuration file.

      .DESCRIPTION
          Reads user data from a CSV file and a JSON configuration that maps Active Directory
          New-ADUser parameters to value rules. Each rule can reference CSV columns via templates,
          direct field mappings, static values, or conditional expressions.

          The JSON configuration supports two formats:
            - Simple   : { "ActiveDirectory": { ... } }
                         Single profile, treated as the 'Default' role.
            - Multi-profile : { "Default": { "ActiveDirectory": { ... } }, "Admin0": { ... }, ... }
                         Each top-level key is a named role.

          The CSV may include an optional 'Roles' column. If a row contains one or more role names
          (comma-separated), one AD account is created per role using the matching profile from the
          configuration. If the column is absent or empty, the 'Default' profile is used.

          Role names are matched case-insensitively.

          For each account created, a random password is generated and returned in the output object.
          Store or transmit these passwords securely.

          If the profile defines an ADGroupMember section (Enabled = true), the newly created
          account is added to the resolved security groups after creation. Both 'add' and 'replace'
          behaviors add the user to the specified groups (a new account has no prior memberships).

          Batch pre-flight: before the first creation, every row and role is resolved to its
          SamAccountName and its HR key (the EmployeeID parameter, when the profile enables it). Two
          rows on different CSV lines that resolve to the same SamAccountName with different or
          missing HR keys are namesakes: none of them is processed, each gets an IdentityCollision
          error and counts as Failed. This also runs under -WhatIf. The same line under two roles,
          or the same EmployeeID on two lines, is not a collision.

      .PARAMETER ConfigPath
          Path to the JSON configuration file describing the AD parameter mapping rules.

      .PARAMETER CsvPath
          Path to the CSV file containing user data.

      .PARAMETER CsvDelimiter
          Column delimiter used in the CSV file. Defaults to ';'.

      .PARAMETER PasswordEntropyBits
          Desired entropy in bits for the randomly generated password.
          Overrides the value defined in each profile's PasswordPolicy.EntropyBits.
          If omitted, each profile's value is used; falls back to 128 bits if neither is set.

      .PARAMETER PassThru
          If specified, returns the created ADUser object in the result object's ADUser property.

      .EXAMPLE
          New-CustomADUser -ConfigPath .\Templates\ActiveDirectory\config-example.json `
                           -CsvPath .\Examples\users-example.csv

      .EXAMPLE
          New-CustomADUser -ConfigPath .\config.json -CsvPath .\users.csv -WhatIf

      .EXAMPLE
          $results = New-CustomADUser -ConfigPath .\config.json -CsvPath .\users.csv
          $results | Select-Object Role, SamAccountName, GeneratedPassword | Export-Csv -Path .\passwords.csv -Delimiter ';'
      #>
      [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
      [OutputType([PSCustomObject])]
      param(
          [Parameter(Mandatory)]
          [ValidateScript({ Test-Path $_ -PathType Leaf })]
          [string]$ConfigPath,

          [Parameter(Mandatory)]
          [ValidateScript({ Test-Path $_ -PathType Leaf })]
          [string]$CsvPath,

          [Parameter()]
          [string]$CsvDelimiter = ';',

          [Parameter()]
          [ValidateRange(40, 512)]
          [int]$PasswordEntropyBits,

          [Parameter()]
          [switch]$PassThru
      )

      begin {
          try {
              $config = Get-Content -Path $ConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
          } catch {
              $PSCmdlet.ThrowTerminatingError(
                  [System.Management.Automation.ErrorRecord]::new(
                      [System.IO.InvalidDataException]::new("Failed to parse config file '$ConfigPath': $_"),
                      'InvalidConfig', [System.Management.Automation.ErrorCategory]::InvalidData, $ConfigPath
                  )
              )
          }

          $LogConfig = $config.Logging

          try {
              $profiles = Resolve-IAMConfigProfiles -Config $config -ConfigPath $ConfigPath
          } catch {
              Write-IAMLog -Level Error -Message "Failed to resolve config profiles from '$ConfigPath': $_" -LogConfig $LogConfig
              $PSCmdlet.ThrowTerminatingError(
                  [System.Management.Automation.ErrorRecord]::new(
                      [System.InvalidOperationException]::new("$_"),
                      'MissingConfigSection', [System.Management.Automation.ErrorCategory]::InvalidData, $ConfigPath
                  )
              )
          }

          try {
              $users = Import-Csv -Path $CsvPath -Delimiter $CsvDelimiter -Encoding UTF8
          } catch {
              Write-IAMLog -Level Error -Message "Failed to read CSV file '$CsvPath': $_" -LogConfig $LogConfig
              $PSCmdlet.ThrowTerminatingError(
                  [System.Management.Automation.ErrorRecord]::new(
                      [System.IO.IOException]::new("Failed to read CSV file '$CsvPath': $_"),
                      'CsvReadError', [System.Management.Automation.ErrorCategory]::ReadError, $CsvPath
                  )
              )
          }

          $countCreated       = 0
          $countAlreadyExists = 0
          $countFailed        = 0
          $countWhatIf        = 0

          # Batch pre-flight: rows that would write to the same account for different people stop here.
          $collisions = Find-IAMIdentityCollision -Entry @(Get-IAMADIdentityEntry -Users @($users) -Profiles $profiles) -Label 'AD account'

          Write-Verbose "Config loaded from '$ConfigPath' ($($profiles.Count) profile(s)). Processing $($users.Count) user(s) from '$CsvPath'."
          Write-IAMLog -Level Information -Message "New-CustomADUser started: config='$ConfigPath' ($($profiles.Count) profile(s)), csv='$CsvPath' ($($users.Count) user(s))." -LogConfig $LogConfig
      }

      process {
          $csvLine = 1
          foreach ($user in $users) {
              $csvLine++
              $csvRow = @{}
              $user.PSObject.Properties | ForEach-Object { $csvRow[$_.Name] = $_.Value }

              # Determine the roles for this CSV row
              $rolesRaw = $csvRow['Roles']
              if ([string]::IsNullOrWhiteSpace($rolesRaw)) {
                  $roles = @('Default')
              } else {
                  $roles = @($rolesRaw -split '\s*,\s*' | Where-Object { $_ -ne '' })
              }

              foreach ($role in $roles) {
                  if (-not $profiles.ContainsKey($role)) {
                      Write-IAMLog -Level Warning -Message "Role '$role' is not defined in config file '$ConfigPath'; row skipped." -LogConfig $LogConfig
                      $PSCmdlet.WriteError(
                          [System.Management.Automation.ErrorRecord]::new(
                              [System.InvalidOperationException]::new(
                                  "Role '$role' is not defined in config file '$ConfigPath'."
                              ),
                              'RoleNotFoundInConfig',
                              [System.Management.Automation.ErrorCategory]::ObjectNotFound,
                              $role
                          )
                      )
                      continue
                  }

                  if ($collisions.ContainsKey("$csvLine|$role")) {
                      $collisionMsg = $collisions["$csvLine|$role"]
                      $countFailed++
                      Write-IAMLog -Level Error -Message $collisionMsg -LogConfig $LogConfig
                      $PSCmdlet.WriteError(
                          [System.Management.Automation.ErrorRecord]::new(
                              [System.InvalidOperationException]::new($collisionMsg),
                              'IdentityCollision',
                              [System.Management.Automation.ErrorCategory]::InvalidData,
                              $role
                          )
                      )
                      continue
                  }

                  $adConfig = $profiles[$role].ActiveDirectory

                  # Entropy: cmdlet parameter > profile JSON > 128 by default
                  $entropyBits = if ($PSBoundParameters.ContainsKey('PasswordEntropyBits')) {
                      $PasswordEntropyBits
                  } elseif ($adConfig.PasswordPolicy -and $adConfig.PasswordPolicy.EntropyBits) {
                      [int]$adConfig.PasswordPolicy.EntropyBits
                  } else {
                      128
                  }

                  $resolvedParams = @{}
                  $ruleErrors     = [System.Collections.Generic.List[string]]::new()

                  foreach ($paramDef in $adConfig.Parameters.PSObject.Properties) {
                      $paramName   = $paramDef.Name
                      $paramConfig = $paramDef.Value

                      if (-not $paramConfig.Enabled) { continue }

                      try {
                          $value = Invoke-IAMValueRule -Rule $paramConfig.ValueRule -CsvRow $csvRow -FieldConstraints $adConfig.FieldConstraints
                          if ($null -ne $value -and ($value -isnot [string] -or $value -ne '')) {
                              $resolvedParams[$paramName] = $value
                          }
                      } catch {
                          $ruleErrors.Add("Parameter '$paramName': $_")
                      }
                  }

                  if ($adConfig.OtherAttributes) {
                      $otherAttrs = @{}
                      foreach ($attrDef in $adConfig.OtherAttributes.PSObject.Properties) {
                          $attrName   = $attrDef.Name
                          $attrConfig = $attrDef.Value

                          if (-not $attrConfig.Enabled) { continue }

                          try {
                              $value = Invoke-IAMValueRule -Rule $attrConfig.ValueRule -CsvRow $csvRow -FieldConstraints $adConfig.FieldConstraints
                              if ($null -ne $value -and ($value -isnot [string] -or $value -ne '')) {
                                  $otherAttrs[$attrName] = $value
                              }
                          } catch {
                              $ruleErrors.Add("OtherAttribute '$attrName': $_")
                          }
                      }

                      if ($otherAttrs.Count -gt 0) {
                          $resolvedParams['OtherAttributes'] = $otherAttrs
                      }
                  }

                  if ($ruleErrors.Count -gt 0) {
                      $errorMsg = "Failed to resolve parameters for user '$($csvRow['Prenom']) $($csvRow['Nom'])' (Role: $role):`n" +
                                  ($ruleErrors -join "`n")
                      $countFailed++
                      Write-IAMLog -Level Error -Message $errorMsg -LogConfig $LogConfig
                      $PSCmdlet.WriteError(
                          [System.Management.Automation.ErrorRecord]::new(
                              [System.InvalidOperationException]::new($errorMsg),
                              'ValueRuleResolutionFailed',
                              [System.Management.Automation.ErrorCategory]::InvalidResult,
                              $csvRow
                          )
                      )
                      continue
                  }

                  if ($adConfig.DefaultOU -and -not $resolvedParams.ContainsKey('Path')) {
                      $resolvedParams['Path'] = $adConfig.DefaultOU
                  }

                  $samAccountName = $resolvedParams['SamAccountName']

                  $existingUser = Get-ADUser -Filter "SamAccountName -eq '$samAccountName'" -ErrorAction SilentlyContinue
                  if ($existingUser) {
                      $dupMsg = "Account '$samAccountName' already exists in Active Directory."
                      $countAlreadyExists++
                      Write-IAMLog -Level Warning -Message "$dupMsg (Role: $role)" -LogConfig $LogConfig
                      Write-Output ([PSCustomObject]@{
                          Role              = $role
                          SamAccountName    = $samAccountName
                          GeneratedPassword = $null
                          ResolvedParams    = $resolvedParams
                          InputRow          = $user
                          Status            = 'AlreadyExists'
                          Error             = $dupMsg
                          ADUser            = $null
                          GroupMembership   = $null
                      })
                      $PSCmdlet.WriteError(
                          [System.Management.Automation.ErrorRecord]::new(
                              [System.InvalidOperationException]::new($dupMsg),
                              'ADUserAlreadyExists',
                              [System.Management.Automation.ErrorCategory]::ResourceExists,
                              $samAccountName
                          )
                      )
                      continue
                  }

                  $generatedPassword = New-IAMRandomPassword -EntropyBits $entropyBits
                  $securePassword    = ConvertTo-IAMSecureString -PlainText $generatedPassword

                  $resultBase = [PSCustomObject]@{
                      Role              = $role
                      SamAccountName    = $samAccountName
                      GeneratedPassword = $generatedPassword
                      ResolvedParams    = $resolvedParams
                      InputRow          = $user
                      Status            = $null
                      Error             = $null
                      ADUser            = $null
                      GroupMembership   = $null
                  }

                  if ($PSCmdlet.ShouldProcess($samAccountName, 'New-ADUser')) {
                      try {
                          $adUser = New-ADUser @resolvedParams -AccountPassword $securePassword -PassThru
                          $resultBase.Status = 'Created'
                          $resultBase.ADUser = if ($PassThru) { $adUser } else { $null }
                          $countCreated++
                          Write-Verbose "Created AD user: $samAccountName (Role: $role)"
                          Write-IAMLog -Level Information -Message "Created AD user '$samAccountName' (Role: $role)." -LogConfig $LogConfig
                      } catch {
                          $resultBase.Status = 'Failed'
                          $resultBase.Error  = $_.Exception.Message
                          $countFailed++
                          Write-IAMLog -Level Error -Message "New-ADUser failed for '$samAccountName' (Role: $role): $_" -LogConfig $LogConfig
                          $PSCmdlet.WriteError(
                              [System.Management.Automation.ErrorRecord]::new(
                                  [System.Runtime.InteropServices.ExternalException]::new(
                                      "New-ADUser failed for '$samAccountName' (Role: $role): $_"
                                  ),
                                  'ADUserCreationFailed',
                                  [System.Management.Automation.ErrorCategory]::NotSpecified,
                                  $samAccountName
                              )
                          )
                      }

                      if ($resultBase.Status -eq 'Created' -and $adConfig.ADGroupMember -and
  $adConfig.ADGroupMember.Enabled) {
                          $grpConfig   = $adConfig.ADGroupMember
                          $grpBehavior = [string]$grpConfig.Behavior
                          $grpResolved = [System.Collections.Generic.List[string]]::new()
                          $grpAdded    = [System.Collections.Generic.List[string]]::new()
                          $grpErrors   = [System.Collections.Generic.List[string]]::new()

                          foreach ($mDef in $grpConfig.Membership) {
                              try {
                                  $gn = Invoke-IAMValueRule -Rule $mDef.ValueRule -CsvRow $csvRow -FieldConstraints $adConfig.FieldConstraints
                                  if ($null -ne $gn -and ($gn -isnot [string] -or $gn -ne '')) {
                                      $grpResolved.Add([string]$gn)
                                  }
                              } catch {
                                  $grpErrors.Add("ValueRule: $_")
                              }
                          }

                          foreach ($gn in $grpResolved) {
                              try {
                                  Add-ADGroupMember -Identity $gn -Members $samAccountName -Confirm:$false
                                  $grpAdded.Add($gn)
                                  Write-Verbose "Added '$samAccountName' to group '$gn' (Role: $role)"
                                  Write-IAMLog -Level Information -Message "Added '$samAccountName' to group '$gn' (Role: $role)." -LogConfig $LogConfig
                              } catch {
                                  $em = "Add-ADGroupMember '$gn': $_"
                                  $grpErrors.Add($em)
                                  Write-IAMLog -Level Error -Message $em -LogConfig $LogConfig
                                  $PSCmdlet.WriteError(
                                      [System.Management.Automation.ErrorRecord]::new(
                                          [System.Runtime.InteropServices.ExternalException]::new($em),
                                          'ADGroupMemberAddFailed',
                                          [System.Management.Automation.ErrorCategory]::NotSpecified,
                                          $gn
                                      )
                                  )
                              }
                          }

                          $resultBase.GroupMembership = [PSCustomObject]@{
                              Behavior = $grpBehavior
                              Resolved = $grpResolved.ToArray()
                              Added    = $grpAdded.ToArray()
                              Removed  = @()
                              Errors   = $grpErrors.ToArray()
                          }
                      }
                  } else {
                      $resultBase.Status = 'WhatIf'
                      $countWhatIf++
                      $grpWhatIf = ''
                      if ($adConfig.ADGroupMember -and $adConfig.ADGroupMember.Enabled) {
                          $wgBehav = [string]$adConfig.ADGroupMember.Behavior
                          $wgNames = [System.Collections.Generic.List[string]]::new()
                          foreach ($mDef in $adConfig.ADGroupMember.Membership) {
                              try {
                                  $gn = Invoke-IAMValueRule -Rule $mDef.ValueRule -CsvRow $csvRow -FieldConstraints $adConfig.FieldConstraints
                                  if ($null -ne $gn -and ($gn -isnot [string] -or $gn -ne '')) { $wgNames.Add([string]$gn) }
                              } catch {
                                  # Shown in the preview instead of being dropped: the real run would
                                  # record this failure in GroupMembership.Errors.
                                  Write-Verbose "WhatIf: a group value rule could not be resolved for '$samAccountName': $($_.Exception.Message)"
                                  $wgNames.Add("<unresolved: $($_.Exception.Message)>")
                              }
                          }
                          $grpWhatIf = "`n  ADGroupMember ($wgBehav): $($wgNames -join ', ')"
                      }
                      Write-Information "WhatIf: Would create AD user '$samAccountName' (Role: $role) with params:`n$(
                          $resolvedParams.GetEnumerator() |
                              Sort-Object Key |
                              ForEach-Object {
                                  if ($_.Key -eq 'OtherAttributes' -and $_.Value -is [hashtable]) {
                                      $inner = ($_.Value.GetEnumerator() | Sort-Object Key |
                                          ForEach-Object { "    $($_.Key) = $($_.Value)" }) -join "`n"
                                      "  OtherAttributes =`n$inner"
                                  } else {
                                      "  $($_.Key) = $($_.Value)"
                                  }
                              } | Out-String
                      )$grpWhatIf" -InformationAction Continue
                      Write-IAMLog -Level Information -Message "WhatIf: would create AD user '$samAccountName' (Role: $role)." -LogConfig $LogConfig
                  }

                  Write-Output $resultBase
              }
          }
      }

      end {
          Write-IAMLog -Level Information -Message "New-CustomADUser completed: Created=$countCreated, AlreadyExists=$countAlreadyExists, Failed=$countFailed, WhatIf=$countWhatIf." -LogConfig $LogConfig
      }
  }
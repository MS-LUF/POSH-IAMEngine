  function Set-CustomADUser {
      <#
      .SYNOPSIS
          Modifies existing Active Directory users from a CSV file using a JSON configuration file.

      .DESCRIPTION
          Reads user data from a CSV file and a JSON configuration that maps Active Directory
          Set-ADUser parameters to value rules. Each rule can reference CSV columns via templates,
          direct field mappings, static values, or conditional expressions.

          The JSON configuration supports two formats:
            - Simple   : { "ActiveDirectory": { ... } }
                         Single profile, treated as the 'Default' role.
            - Multi-profile : { "Default": { "ActiveDirectory": { ... } }, "Admin0": { ... }, ... }
                         Each top-level key is a named role.

          The CSV may include an optional 'Roles' column. If a row contains one or more role names
          (comma-separated), one AD account is updated per role using the matching profile. If the
          column is absent or empty, the 'Default' profile is used.

          Role names are matched case-insensitively.

          The account is located by the SamAccountName resolved from the JSON config.
          If no matching account is found in the directory, a non-terminating error is emitted
          and the row/role is skipped.

          Three parameters resolved from the config are automatically excluded from the
          Set-ADUser call because they are not valid for that cmdlet:
            - SamAccountName  used as -Identity to locate the account (not modified)
            - Name            CN rename requires Rename-ADObject (out of scope)
            - Path            OU move requires Move-ADObject (out of scope)

          OtherAttributes handling:
            Set-ADUser does not support -OtherAttributes. Instead the function reads the
            current value of each attribute from the directory (via Get-ADUser -Properties)
            and routes each entry to -Add (attribute absent or empty) or -Replace (attribute
            already has a value). This distinction is required by Set-ADUser.

          ADGroupMember handling:
            If the profile defines an ADGroupMember section (Enabled = true):
            - 'add' behavior: checks current group members via Get-ADGroupMember, then calls
              Add-ADGroupMember for groups where the user is not yet a member.
            - 'replace' behavior: fetches the user's current MemberOf, calls Remove-ADGroupMember
              for all current groups, then Add-ADGroupMember for the desired groups.

          Batch pre-flight: before the first update, every row and role is resolved to its
          SamAccountName and its HR key (the EmployeeID parameter, when the profile enables it). Two
          rows on different CSV lines that resolve to the same SamAccountName with different or
          missing HR keys are namesakes: none of them is processed, each gets an IdentityCollision
          error and counts as Failed. This also runs under -WhatIf. The same line under two roles,
          or the same EmployeeID on two lines, is not a collision.

      .PARAMETER ConfigPath
          Path to the JSON configuration file describing the AD parameter mapping rules.
          The same file used with New-CustomADUser is compatible.

      .PARAMETER CsvPath
          Path to the CSV file containing user data.

      .PARAMETER CsvDelimiter
          Column delimiter used in the CSV file. Defaults to ';'.

      .PARAMETER PassThru
          If specified, returns the updated ADUser object in the result object's ADUser property.

      .EXAMPLE
          Set-CustomADUser -ConfigPath .\Templates\ActiveDirectory\config-example.json `
                           -CsvPath .\Examples\users-example.csv -WhatIf

      .EXAMPLE
          $results = Set-CustomADUser -ConfigPath .\config.json -CsvPath .\users.csv
          $results | Where-Object Status -eq 'Failed' | Select-Object Role, SamAccountName, Error

      .EXAMPLE
          $results = Set-CustomADUser -ConfigPath .\config.json -CsvPath .\users.csv -PassThru
          $results | Where-Object Status -eq 'Updated' | Select-Object Role, SamAccountName, ADUser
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

          # Parameters not valid for Set-ADUser (excluded from being passed through)
          $excludedFromSet = [System.Collections.Generic.HashSet[string]]::new(
              [string[]]@('Name', 'Path'),
              [System.StringComparer]::OrdinalIgnoreCase
          )

          $countUpdated  = 0
          $countNotFound = 0
          $countFailed   = 0
          $countWhatIf   = 0

          # Batch pre-flight: rows that would write to the same account for different people stop here.
          $collisions = Find-IAMIdentityCollision -Entry @(Get-IAMADIdentityEntry -Users @($users) -Profiles $profiles) -Label 'AD account'

          Write-Verbose "Config loaded from '$ConfigPath' ($($profiles.Count) profile(s)). Processing $($users.Count) user(s) from '$CsvPath'."
          Write-IAMLog -Level Information -Message "Set-CustomADUser started: config='$ConfigPath' ($($profiles.Count) profile(s)), csv='$CsvPath' ($($users.Count) user(s))." -LogConfig $LogConfig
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

                  # Names of the LDAP attributes to fetch via Get-ADUser -Properties (specific to the profile)
                  $otherAttrNamesToFetch = @()
                  if ($adConfig.OtherAttributes) {
                      $otherAttrNamesToFetch = @(
                          $adConfig.OtherAttributes.PSObject.Properties |
                              Where-Object { $_.Value.Enabled } |
                              ForEach-Object { $_.Name }
                      )
                  }

                  # Add MemberOf if ADGroupMember is configured in 'replace' mode
                  if ($adConfig.ADGroupMember -and $adConfig.ADGroupMember.Enabled -and
                      ([string]$adConfig.ADGroupMember.Behavior) -eq 'replace') {
                      $otherAttrNamesToFetch = @($otherAttrNamesToFetch) + 'MemberOf'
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

                  $samAccountName = $resolvedParams['SamAccountName']

                  $getADUserParams = @{
                      Filter      = "SamAccountName -eq '$samAccountName'"
                      ErrorAction = 'SilentlyContinue'
                  }
                  if ($otherAttrNamesToFetch.Count -gt 0) {
                      $getADUserParams['Properties'] = $otherAttrNamesToFetch
                  }
                  $existingUser = Get-ADUser @getADUserParams

                  if (-not $existingUser) {
                      $notFoundMsg = "Account '$samAccountName' was not found in Active Directory."
                      $countNotFound++
                      Write-IAMLog -Level Warning -Message "$notFoundMsg (Role: $role)" -LogConfig $LogConfig
                      Write-Output ([PSCustomObject]@{
                          Role            = $role
                          SamAccountName  = $samAccountName
                          ResolvedParams  = $resolvedParams
                          InputRow        = $user
                          Status          = 'NotFound'
                          Error           = $notFoundMsg
                          ADUser          = $null
                          GroupMembership = $null
                      })
                      $PSCmdlet.WriteError(
                          [System.Management.Automation.ErrorRecord]::new(
                              [System.Management.Automation.ItemNotFoundException]::new($notFoundMsg),
                              'ADUserNotFound',
                              [System.Management.Automation.ErrorCategory]::ObjectNotFound,
                              $samAccountName
                          )
                      )
                      continue
                  }

                  # Building the Set-ADUser parameters.
                  # OtherAttributes is intercepted here and routed to -Add or -Replace below.
                  $setParams = @{}
                  foreach ($kv in $resolvedParams.GetEnumerator()) {
                      if ($kv.Key -eq 'SamAccountName') { continue }
                      if ($kv.Key -eq 'OtherAttributes') { continue }
                      if ($excludedFromSet.Contains($kv.Key)) {
                          Write-Verbose "Parameter '$($kv.Key)' is not applicable to Set-ADUser and will be skipped."
                          continue
                      }
                      $setParams[$kv.Key] = $kv.Value
                  }

                  # Route each OtherAttribute to -Add (absent) or -Replace (present)
                  if ($resolvedParams.ContainsKey('OtherAttributes')) {
                      $addAttrs     = @{}
                      $replaceAttrs = @{}

                      foreach ($kv in $resolvedParams['OtherAttributes'].GetEnumerator()) {
                          $currentValue = $existingUser.($kv.Key)
                          if ($null -eq $currentValue -or ($currentValue -is [string] -and $currentValue -eq '')) {
                              $addAttrs[$kv.Key] = $kv.Value
                          } else {
                              $replaceAttrs[$kv.Key] = $kv.Value
                          }
                      }

                      if ($addAttrs.Count -gt 0)     { $setParams['Add']     = $addAttrs }
                      if ($replaceAttrs.Count -gt 0) { $setParams['Replace'] = $replaceAttrs }
                  }

                  $resultBase = [PSCustomObject]@{
                      Role            = $role
                      SamAccountName  = $samAccountName
                      ResolvedParams  = $resolvedParams
                      InputRow        = $user
                      Status          = $null
                      Error           = $null
                      ADUser          = $null
                      GroupMembership = $null
                  }

                  if ($PSCmdlet.ShouldProcess($samAccountName, 'Set-ADUser')) {
                      try {
                          $adUser = Set-ADUser -Identity $samAccountName @setParams -PassThru
                          $resultBase.Status = 'Updated'
                          $resultBase.ADUser = if ($PassThru) { $adUser } else { $null }
                          $countUpdated++
                          Write-Verbose "Updated AD user: $samAccountName (Role: $role)"
                          Write-IAMLog -Level Information -Message "Updated AD user '$samAccountName' (Role: $role)." -LogConfig $LogConfig
                      } catch {
                          $resultBase.Status = 'Failed'
                          $resultBase.Error  = $_.Exception.Message
                          $countFailed++
                          Write-IAMLog -Level Error -Message "Set-ADUser failed for '$samAccountName' (Role: $role): $_" -LogConfig $LogConfig
                          $PSCmdlet.WriteError(
                              [System.Management.Automation.ErrorRecord]::new(
                                  [System.Runtime.InteropServices.ExternalException]::new(
                                      "Set-ADUser failed for '$samAccountName' (Role: $role): $_"
                                  ),
                                  'ADUserUpdateFailed',
                                  [System.Management.Automation.ErrorCategory]::NotSpecified,
                                  $samAccountName
                              )
                          )
                      }

                      if ($resultBase.Status -eq 'Updated' -and $adConfig.ADGroupMember -and
  $adConfig.ADGroupMember.Enabled) {
                          $grpConfig   = $adConfig.ADGroupMember
                          $grpBehavior = [string]$grpConfig.Behavior
                          $grpResolved = [System.Collections.Generic.List[string]]::new()
                          $grpAdded    = [System.Collections.Generic.List[string]]::new()
                          $grpRemoved  = [System.Collections.Generic.List[string]]::new()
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

                          if ($grpBehavior -eq 'replace') {
                              $currentMemberOf = @($existingUser.MemberOf)
                              foreach ($grpDN in $currentMemberOf) {
                                  try {
                                      Remove-ADGroupMember -Identity $grpDN -Members $samAccountName -Confirm:$false
                                      $grpRemoved.Add($grpDN)
                                      Write-Verbose "Removed '$samAccountName' from '$grpDN' (Role: $role)"
                                      Write-IAMLog -Level Information -Message "Removed '$samAccountName' from '$grpDN' (Role: $role)." -LogConfig $LogConfig
                                  } catch {
                                      $em = "Remove-ADGroupMember '$grpDN': $_"
                                      $grpErrors.Add($em)
                                      Write-IAMLog -Level Error -Message $em -LogConfig $LogConfig
                                      $PSCmdlet.WriteError(
                                          [System.Management.Automation.ErrorRecord]::new(
                                              [System.Runtime.InteropServices.ExternalException]::new($em),
                                              'ADGroupMemberRemoveFailed',
                                              [System.Management.Automation.ErrorCategory]::NotSpecified,
                                              $grpDN
                                          )
                                      )
                                  }
                              }
                              foreach ($gn in $grpResolved) {
                                  try {
                                      Add-ADGroupMember -Identity $gn -Members $samAccountName -Confirm:$false
                                      $grpAdded.Add($gn)
                                      Write-Verbose "Added '$samAccountName' to '$gn' (Role: $role)"
                                      Write-IAMLog -Level Information -Message "Added '$samAccountName' to '$gn' (Role: $role)." -LogConfig $LogConfig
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
                          } else {
                              # 'add' mode: Get-ADGroupMember checks membership before adding
                              foreach ($gn in $grpResolved) {
                                  try {
                                      $currentMembers = @(
                                          Get-ADGroupMember -Identity $gn -ErrorAction SilentlyContinue |
                                              Select-Object -ExpandProperty SamAccountName
                                      )
                                      if ($currentMembers -notcontains $samAccountName) {
                                          Add-ADGroupMember -Identity $gn -Members $samAccountName -Confirm:$false
                                          Write-IAMLog -Level Information -Message "Added '$samAccountName' to '$gn' (Role: $role)." -LogConfig $LogConfig
                                      } else {
                                          Write-IAMLog -Level Warning -Message "'$samAccountName' is already a member of '$gn' (Role: $role); no-op." -LogConfig $LogConfig
                                      }
                                      $grpAdded.Add($gn)
                                      Write-Verbose "Added '$samAccountName' to '$gn' (Role: $role)"
                                  } catch {
                                      $em = "ADGroupMember '$gn': $_"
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
                          }

                          $resultBase.GroupMembership = [PSCustomObject]@{
                              Behavior = $grpBehavior
                              Resolved = $grpResolved.ToArray()
                              Added    = $grpAdded.ToArray()
                              Removed  = $grpRemoved.ToArray()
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
                      Write-Information "WhatIf: Would update AD user '$samAccountName' (Role: $role) with params:`n$(
                          $setParams.GetEnumerator() |
                              Sort-Object Key |
                              ForEach-Object {
                                  if (($_.Key -eq 'Add' -or $_.Key -eq 'Replace') -and $_.Value -is [hashtable]) {
                                      $inner = ($_.Value.GetEnumerator() | Sort-Object Key |
                                          ForEach-Object { "    $($_.Key) = $($_.Value)" }) -join "`n"
                                      "  -$($_.Key) (OtherAttributes) =`n$inner"
                                  } else {
                                      "  $($_.Key) = $($_.Value)"
                                  }
                              } | Out-String
                      )$grpWhatIf" -InformationAction Continue
                      Write-IAMLog -Level Information -Message "WhatIf: would update AD user '$samAccountName' (Role: $role)." -LogConfig $LogConfig
                  }

                  Write-Output $resultBase
              }
          }
      }

      end {
          Write-IAMLog -Level Information -Message "Set-CustomADUser completed: Updated=$countUpdated, NotFound=$countNotFound, Failed=$countFailed, WhatIf=$countWhatIf." -LogConfig $LogConfig
      }
  }
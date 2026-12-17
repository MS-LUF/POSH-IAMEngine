# IAMENGINE

Multi-backend identity provisioning PowerShell module. It creates user accounts in multiple directories (Active Directory, Entra ID, application REST APIs) from a CSV file and a JSON configuration file, without writing a line of code for each new use case.

## Version
### 0.3.x
- support only Active Directory backend. Other backend (Entra and Rest API) will be implemented in the next release.
- 0.3.3: `New-CustomBackendUser` creates accounts through **backend plugins**, separate modules that implement the IAMENGINE plugin contract (see [HOWTO - Use a backend plugin](HOWTO.md#9-use-a-backend-plugin)).
- 0.3.4: file logging also works under `-WhatIf`: a preview run now writes its log (it used to print `What if: ... Add Content` and log nothing).
- 0.3.5: `Set-CustomBackendUser` updates existing accounts through a backend plugin (capability `SetAccount`); creation and update share one run (private `Invoke-IAMBackendRun`).
- 0.3.6: `New-CustomBackendUser` adds created accounts to the groups of their profile through the plugin (capability `GroupMember`).
- 0.3.7: test plan fixes. `Tests\Run-Tests.ps1` now returns a non-zero exit code when a test or a test file fails (it always returned 0) and can run the suite under Windows PowerShell 5.1 and PowerShell 7 (`-Shell Both`); every PowerShell file is ASCII so the whole suite runs on 5.1. Under `-WhatIf`, a group value rule that fails is shown as `<unresolved: message>` in the `ADGroupMember` preview of `New-CustomADUser` / `Set-CustomADUser` instead of being silently dropped.
- 0.3.8: the help of `New-CustomBackendUser` / `Set-CustomBackendUser` describes group membership (it still said groups were not handled). `Tests\Run-Tests.ps1` gains a mandatory PSScriptAnalyzer phase after the Pester tests: its findings count in the exit code, and a missing PSScriptAnalyzer fails the run.
- 0.3.9: the PSScriptAnalyzer phase of `Tests\Run-Tests.ps1` uses the default rules at every severity, the same analysis as the CI pipeline (`-Settings PSGallery` checked only about 20 rules and missed what CI reported). Every finding is fixed or suppressed with a justification: the generated password is converted to a `SecureString` in one private helper, `ConvertTo-IAMSecureString`; the test plugins have help; the AD stubs, `Resolve-IAMTemplate` and the runner carry justified suppressions.
- 0.3.10: `New-CustomBackendUser -Stage Prepare|Complete` creates accounts in two passes for backends that need a prerequisite loaded some time before the account (plugin contract 1.1: optional `Initialize-IAMBackendAccount`, capability `PrepareAccount`, and `New-IAMBackendAccount -Prepared`). The results `Deferred` (cannot be created yet) and `Conflict` (the identity belongs to someone else) are counted apart instead of as failures. See HOWTO.md, "Staged creation".
- 0.3.11: batch pre-flight against namesakes. Before the first write, every cmdlet resolves the whole CSV; two lines that give the same identity (`SamAccountName` in AD, the plugin's `Get-IAMBackendIdentity` for a backend: contract 1.2, optional capability `Identity`) with different or missing HR keys (`EmployeeID` in AD) are both skipped with `IdentityCollision`, also under `-WhatIf`. See HOWTO.md, "Namesakes: the batch pre-flight".

## Supported backends

| Backend | Cmdlet | Status |
|---|---|---|
| Active Directory | `New-CustomADUser` | Available |
| Active Directory | `Set-CustomADUser` | Available |
| Backend plugin (separate module) | `New-CustomBackendUser` | Available (account creation) |
| Backend plugin (separate module) | `Set-CustomBackendUser` | Available (account update) |
| Entra ID | `New-CustomEntraIDUser` | Planned |
| Application REST API | `New-CustomRESTUser` | Planned |

---

## Prerequisites

- PowerShell 5.1 or higher
- `ActiveDirectory` module (RSAT) for the AD backend
- For a backend plugin: the plugin module and its own prerequisites (a plugin may require Windows PowerShell 5.1)

---

## Installation

```powershell
Import-Module .\IAMENGINE.psd1
```

## Quick start

```powershell
# Preview the accounts of the example CSV with the example configuration: nothing is written
New-CustomADUser -ConfigPath .\Templates\ActiveDirectory\config-example.json `
                 -CsvPath .\Examples\users-example.csv -WhatIf
```

## Documentation

| Document | Content |
|---|---|
| [HOWTO.md](HOWTO.md) | How to use the module, with examples: CSV, JSON configuration, value rules, the four cmdlets, groups, logging, passwords, recipes, troubleshooting, and **how to write a backend plugin** (the plugin contract and a complete sample plugin) |
| [Tests/README.md](Tests/README.md) | The test suite and how to run it |
| [Templates/ActiveDirectory/config-example.json](Templates/ActiveDirectory/config-example.json) | A complete multi-profile AD configuration |
| [Examples/users-example.csv](Examples/users-example.csv) | Example input |

---
## Module architecture

```
IAMENGINE/
├── IAMENGINE.psd1                          # Module manifest
├── IAMENGINE.psm1                          # Loader (automatic dot-sourcing)
├── Public/
│   ├── New-CustomADUser.ps1               # AD account creation
│   ├── New-CustomBackendUser.ps1          # Account creation through a backend plugin
│   ├── Set-CustomADUser.ps1               # Modification of existing AD accounts
│   └── Set-CustomBackendUser.ps1          # Account update through a backend plugin
├── Private/
│   ├── ConvertTo-IAMNoDiacritics.ps1      # Accent removal
│   ├── Resolve-IAMTemplate.ps1            # Resolution of {Field:N} templates
│   ├── Invoke-IAMValueRule.ps1            # JSON rule engine
│   ├── New-IAMRandomPassword.ps1          # Password generator
│   ├── ConvertTo-IAMSecureString.ps1      # Generated password -> SecureString (the only plain-text conversion)
│   ├── Resolve-IAMConfigProfiles.ps1      # Simple/multi-profile JSON normalization (any backend section)
│   ├── Import-IAMBackendPlugin.ps1        # Backend plugin loading and contract check
│   ├── Invoke-IAMBackendRun.ps1           # Shared run of New-/Set-CustomBackendUser
│   ├── Limit-IAMFieldLength.ps1           # MaxLength transform / FieldConstraints primitive (truncate or error)
│   ├── Write-IAMLog.ps1                   # Logging orchestration (level filter, mode dispatch, fallback)
│   ├── Write-IAMFileLogEntry.ps1          # File-mode log writer
│   ├── Write-IAMEventLogEntry.ps1         # Windows Event Log-mode log writer
│   └── Test-IAMEventLogSourceExists.ps1   # Mockable wrapper around EventLog.SourceExists
├── Templates/
│   └── ActiveDirectory/
│       └── config-example.json            # Reference configuration
└── Examples/
    └── users-example.csv                  # Test data
```

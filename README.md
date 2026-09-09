# IAMENGINE

Multi-backend identity provisioning PowerShell module. It creates user accounts in multiple directories (Active Directory, Entra ID, application REST APIs) from a CSV file and a JSON configuration file, without writing a line of code for each new use case.

## Version
### 0.3.x
- support only Active Directory backend. Other backend (Entra and Rest API) will be implemented in the next release.

## Supported backends

| Backend | Cmdlet | Status |
|---|---|---|
| Active Directory | `New-CustomADUser` | Available |
| Active Directory | `Set-CustomADUser` | Available |
| Entra ID | `New-CustomEntraIDUser` | Planned |
| Application REST API | `New-CustomRESTUser` | Planned |

---

## Prerequisites

- PowerShell 5.1 or higher
- `ActiveDirectory` module (RSAT) for the AD backend

---

## Installation

```powershell
Import-Module .\IAMENGINE.psd1
```

---

## Usage — Active Directory

The module exposes two cmdlets for Active Directory, both driven by the same CSV file and the same JSON configuration file:

| Cmdlet | Action | Prior check |
|---|---|---|
| `New-CustomADUser` | Creates an account | Error if the account **already exists** |
| `Set-CustomADUser` | Modifies an existing account | Error if the account **cannot be found** |

---

### 1. Prepare the CSV file

The CSV must use `;` as delimiter (configurable) and contain the following columns:

| Column | Description |
|---|---|
| `Nom` | Last name |
| `Prenom` | First name |
| `DisplayName` | Display name |
| `Email` | Email address |
| `IdentifiantRH` | Unique HR identifier |
| `NomManager` | Manager's name |
| `IdentifiantRHManager` | Manager's HR identifier |
| `NomEquipe` | Team / department name |
| `StatutRH` | Employee status (`Actif` / `Inactif`) |
| `DateDebut` | Contract start date (`YYYY-MM-DD`) |
| `DateFin` | Contract end date (`YYYY-MM-DD`), empty for permanent contracts |
| `Telephone` | Landline phone number (optional) |
| `Portable` | Mobile phone number (optional) |
| `Roles` | Configuration profiles to apply, comma-separated (optional — default: `Default`) |

Example: [`Examples/users-example.csv`](Examples/users-example.csv)

### 2. Prepare the JSON configuration file

The JSON file describes how to build each `New-ADUser` / `Set-ADUser` parameter from the CSV columns.

#### Simple format (single profile)

```json
{
  "ActiveDirectory": {
    "DefaultOU": "OU=Users,DC=company,DC=local",
    "PasswordPolicy": { "EntropyBits": 128 },
    "Parameters": {
      "ADParameterName": { "Enabled": true, "ValueRule": { ... } }
    },
    "OtherAttributes": {
      "ldapAttributeName": { "Enabled": true, "ValueRule": { ... } }
    }
  }
}
```

#### Multi-profile format (multiple roles)

When the CSV `Roles` column contains multiple profiles (e.g. `Admin0,Admin1`), the JSON must define them as named sections. The `Default` profile is used if `Roles` is empty or absent.

```json
{
  "Default": {
    "ActiveDirectory": { ... }
  },
  "Admin0": {
    "ActiveDirectory": { ... }
  },
  "Admin1": {
    "ActiveDirectory": { ... }
  }
}
```

For each role present in `Roles`, a separate account is created or updated using the corresponding profile's configuration. Profile names are case-insensitive.

#### Sections of the `ActiveDirectory` block

| Section | Description |
|---|---|
| `DefaultOU` | Destination OU when creating |
| `PasswordPolicy.EntropyBits` | Target password entropy (40–512, default: 128) |
| `Parameters` | Named `New-ADUser` / `Set-ADUser` parameters |
| `OtherAttributes` | Additional LDAP attributes (passed via `-OtherAttributes`) |
| `ADGroupMember` | AD group memberships to apply after creation/update |

The `OtherAttributes` section is optional. Each entry is passed to `New-ADUser` via `-OtherAttributes` as a hashtable. It allows setting any LDAP attribute not exposed as a named parameter (e.g. `telephoneNumber`, `mobile`, `extensionAttribute1`…).

Full example: [`Templates/ActiveDirectory/config-example.json`](Templates/ActiveDirectory/config-example.json)

### 3. Create accounts — `New-CustomADUser`

```powershell
# Simulation (no writes to AD)
New-CustomADUser -ConfigPath .\Templates\ActiveDirectory\config-example.json `
                 -CsvPath .\Examples\users-example.csv `
                 -WhatIf

# Actual creation
$results = New-CustomADUser -ConfigPath .\config.json -CsvPath .\users.csv

# Export generated passwords
$results | Select-Object SamAccountName, GeneratedPassword |
    Export-Csv -Path .\passwords.csv -Delimiter ';' -NoTypeInformation
```

Available parameters:

| Parameter | Type | Description |
|---|---|---|
| `-ConfigPath` | String | Path to the JSON configuration file |
| `-CsvPath` | String | Path to the users CSV file |
| `-CsvDelimiter` | String | CSV delimiter (default: `;`) |
| `-PasswordEntropyBits` | Int | Target password entropy in bits (overrides the JSON value) |
| `-PassThru` | Switch | Includes the created `ADUser` object in the output |
| `-WhatIf` | Switch | Simulates without writing to AD |
| `-Verbose` | Switch | Displays processing details |
| `-ErrorAction` | String | Standard PowerShell behavior (`Stop`, `Continue`, `SilentlyContinue`) |

Properties of the returned object:

| Property | Description |
|---|---|
| `Role` | Name of the profile used (`Default`, `Admin0`, …) |
| `SamAccountName` | AD identifier created |
| `GeneratedPassword` | Generated password in cleartext |
| `ResolvedParams` | Parameters passed to `New-ADUser` |
| `InputRow` | Original CSV row |
| `Status` | `Created`, `AlreadyExists`, `Failed`, `WhatIf` |
| `Error` | Error message if `Status = Failed` |
| `ADUser` | Returned AD object (only with `-PassThru`) |
| `GroupMembership` | Result of AD group operations (see ADGroupMember section) |

---

### 4. Modify existing accounts — `Set-CustomADUser`

Uses the same CSV file and the same JSON file as `New-CustomADUser`. The `SamAccountName` resolved from the configuration serves as the identity key to locate the account (`-Identity` of `Set-ADUser`) — it is not modified.

Three parameters from the JSON are automatically excluded from the `Set-ADUser` call because they don't apply to it:

| Excluded parameter | Reason |
|---|---|
| `SamAccountName` | Used as `-Identity` |
| `Name` | CN renaming via `Rename-ADObject` (out of scope) |
| `Path` | OU move via `Move-ADObject` (out of scope) |

```powershell
# Simulation
Set-CustomADUser -ConfigPath .\Templates\ActiveDirectory\config-example.json `
                 -CsvPath .\Examples\users-example.csv `
                 -WhatIf

# Actual modification
$results = Set-CustomADUser -ConfigPath .\config.json -CsvPath .\users.csv

# Show failures
$results | Where-Object Status -eq 'Failed' | Select-Object SamAccountName, Error

# Show accounts not found
$results | Where-Object Status -eq 'NotFound' | Select-Object SamAccountName, Error
```

Available parameters:

| Parameter | Type | Description |
|---|---|---|
| `-ConfigPath` | String | Path to the JSON configuration file |
| `-CsvPath` | String | Path to the users CSV file |
| `-CsvDelimiter` | String | CSV delimiter (default: `;`) |
| `-PassThru` | Switch | Includes the updated `ADUser` object in the output |
| `-WhatIf` | Switch | Simulates without writing to AD |
| `-Verbose` | Switch | Displays processing details |
| `-ErrorAction` | String | Standard PowerShell behavior (`Stop`, `Continue`, `SilentlyContinue`) |

Properties of the returned object:

| Property | Description |
|---|---|
| `Role` | Name of the profile used (`Default`, `Admin0`, …) |
| `SamAccountName` | Targeted AD identifier |
| `ResolvedParams` | Parameters passed to `Set-ADUser` |
| `InputRow` | Original CSV row |
| `Status` | `Updated`, `NotFound`, `Failed`, `WhatIf` |
| `Error` | Error message if `Status = Failed` |
| `ADUser` | Returned AD object (only with `-PassThru`) |
| `GroupMembership` | Result of AD group operations (see ADGroupMember section) |

---

## JSON rule engine

Each AD parameter (`Parameters` section) and each additional LDAP attribute (`OtherAttributes` section) is driven by a `ValueRule`. Four types are available.

### `Field` — direct value from a CSV column

```json
{
  "Type": "Field",
  "Field": "NomEquipe",
  "Transforms": []
}
```

### `Template` — template combining multiple columns

```json
{
  "Type": "Template",
  "Template": "n-{Prenom:2}{Nom}",
  "Transforms": ["RemoveDiacritics", "ToLower", "RemoveSpaces"]
}
```

Template token syntax:

| Token | Result |
|---|---|
| `{Column}` | Full value of the column |
| `{Column:N}` | The first N characters |
| `{Column:Start:Length}` | Substring starting at index `Start` for `Length` characters |

### `Static` — fixed value

```json
{
  "Type": "Static",
  "Value": true
}
```

### `Conditional` — value based on a condition

```json
{
  "Type": "Conditional",
  "Condition": {
    "Field": "StatutRH",
    "Operator": "Equals",
    "Value": "Actif"
  },
  "TrueValue": true,
  "FalseValue": false
}
```

Available operators: `Equals`, `NotEquals`, `Contains`, `StartsWith`, `EndsWith`, `GreaterThan`, `LessThan`

### Transforms

Transforms are applied in array order, after the value is resolved. Most are plain strings; `MaxLength` is a parameterized transform written as an object instead:

| Transform | Effect |
|---|---|
| `RemoveDiacritics` | Removes accents (`é→e`, `à→a`, `ü→u`…) |
| `ToLower` | Lowercase |
| `ToUpper` | Uppercase |
| `Trim` | Removes leading/trailing whitespace |
| `RemoveSpaces` | Removes all spaces |
| `RemoveSpecialChars` | Keeps only `a-z A-Z 0-9 - _ .` |
| `{ "Type": "MaxLength", "Length": N, "OnExceed": "Truncate"\|"Error" }` | Caps the **resolved attribute value** to `N` characters. `OnExceed` defaults to `Truncate`; `Error` rejects the value instead — the parameter/attribute fails to resolve like any other `ValueRule` error (`ValueRuleResolutionFailed`) |

```json
"SamAccountName": {
  "Enabled": true,
  "ValueRule": {
    "Type": "Template",
    "Template": "n-{Prenom:2}{Nom}",
    "Transforms": [
      "RemoveDiacritics", "ToLower", "RemoveSpaces", "RemoveSpecialChars",
      { "Type": "MaxLength", "Length": 20, "OnExceed": "Error" }
    ]
  }
}
```

### FieldConstraints — maximum size of a CSV field

The optional `FieldConstraints` section (per profile, sibling of `Parameters`/`OtherAttributes`/`ADGroupMember`) caps the **raw CSV field value** wherever that field is consumed — by a `Field` ValueRule, or by any `{FieldName}` token inside a `Template` — without having to repeat `{FieldName:N}` slicing in every template that references it.

```json
"FieldConstraints": {
  "NomEquipe": { "MaxLength": 20, "OnExceed": "Truncate" },
  "Prenom":    { "MaxLength": 30, "OnExceed": "Error" }
}
```

- `MaxLength` is required; `OnExceed` is optional and defaults to `Truncate`.
- The constraint is applied to the raw field value **before** any explicit `{FieldName:N}` / `{FieldName:Start:Length}` slicing in a template — the explicit slice always operates on the already-capped value.
- Attribute-level `MaxLength` transforms (above) and `FieldConstraints` are independent and can be combined: `FieldConstraints` protects composition (e.g. a group name built from `{NomEquipe}`), while an attribute's `MaxLength` transform protects the final value regardless of how it was composed (important for AD hard limits such as `sAMAccountName` ≤ 20 characters).

---

## AD group management — ADGroupMember

The optional `ADGroupMember` section in each JSON profile manages AD group membership after an account is created or updated.

```json
"ADGroupMember": {
  "Enabled": true,
  "Behavior": "add",
  "Membership": [
    { "ValueRule": { "Type": "Static", "Value": "GRP-ALL-EMPLOYEES" } },
    { "ValueRule": { "Type": "Template", "Template": "GRP-{NomEquipe}", "Transforms": ["ToUpper"] } },
    {
      "ValueRule": {
        "Type": "Conditional",
        "Condition": { "Field": "StatutRH", "Operator": "Equals", "Value": "Actif" },
        "TrueValue": "GRP-ACTIVE",
        "FalseValue": null
      }
    }
  ]
}
```

| Property | Values | Description |
|---|---|---|
| `Enabled` | `true` / `false` | Enables or disables group management |
| `Behavior` | `add` / `replace` | See below |
| `Membership` | Array of `ValueRule` | List of groups to apply |

### Behavior depending on `Behavior`

| Mode | `New-CustomADUser` | `Set-CustomADUser` |
|---|---|---|
| `add` | Directly adds each resolved group | Checks membership via `Get-ADGroupMember`, adds only if not already a member |
| `replace` | Adds the resolved groups (new account, nothing to remove) | Removes all current memberships (`MemberOf`), then adds the resolved groups |

Groups whose `ValueRule` returns `null` or an empty string are silently skipped. AD call errors on a group (group not found, access denied) are non-terminating: the account's status remains `Created`/`Updated` and details are in `GroupMembership.Errors`.

If `ADGroupMember` is absent or `Enabled = false`, the output object's `GroupMembership` property is `$null`.

---

## Additional LDAP attributes — OtherAttributes

The JSON `OtherAttributes` section allows setting any LDAP attribute of the AD schema that isn't exposed as a named `New-ADUser` parameter. Each key is the LDAP name of the attribute, and its value is a standard `ValueRule`.

```json
"OtherAttributes": {

  "telephoneNumber": {
    "Enabled": true,
    "ValueRule": {
      "Type": "Field",
      "Field": "Telephone",
      "Transforms": []
    }
  },

  "mobile": {
    "Enabled": true,
    "ValueRule": {
      "Type": "Field",
      "Field": "Portable",
      "Transforms": []
    }
  },

  "extensionAttribute1": {
    "Enabled": true,
    "ValueRule": {
      "Type": "Static",
      "Value": "IAMENGINE"
    }
  },

  "info": {
    "Enabled": true,
    "ValueRule": {
      "Type": "Template",
      "Template": "Provisioned by IAMENGINE — RH: {IdentifiantRH} — Team: {NomEquipe}",
      "Transforms": []
    }
  }

}
```

Behavior:

- Attributes with `"Enabled": false` are ignored.
- If the resolved value is empty or null, the attribute is silently excluded from the hashtable passed to `New-ADUser`.
- All `ValueRule` types (`Field`, `Template`, `Static`, `Conditional`) and all transforms can be used.
- In `-WhatIf` mode, resolved attributes are displayed as a tree in the informational output.

---

## Logging

Both cmdlets log lifecycle events (run start/end, per-account outcome, group membership changes, errors) through
the optional top-level `Logging` section of the JSON config — a sibling of the profile sections (`Default`,
`Admin0`, …), read once regardless of which profile/role is active:

```json
"Logging": {
  "Enabled": true,
  "MinimumLevel": "Information",
  "Mode": "File",
  "File": {
    "Path": "%USERPROFILE%\\Documents\\Logs",
    "FileName": "IAMENGINE-{yyyyMMdd}.log"
  },
  "EventLog": {
    "LogName": "Application",
    "Source": "IAMENGINE",
    "EventIdInformation": 1000,
    "EventIdWarning": 2000,
    "EventIdError": 3000
  }
}
```

| Property | Values | Description |
|---|---|---|
| `Enabled` | `true` / `false` | Master switch. If the section is absent, logging is disabled. |
| `MinimumLevel` | `Information` / `Warning` / `Error` | Entries below this level are dropped. Defaults to `Information`. |
| `Mode` | `File` / `EventLog` | Target for log entries. Defaults to `File`. |
| `File.Path` | String | Folder for the log file. Supports `%VAR%` environment variables. Defaults to `%USERPROFILE%\Documents\Logs`. |
| `File.FileName` | String | Log file name. The token `{yyyyMMdd}` is replaced with the current date. Defaults to `IAMENGINE-{yyyyMMdd}.log`. |
| `EventLog.LogName` | String | Windows Event Log to write to. Defaults to `Application`. |
| `EventLog.Source` | String | Event source name, registered automatically on first use if missing (requires sufficient rights). Defaults to `IAMENGINE`. |
| `EventLog.EventIdInformation` / `EventIdWarning` / `EventIdError` | Int | Event ID used for each severity level, set independently. Default to `1000` / `2000` / `3000`. |

If Event Log mode fails (e.g. the process cannot register the source), the entry automatically falls back to file
logging instead of being lost; if file logging also fails, the failure is surfaced once via `Write-Warning` /
`Write-Verbose` rather than interrupting the provisioning run. A logging failure never stops account
creation/modification.

### What gets logged

| Level | Examples |
|---|---|
| Information | Run started/completed (with summary counts), account created/updated, group added/removed, `-WhatIf` simulation |
| Warning | Account already exists / not found (row skipped), role not found in config, group membership already satisfied (no-op) |
| Error | Config/CSV read or parse failure, `ValueRule` resolution failure, `New-ADUser`/`Set-ADUser` failure, `Add-ADGroupMember`/`Remove-ADGroupMember` failure |

---

## Password generation

Each account receives a random password generated by `New-IAMRandomPassword`.

The length is automatically computed from a target entropy:

```
length = ceil(EntropyBits / log2(charsetSize))
```

The charset has 69 characters (uppercase, lowercase, digits, special characters), i.e. **~6.11 bits per character**.

| Target entropy | Generated length | Recommended use |
|---|---|---|
| 80 bits | 14 characters | Minimum acceptable |
| 128 bits | 21 characters | Standard (default) |
| 256 bits | 42 characters | Privileged accounts |

Compliance with Active Directory complexity rules is guaranteed (at least one uppercase, one lowercase, one digit, one special character). Generation uses `System.Security.Cryptography.RandomNumberGenerator`.

The password policy is configured in the JSON (`PasswordPolicy.EntropyBits`) or overridden via the cmdlet's `-PasswordEntropyBits` parameter. The cmdlet parameter takes priority.

---

## Module architecture

```
IAMENGINE/
├── IAMENGINE.psd1                          # Module manifest
├── IAMENGINE.psm1                          # Loader (automatic dot-sourcing)
├── Public/
│   ├── New-CustomADUser.ps1               # AD account creation
│   └── Set-CustomADUser.ps1               # Modification of existing AD accounts
├── Private/
│   ├── ConvertTo-IAMNoDiacritics.ps1      # Accent removal
│   ├── Resolve-IAMTemplate.ps1            # Resolution of {Field:N} templates
│   ├── Invoke-IAMValueRule.ps1            # JSON rule engine
│   ├── New-IAMRandomPassword.ps1          # Password generator
│   ├── Resolve-IAMConfigProfiles.ps1      # Simple/multi-profile JSON normalization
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

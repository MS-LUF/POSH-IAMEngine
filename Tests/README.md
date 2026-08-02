# Tests — IAMENGINE

Pester 5 unit test suite covering all private and public functions of the module.

---

## Prerequisites

- PowerShell 5.1 or higher
- Pester 5.0 or higher (the RSAT / ActiveDirectory module is **not** required)

```powershell
Install-Module Pester -MinimumVersion 5.0 -Force -SkipPublisherCheck
```

---

## Running the tests

```powershell
# From the repository root
.\Tests\Run-Tests.ps1

# With JUnit report (Azure DevOps, GitHub Actions…)
.\Tests\Run-Tests.ps1 -OutputFormat JUnitXml

# Filter by tag
.\Tests\Run-Tests.ps1 -Tag Unit
```

The runner exits with code `0` if all tests pass, or with the number of failures as the exit code — compatible with CI/CD pipelines.

The XML report is written to `Tests\TestResults.*.xml`.

---

## Structure

```
Tests/
├── Run-Tests.ps1                              # Pester 5 runner
├── README.md                                  # This file
├── Stubs/
│   └── ActiveDirectory.Stubs.ps1             # Get/New/Set-ADUser stubs
├── Private/
│   ├── ConvertTo-IAMNoDiacritics.Tests.ps1
│   ├── Resolve-IAMTemplate.Tests.ps1
│   ├── Invoke-IAMValueRule.Tests.ps1
│   ├── New-IAMRandomPassword.Tests.ps1
│   └── Resolve-IAMConfigProfiles.Tests.ps1
└── Public/
    ├── New-CustomADUser.Tests.ps1
    └── Set-CustomADUser.Tests.ps1
```

---

## Coverage — 222 tests

### Private functions

#### `ConvertTo-IAMNoDiacritics` — 12 tests

| Context | Tests |
|---|---|
| Common accents | é→e, à→a, ü→u, ç→c, ñ→n, ë→e, â→a, mixed string |
| Strings without diacritics | Unchanged ASCII, digits/special characters, empty string, case preservation |

#### `Resolve-IAMTemplate` — 14 tests

| Context | Tests |
|---|---|
| `{Field}` — full value | Simple token, multi-token, literal text, missing field, empty field |
| `{Field:N}` — first N characters | 2 chars, 1 char, N ≥ length, N = 0, combination |
| `{Field:Start:Length}` — substring | Index 0, non-zero index, truncation at end, start ≥ length |

#### `Invoke-IAMValueRule` — 28 tests

| Context | Tests |
|---|---|
| `Field` type | Direct value, error if `Field` missing |
| `Template` type | Multi-field, error if `Template` missing |
| `Static` type | String, boolean, `$null` value |
| `Conditional` type | Operators: `Equals` (true condition), `Equals` (false condition), `NotEquals`, `Contains`, `StartsWith`, `EndsWith`, `GreaterThan`, `LessThan`; unknown operator; missing `Condition` property |
| Unknown type | Exception with type name |
| Transforms | `RemoveDiacritics`, `ToLower`, `ToUpper`, `Trim`, `RemoveSpaces`, `RemoveSpecialChars`, chaining, no-op on boolean, unknown transform |

#### `New-IAMRandomPassword` — 15 tests

| Context | Tests |
|---|---|
| Length by entropy | 40 bits → 7 chars, 80 → 14, 128 → 21, 256 → 42, default 128 |
| AD complexity | ≥ 1 uppercase, ≥ 1 lowercase, ≥ 1 digit, ≥ 1 special, only allowed charset |
| Ambiguous characters excluded | No `0` (zero) across 50 calls, no `1` (one) across 50 calls |
| Randomness | Two calls produce different passwords |
| Parameter validation | `EntropyBits` < 40 → error; `EntropyBits` > 512 → error |

#### `Resolve-IAMConfigProfiles` — 9 tests

| Context | Tests |
|---|---|
| Simple format (`ActiveDirectory` at root level) | Returns a hashtable, `Default` key present, `Default.ActiveDirectory` not null |
| Multi-profile format | Count = number of valid profiles, all profile names present, `ActiveDirectory` of each profile correct |
| Invalid config | No valid profile → exception |
| Profile without `ActiveDirectory` | Skipped (count and key) |
| Case-insensitivity | `ContainsKey` case-insensitive (`admin0` / `ADMIN0` / `Admin0`) |

---

### Public functions

The AD cmdlets (`Get-ADUser`, `New-ADUser`, `Set-ADUser`, `Get-ADGroupMember`, `Add-ADGroupMember`, `Remove-ADGroupMember`) are **mocked** via the stubs in `Tests/Stubs/ActiveDirectory.Stubs.ps1`. No connection to a domain is required.

Each test file creates its JSON and CSV files in `$TestDrive` (an isolated temporary directory, automatically cleaned up by Pester between `Describe` blocks).

#### `New-CustomADUser` — 70 tests

| Context | Tests |
|---|---|
| Successful creation | Status `Created`, resolved SamAccountName, non-empty password, `New-ADUser` called ×1, `Path` = DefaultOU, `OtherAttributes` passed, `ADUser` null without `-PassThru`, `ADUser` populated with `-PassThru`, disabled parameter not passed |
| Account already exists | Status `AlreadyExists`, `New-ADUser` not called, `GeneratedPassword` null, non-terminating error written |
| `-WhatIf` mode | Status `WhatIf`, `New-ADUser` not called |
| `New-ADUser` failure | Status `Failed`, `Error` contains the exception message |
| Multiple users | Number of results = number of CSV rows, `New-ADUser` called ×N |
| Entropy override | `-PasswordEntropyBits 256` → 42-character password |
| Loading errors | Nonexistent `ConfigPath`, nonexistent `CsvPath`, invalid JSON, missing `ActiveDirectory` section → terminating error |
| Single role | Status `Created`, `Role` = profile name, SamAccountName via profile template, `Path` = profile's DefaultOU, `New-ADUser` ×1 |
| Multiple roles | 2 results for 1 CSV row (2 roles), `New-ADUser` ×2, both roles in `Role`, distinct SamAccountNames |
| Empty Roles → Default | `Role` = `Default`, SamAccountName via Default template |
| Missing Roles column → Default | `Role` = `Default` |
| Unknown role | Non-terminating error, `New-ADUser` not called |
| Case-insensitivity | `admin0` matches the `Admin0` profile |
| Per-profile entropy | Admin0 (40 bits) → 7 chars, Admin1 (256 bits) → 42 chars |
| Advanced security parameters | `AccountNotDelegated`, `SmartcardLogonRequired`, `CompoundIdentitySupported`, `KerberosEncryptionType`, `AuthenticationPolicy`, `AuthenticationPolicySilo` passed; boolean value `false` not filtered out |
| ADGroupMember — section disabled | `Add-ADGroupMember` not called; `GroupMembership` null |
| ADGroupMember — section absent | `Add-ADGroupMember` not called; `GroupMembership` null |
| ADGroupMember — `add` mode (Static) | `Add-ADGroupMember` ×2, correct Identity (GRP-TEST-1, GRP-TEST-2), correct `Members`, `GroupMembership.Behavior = add`, `Added` contains both groups, `Removed` empty |
| ADGroupMember — `replace` mode (new account) | `Add-ADGroupMember` called for the target group, `Remove-ADGroupMember` not called, `Behavior = replace` |
| ADGroupMember — `Conditional` with null FalseValue | `Add-ADGroupMember` ×1 (only the non-null group), `Resolved` contains only the non-null group |
| ADGroupMember — `-WhatIf` | `Add-ADGroupMember` not called, `GroupMembership` null |
| ADGroupMember — `Add-ADGroupMember` error | Non-terminating error, `Status = Created` maintained, `GroupMembership.Errors` populated |

#### `Set-CustomADUser` — 74 tests

| Context | Tests |
|---|---|
| Successful update | Status `Updated`, correct SamAccountName, `Set-ADUser` ×1, `-Identity` = SamAccountName, `ADUser` null without `-PassThru`, `ADUser` populated with `-PassThru` |
| Excluded parameters | `Name`, `Path` and `SamAccountName` absent from the modification parameters passed to `Set-ADUser` |
| OtherAttributes → `-Add` | `$null` attribute on the account → `-Add`; `-Replace` absent |
| OtherAttributes → `-Replace` | Populated attribute → `-Replace` with the new value; `-Add` absent |
| OtherAttributes mixed case | `-Add` for the absent one, `-Replace` for the present one, simultaneously |
| `Get-ADUser -Properties` | Called with the JSON's OtherAttributes names (`telephoneNumber`, `extensionAttribute1`) |
| Account not found | Status `NotFound`, `Set-ADUser` not called, non-terminating error, message contains the SamAccountName |
| `-WhatIf` mode | Status `WhatIf`, `Set-ADUser` not called |
| `Set-ADUser` failure | Status `Failed`, `Error` contains the exception message |
| Multiple users | Number of results = CSV rows, `Set-ADUser` called ×N |
| Loading errors | Same 4 cases as `New-CustomADUser` |
| Single role | Status `Updated`, `Role` = profile name, SamAccountName via profile template, `Set-ADUser` ×1 |
| Multiple roles | 2 results for 1 CSV row, `Set-ADUser` ×2 |
| Empty Roles → Default | `Role` = `Default` |
| Missing Roles column → Default | `Role` = `Default` |
| Unknown role | Non-terminating error, `Set-ADUser` not called |
| Case-insensitivity | `admin0` matches the `Admin0` profile |
| `-Properties` matching the profile | `Get-ADUser` called with the active profile's OtherAttributes |
| Advanced security parameters | `AccountNotDelegated`, `SmartcardLogonRequired`, `CompoundIdentitySupported`, `KerberosEncryptionType`, `AuthenticationPolicy`, `AuthenticationPolicySilo` passed; boolean value `false` not filtered out |
| ADGroupMember — section disabled or absent | `Add-ADGroupMember` not called, `Get-ADGroupMember` not called, `GroupMembership` null |
| ADGroupMember — `add` mode (with check) | `Get-ADGroupMember` ×2, `Add-ADGroupMember` ×2 if not a member, `Added` contains both groups, `Behavior = add` |
| ADGroupMember — `add` mode (already a member) | `Add-ADGroupMember` not called, `Added.Count = 2` (groups visited) |
| ADGroupMember — `replace` mode (Remove + Add) | `Get-ADUser` with `MemberOf`, `Remove-ADGroupMember` ×2 with correct DNs, `Add-ADGroupMember` for the target group, `Removed.Count = 2`, `Added` contains the target group, `Behavior = replace` |
| ADGroupMember — `replace` mode (empty MemberOf) | `Remove-ADGroupMember` not called, `Add-ADGroupMember` called for the target group |
| ADGroupMember — `-WhatIf` | `Add-ADGroupMember` not called, `Get-ADGroupMember` not called |
| ADGroupMember — `Remove-ADGroupMember` error | Non-terminating error, `Status = Updated` maintained, `GroupMembership.Errors` populated |

---

## Test strategy

### AD dependency isolation

The RSAT module (`ActiveDirectory`) is not available outside a Windows domain. The stubs defined in `Stubs/ActiveDirectory.Stubs.ps1` provide ordinary PowerShell functions (`Get-ADUser`, `New-ADUser`, `Set-ADUser`) that Pester can then intercept via `Mock`. The module's functions make no distinction between a real AD call and a mock.

### Loading the functions under test

Private and public functions are loaded via dot-sourcing in the `BeforeAll` block of each test file. This avoids depending on the module import mechanism (`Import-Module`) and allows each function to be tested independently.

### Test data

The JSON (configuration) and CSV (users) files needed for the public cmdlet tests are created on the fly in `$TestDrive`, Pester's isolated temporary directory. This directory is automatically cleaned up after each `Describe` block, leaving no residue on the system.

### Mock scope

| Scope | Usage |
|---|---|
| `BeforeAll` of a `Context` | Mock active for all `It`s in the `Context` — standard case |
| `BeforeAll` of a `Describe` | Global mock for all contexts — rarely used |

Each `Context` defines its own `Get-ADUser` mock to precisely simulate the tested case (account absent, account present with or without attribute values).

### Verifying AD calls

`Should -Invoke` assertions with `-ParameterFilter` verify not only that the AD cmdlet is called the right number of times, but also that the parameters passed are correct (e.g., `-Add` contains `telephoneNumber`, `-Replace` contains `extensionAttribute1` with the correct value).

### Add / Replace routing

The `Set-CustomADUser` tests cover the three cases of `OtherAttributes` routing:

| Current value | Expected parameter |
|---|---|
| `$null` | `-Add` |
| Non-empty string | `-Replace` |
| Mixed (some null, some populated) | `-Add` and `-Replace` simultaneously |

### AD group management (ADGroupMember)

The `ADGroupMember` section tests cover both behaviors for each cmdlet:

| Behavior | Cmdlet | Tested behavior |
|---|---|---|
| `add` (`New-CustomADUser`) | `Add-ADGroupMember` | Direct addition of each resolved group |
| `replace` (`New-CustomADUser`) | `Add-ADGroupMember` | Same — new account, nothing removed beforehand |
| `add` (`Set-CustomADUser`) | `Get-ADGroupMember` then `Add-ADGroupMember` | Membership check before adding (idempotent) |
| `replace` (`Set-CustomADUser`) | `Remove-ADGroupMember` + `Add-ADGroupMember` | Removal of all current memberships (`MemberOf`), then addition of the desired groups |

Groups resolved by `ValueRule` (Static, Template, Conditional) follow the same `null`/empty filtering logic as `Parameters` and `OtherAttributes`. A `FalseValue: null` in a Conditional rule is silently skipped.

AD call errors (group not found, access denied) are non-terminating: `Status` remains `Created` / `Updated`, and details are in `GroupMembership.Errors`. The `GroupMembership` property is `$null` if the `ADGroupMember` section is absent or disabled (`Enabled: false`).

### Role management

The role tests validate multi-profile behavior across both public functions. Each scenario is covered independently:

| Scenario | Expected behavior |
|---|---|
| Single role in `Roles` | 1 account created/updated with the specified profile |
| Multiple roles (`Admin0,Admin1`) | N accounts, one per role, distinct results |
| Empty `Roles` or missing column | `Default` profile used automatically |
| Unknown role in the JSON | Non-terminating error, account not created/updated |
| Role name case | `admin0` matches `Admin0` (case-insensitive) |
| Per-profile entropy | Each profile can define its own `PasswordPolicy.EntropyBits` |
| `-Properties` per profile | `Get-ADUser` receives only the active profile's LDAP attributes |

# IAMENGINE - How-to guide

This guide explains how to use IAMENGINE, with examples, and how to connect a new backend through a plugin. The
[README](README.md) gives the overview: what the module is, its version history, the supported backends and the
module architecture.

Contents

1. [Before you start](#1-before-you-start)
2. [How a run works](#2-how-a-run-works)
3. [Prepare the CSV file](#3-prepare-the-csv-file)
4. [Write the JSON configuration](#4-write-the-json-configuration)
5. [Value rules: build each value from the CSV](#5-value-rules-build-each-value-from-the-csv)
6. [Active Directory: create accounts](#6-active-directory-create-accounts---new-customaduser)
7. [Active Directory: update accounts](#7-active-directory-update-accounts---set-customaduser)
8. [Active Directory: groups and extra attributes](#8-active-directory-groups-and-extra-attributes)
9. [Use a backend plugin](#9-use-a-backend-plugin)
10. [Logging](#10-logging)
11. [Passwords](#11-passwords)
12. [Recipes](#12-recipes)
13. [Write a backend plugin](#13-write-a-backend-plugin)
14. [Troubleshooting](#14-troubleshooting)
15. [Known limits](#15-known-limits)

---

## 1. Before you start

| You need | For |
|---|---|
| Windows PowerShell 5.1 or PowerShell 7 | Everything |
| The `ActiveDirectory` module (RSAT) and rights to create/modify users | `New-CustomADUser`, `Set-CustomADUser` |
| The plugin module of the backend, and its own prerequisites | `New-CustomBackendUser`, `Set-CustomBackendUser` |

Import the module from the repository folder, and check the four cmdlets are there:

```powershell
Import-Module .\IAMENGINE.psd1
Get-Command -Module IAMENGINE

# CommandType  Name                    Version  Source
# -----------  ----                    -------  ------
# Function     New-CustomADUser        0.3.11   IAMENGINE
# Function     New-CustomBackendUser   0.3.11   IAMENGINE
# Function     Set-CustomADUser        0.3.11   IAMENGINE
# Function     Set-CustomBackendUser   0.3.11   IAMENGINE
```

To import it by name (`Import-Module IAMENGINE`), copy the folder to one of the folders of `$env:PSModulePath`, for
example `$HOME\Documents\WindowsPowerShell\Modules\IAMENGINE` (5.1) or `$HOME\Documents\PowerShell\Modules\IAMENGINE` (7).

Every cmdlet supports `-WhatIf`. **Always run a preview first**: it resolves every value and shows what would be
created or changed, without writing anything.

---

## 2. How a run works

All four cmdlets work the same way. Only the last step depends on the backend.

```
users.csv  ---------------------------------+
  one row per person                        |
  optional "Roles" column                   v
                                    for each row, for each role of the row:
config.json                           1. pick the profile of that role (Default, Admin0, ...)
  "Logging"   (optional)              2. resolve every enabled value rule of the profile
  "Backends"  (plugins only)             against the row (Field, Template, Static, Conditional)
  "Default", "Admin0", ...            3. send the resolved values to the backend:
    one block per backend                - Active Directory: New-ADUser / Set-ADUser
                                         - a plugin: New-IAMBackendAccount / Set-IAMBackendAccount
                                      4. groups, logging, and one result object per account
```

- **One row can give several accounts**: a row whose `Roles` column holds `Default,Admin0` gives two accounts, one per
  profile (for example a standard account and an admin account).
- **A problem with one account does not stop the run**: it becomes a non-terminating error and a result with
  `Status = Failed` (or `AlreadyExists` / `NotFound`), and the next account is processed.
- **A problem with the run itself stops it**: unreadable configuration or CSV, missing section, plugin that cannot be
  loaded or connected.
- **Namesakes are stopped before the first write**: see the next section.

### Namesakes: the batch pre-flight

Before it writes anything, every cmdlet resolves the whole CSV and checks that no two people would get the same
account. For each row and role it takes the identity the account will have and the person's HR key:

| Cmdlets | Identity | HR key |
|---|---|---|
| `New-CustomADUser`, `Set-CustomADUser` | The resolved `SamAccountName` | The resolved `EmployeeID`, when the profile enables it |
| `New-CustomBackendUser`, `Set-CustomBackendUser` | What the plugin's `Get-IAMBackendIdentity` returns (contract 1.2, capability `Identity`) | Idem |

Two rows on **different CSV lines** with the same identity (case ignored) and **different HR keys, or a missing key**,
are namesakes: **neither is processed**. Each gets an `IdentityCollision` error and counts as `Failed`; the other
rows run as usual. The check also runs under `-WhatIf`, so the preview shows it:

```
AD account 'jdupont' (CSV line 2, Role: Default) is also the identity of CSV line 7 (Role: Default),
with a different or missing HR key: none of these rows is processed. Check for namesakes.
```

- Not a collision: one line under two roles (one person), and two lines with the same HR key (the same person twice).
- The message names the identity, the roles and the CSV lines, never the HR keys.
- To fix it, decide who keeps the identity, and give the other person another one (in the CSV, or in the rule that
  builds the identity). Two lines that are the same person need the same HR key.
- A profile without an HR key (no `EmployeeID` in AD) cannot tell two lines apart: every repeated identity stops.
- A plugin without the `Identity` capability runs as before, with a warning that no pre-flight was done.

---

## 3. Prepare the CSV file

- One row per person, first line = column names.
- Delimiter `;` by default (`-CsvDelimiter ','` to change it).
- **Save it as UTF-8** so accented names (`Elodie Perier` with accents) are read correctly: the cmdlets read the CSV as
  UTF-8 on both PowerShell 5.1 and 7.
- The column names are free: the configuration refers to them by name. The only column with a meaning of its own is
  `Roles`.

| Column | Meaning |
|---|---|
| `Roles` | Optional. Profiles to apply to this person, comma-separated (`Admin0,Admin1`). Empty or missing column: `Default`. Profile names are case-insensitive. |
| any other | Data used by the value rules: `{Prenom}`, `"Field": "Nom"`, ... |

The example file [`Examples/users-example.csv`](Examples/users-example.csv) uses these columns:

| Column | Description |
|---|---|
| `Nom` / `Prenom` | Last name / first name |
| `DisplayName` | Display name |
| `Email` | Email address |
| `IdentifiantRH` / `IdentifiantRHManager` | HR identifier of the person / of the manager |
| `NomManager` | Manager's name |
| `NomEquipe` | Team / department |
| `StatutRH` | `Actif` / `Inactif` |
| `DateDebut` / `DateFin` | Contract start / end (`YYYY-MM-DD`), `DateFin` empty for permanent contracts |
| `Telephone` / `Portable` | Landline / mobile (optional) |
| `Roles` | Profiles to apply (optional) |

```csv
Nom;Prenom;DisplayName;Email;IdentifiantRH;NomManager;IdentifiantRHManager;NomEquipe;StatutRH;DateDebut;DateFin;Telephone;Portable;Roles
Dupont;Jean;Jean Dupont;jean.dupont@entreprise.com;RH001;Martin Pierre;RH000;Informatique;Actif;2024-01-15;;+33 1 23 45 67 01;+33 6 12 34 56 01;Admin0,Admin1
Martin;Marie;Marie Martin;marie.martin@entreprise.com;RH002;Dupont Jean;RH001;Ressources Humaines;Actif;2024-02-01;2025-12-31;+33 1 23 45 67 02;;
```

Jean Dupont gets two accounts (profiles `Admin0` and `Admin1`); Marie Martin gets one (`Default`).

---

## 4. Write the JSON configuration

### File layout

```json
{
  "Logging":  { "...": "optional, see section 10" },
  "Backends": { "...": "plugins only, see section 9" },

  "Default": {
    "ActiveDirectory": { "...": "how to build a standard AD account" },
    "JsonFile":        { "...": "how to build the same person in a plugin backend" }
  },
  "Admin0": {
    "ActiveDirectory": { "...": "how to build an admin account" }
  }
}
```

- Every top-level key other than `Logging` and `Backends` is a **profile** (a role). `Logging` and `Backends` are
  reserved and never profiles.
- A profile holds **one block per backend**. Each cmdlet reads only its own block: `New-CustomADUser` reads
  `ActiveDirectory`, `New-CustomBackendUser` reads the block named after the plugin's backend. A profile without a block
  for the backend does not exist for that cmdlet.
- `Default` is the profile used when the `Roles` column is empty or missing.

**Simple format.** A file with only one profile may put the backend block at the root; it is read as the `Default`
profile:

```json
{
  "ActiveDirectory": {
    "DefaultOU": "OU=Users,DC=company,DC=local",
    "Parameters": { "...": "..." }
  }
}
```

### Blocks of a profile

Each backend block holds **parameters**, each with an `Enabled` switch and a `ValueRule` (section 5):

```json
"Parameters": {
  "GivenName": { "Enabled": true,  "ValueRule": { "Type": "Field", "Field": "Prenom" } },
  "Title":     { "Enabled": false, "ValueRule": { "Type": "Static", "Value": "Unused for now" } }
}
```

- `"Enabled": false` skips the parameter, so you can keep a rule in the file without using it.
- A rule that resolves to `null` or an empty string is **not sent** to the backend (for example an empty `Telephone`
  column).

The other sections depend on the backend:

| Section | Active Directory | Plugin |
|---|---|---|
| `Parameters` | Named parameters of `New-ADUser` / `Set-ADUser` | Values sent to the plugin; the plugin's documentation lists the names it expects |
| `OtherAttributes` | Extra LDAP attributes (section 8) | - |
| `FieldConstraints` | Maximum length of CSV fields (section 5) | Not applied (see [Known limits](#15-known-limits)) |
| `DefaultOU` | OU of new accounts, when `Path` is not a parameter | - |
| `PasswordPolicy.EntropyBits` | Password strength (section 11) | - (the plugin handles passwords) |
| `ADGroupMember` | AD groups (section 8) | - |
| `GroupMember` | - | Groups through the plugin (section 9) |

A complete AD configuration with three profiles: [`Templates/ActiveDirectory/config-example.json`](Templates/ActiveDirectory/config-example.json).

---

## 5. Value rules: build each value from the CSV

Every value (an AD parameter, an LDAP attribute, a group name, a plugin value) is described by a `ValueRule`. There
are four types, followed by optional transforms.

The examples below use this CSV row:

| Prenom | Nom | NomEquipe | StatutRH | IdentifiantRH | Quantite |
|---|---|---|---|---|---|
| `Élodie` | `Périer` | `Ressources Humaines` | `Actif` | `RH003` | `12` |

### `Field`: the value of a column

```json
{ "Type": "Field", "Field": "NomEquipe" }
```
Result: `Ressources Humaines`. A column that does not exist gives `null`, so the parameter is not sent.

### `Template`: text built from several columns

```json
{ "Type": "Template", "Template": "{Prenom}.{Nom}@entreprise.com" }
```
Result: `Élodie.Périer@entreprise.com` (add transforms to clean it, below).

| Token | Gives | Example | Result |
|---|---|---|---|
| `{Column}` | The whole value | `{Nom}` | `Périer` |
| `{Column:N}` | The first N characters | `{Prenom:2}` | `Él` |
| `{Column:Start:Length}` | `Length` characters from index `Start` (0-based) | `{IdentifiantRH:2:3}` | `003` |

A token whose column does not exist is replaced by an empty string. Text outside the braces is kept as is.

### `Static`: a fixed value

```json
{ "Type": "Static", "Value": true }
```
The value is used as is, with its JSON type: string, number, boolean or `null`.

### `Conditional`: one value or another

```json
{
  "Type": "Conditional",
  "Condition": { "Field": "StatutRH", "Operator": "Equals", "Value": "Actif" },
  "TrueValue": true,
  "FalseValue": false
}
```
Result: `true`.

| Operator | True when the column... |
|---|---|
| `Equals` / `NotEquals` | is / is not the value (case-insensitive) |
| `Contains` / `StartsWith` / `EndsWith` | contains / starts with / ends with the value (case-insensitive) |
| `GreaterThan` / `LessThan` | is a number greater / lower than the value (`Quantite` `12` `GreaterThan` `10`: true) |

`TrueValue` and `FalseValue` are fixed values. Use `null` to send nothing in one of the two cases, for example to add a
group only to active people (section 8).

### Transforms

Transforms run in order, after the value is resolved, and only on text values.

| Transform | Effect | `Élodie Périer` gives |
|---|---|---|
| `RemoveDiacritics` | Removes accents | `Elodie Perier` |
| `ToLower` / `ToUpper` | Lowercase / uppercase | `élodie périer` / `ÉLODIE PÉRIER` |
| `Trim` | Removes leading and trailing spaces | |
| `RemoveSpaces` | Removes every space | `ÉlodiePérier` |
| `RemoveSpecialChars` | Keeps only `a-z A-Z 0-9 - _ .` | `lodiePrier` (use `RemoveDiacritics` first) |
| `{ "Type": "MaxLength", "Length": N, "OnExceed": "Truncate" }` | Cuts the value to N characters | |
| `{ "Type": "MaxLength", "Length": N, "OnExceed": "Error" }` | Refuses a value longer than N: the account fails (`ValueRuleResolutionFailed`) | |

`OnExceed` defaults to `Truncate`.

**Worked example**: an AD login of at most 20 characters, refused rather than cut if it is too long:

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

| Step | Value |
|---|---|
| Template `n-{Prenom:2}{Nom}` | `n-ÉlPérier` |
| `RemoveDiacritics` | `n-ElPerier` |
| `ToLower` | `n-elperier` |
| `RemoveSpaces`, `RemoveSpecialChars` | `n-elperier` |
| `MaxLength` 20 | `n-elperier` (10 characters: accepted) |

### `FieldConstraints`: limit a CSV column everywhere it is used (Active Directory)

`MaxLength` limits **one final value**. `FieldConstraints` limits **a CSV column** wherever a rule of the profile uses
it, in a `Field` rule or in any `{Column}` token of a template, so you do not repeat `{NomEquipe:20}` in every template:

```json
"ActiveDirectory": {
  "FieldConstraints": {
    "NomEquipe": { "MaxLength": 20, "OnExceed": "Truncate" },
    "Prenom":    { "MaxLength": 30, "OnExceed": "Error" }
  },
  "Parameters": { "...": "..." }
}
```

- `MaxLength` is required; `OnExceed` defaults to `Truncate`.
- The limit applies to the raw column **before** any `{Column:N}` slicing in a template.
- Both can be combined: `FieldConstraints` keeps composed values reasonable (a group name `GRP-{NomEquipe}`), while a
  `MaxLength` transform guarantees a hard limit on the final value (`sAMAccountName`: 20 characters).

---

## 6. Active Directory: create accounts - `New-CustomADUser`

### A minimal configuration

```json
{
  "Default": {
    "ActiveDirectory": {
      "DefaultOU": "OU=Users,DC=company,DC=local",
      "PasswordPolicy": { "EntropyBits": 128 },
      "Parameters": {
        "Name":              { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom} {Nom}" } },
        "GivenName":         { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Prenom" } },
        "Surname":           { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Nom" } },
        "SamAccountName":    { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom}.{Nom}",
                               "Transforms": ["RemoveDiacritics", "ToLower", "RemoveSpaces", "RemoveSpecialChars",
                                              { "Type": "MaxLength", "Length": 20, "OnExceed": "Error" }] } },
        "UserPrincipalName": { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom}.{Nom}@company.local",
                               "Transforms": ["RemoveDiacritics", "ToLower", "RemoveSpaces"] } },
        "Enabled":           { "Enabled": true, "ValueRule": { "Type": "Conditional",
                               "Condition": { "Field": "StatutRH", "Operator": "Equals", "Value": "Actif" },
                               "TrueValue": true, "FalseValue": false } }
      }
    }
  }
}
```

- Always enable `Name` (required by `New-ADUser`) and `SamAccountName` (IAMENGINE uses it to check whether the
  account already exists, and `Set-CustomADUser` uses it to find the account).
- Any other parameter name of `New-ADUser` can be used (`DisplayName`, `EmailAddress`, `EmployeeID`, `Department`,
  `Title`, `AccountExpirationDate`, `Path`, ...). Values are passed as they are; AD validates them.
- `Path` wins over `DefaultOU`; without either, AD uses the default Users container.
- The password is generated (section 11) and passed as `-AccountPassword`: do not configure it.

### Run it

```powershell
# 1. Preview: resolves everything, checks existing accounts, writes nothing
New-CustomADUser -ConfigPath .\config.json -CsvPath .\users.csv -WhatIf

# 2. Create
$results = New-CustomADUser -ConfigPath .\config.json -CsvPath .\users.csv

# 3. Look at the outcome
$results | Group-Object Status | Select-Object Name, Count
$results | Where-Object Status -ne 'Created' | Select-Object Role, SamAccountName, Status, Error
```

The preview prints each account and its resolved values:

```
What if: Performing the operation "New-ADUser" on target "jean.dupont".
WhatIf: Would create AD user 'jean.dupont' (Role: Default) with params:
  Enabled = True
  GivenName = Jean
  Name = Jean Dupont
  Path = OU=Users,DC=company,DC=local
  SamAccountName = jean.dupont
  Surname = Dupont
```

### Parameters

| Parameter | Description |
|---|---|
| `-ConfigPath` | JSON configuration file (required) |
| `-CsvPath` | CSV file (required) |
| `-CsvDelimiter` | CSV delimiter, default `;` |
| `-PasswordEntropyBits` | Password strength in bits (40-512); overrides `PasswordPolicy.EntropyBits` |
| `-PassThru` | Adds the created `ADUser` object to each result |
| `-WhatIf` / `-Confirm` | Preview / ask before each account |
| `-Verbose` | Details of each step |
| `-ErrorAction` | `Stop` stops at the first failed account; `SilentlyContinue` hides per-account errors (results still say `Failed`) |

### Results

One object per account (per row and role):

| Property | Description |
|---|---|
| `Role` | Profile used |
| `SamAccountName` | Login of the account |
| `GeneratedPassword` | The generated password, **in clear text** (`$null` unless `Created`) |
| `ResolvedParams` | Parameters passed to `New-ADUser` |
| `InputRow` | The CSV row |
| `Status` | `Created`, `AlreadyExists`, `Failed`, `WhatIf` |
| `Error` | Error message when not `Created` |
| `ADUser` | The AD object (only with `-PassThru`) |
| `GroupMembership` | Result of the AD groups (section 8), `$null` without `ADGroupMember` |

**Handle the passwords with care**: they are in clear text in the results. Hand them over through a secure channel
and do not leave an export on disk:

```powershell
$results | Where-Object Status -eq 'Created' |
    Select-Object SamAccountName, GeneratedPassword |
    Export-Csv -Path .\passwords.csv -Delimiter ';' -NoTypeInformation
# ... hand the file over securely, then delete it
```

---

## 7. Active Directory: update accounts - `Set-CustomADUser`

`Set-CustomADUser` uses **the same CSV and the same configuration** as `New-CustomADUser`. It finds each account by
the `SamAccountName` resolved from the configuration, and updates it with the other parameters.

```powershell
# Preview
Set-CustomADUser -ConfigPath .\config.json -CsvPath .\users.csv -WhatIf

# Update, then list the accounts that do not exist
$results = Set-CustomADUser -ConfigPath .\config.json -CsvPath .\users.csv
$results | Where-Object Status -eq 'NotFound' | Select-Object SamAccountName, Error
$results | Where-Object Status -eq 'Failed'   | Select-Object SamAccountName, Error
```

- Parameters: the same as `New-CustomADUser`, without `-PasswordEntropyBits` (the password is not changed).
- Statuses: `Updated`, `NotFound`, `Failed`, `WhatIf`. Results have no `GeneratedPassword`.
- Three parameters of the configuration are **not** sent to `Set-ADUser`:

| Parameter | Why |
|---|---|
| `SamAccountName` | It identifies the account (`-Identity`); it is never renamed |
| `Name` | Renaming the CN needs `Rename-ADObject` (not handled) |
| `Path` | Moving the account needs `Move-ADObject` (not handled) |

- `OtherAttributes` are routed per attribute: `-Add` when the account has no value for it yet, `-Replace` when it has
  one. The preview shows both lists.

---

## 8. Active Directory: groups and extra attributes

### `ADGroupMember`: AD groups of the account

```json
"ADGroupMember": {
  "Enabled": true,
  "Behavior": "add",
  "Membership": [
    { "ValueRule": { "Type": "Static", "Value": "GRP-ALL-EMPLOYEES" } },
    { "ValueRule": { "Type": "Template", "Template": "GRP-{NomEquipe}", "Transforms": ["RemoveDiacritics", "ToUpper", "RemoveSpaces"] } },
    { "ValueRule": { "Type": "Conditional",
                     "Condition": { "Field": "StatutRH", "Operator": "Equals", "Value": "Actif" },
                     "TrueValue": "GRP-ACTIVE", "FalseValue": null } }
  ]
}
```

Each `Membership` entry gives one group name. A name that resolves to `null` or empty is skipped: above, `GRP-ACTIVE`
is only added for active people.

| `Behavior` | `New-CustomADUser` | `Set-CustomADUser` |
|---|---|---|
| `add` | Adds each group | Adds each group the account is not already a member of |
| `replace` | Adds each group (a new account has none) | **Removes every current group** (`MemberOf`), then adds the resolved ones |

Use `replace` only if the configuration lists **all** the groups the account should have.

- A group that cannot be added (unknown group, access denied) is a non-terminating error; the account stays
  `Created` / `Updated`, and the details are in `GroupMembership.Errors`.
- `GroupMembership` holds `Behavior`, `Resolved`, `Added`, `Removed` and `Errors`. It is `$null` when the section is
  missing or `Enabled` is `false`.
- Under `-WhatIf` no group is touched; the preview lists them on an `ADGroupMember` line. A group rule that fails is
  shown as `<unresolved: message>`.

### `OtherAttributes`: any LDAP attribute

For attributes that are not a named parameter of `New-ADUser` (`telephoneNumber`, `mobile`, `extensionAttribute1`,
`info`, ...). The key is the LDAP name; the value is a normal rule:

```json
"OtherAttributes": {
  "telephoneNumber":     { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Telephone" } },
  "mobile":              { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "Portable" } },
  "extensionAttribute1": { "Enabled": true, "ValueRule": { "Type": "Static", "Value": "IAMENGINE" } },
  "info":                { "Enabled": true, "ValueRule": { "Type": "Template",
                           "Template": "Provisioned by IAMENGINE - HR: {IdentifiantRH} - Team: {NomEquipe}" } }
}
```

They are passed as `-OtherAttributes` on creation, and as `-Add` / `-Replace` on update (section 7). An empty value
(Marie Martin has no mobile number) is skipped.

---

## 9. Use a backend plugin

A **backend plugin** is a separate PowerShell module (named `IAMENGINE.<Backend>` by convention) that creates and
updates accounts in one backend: an application API, a directory, an identity governance tool... IAMENGINE keeps the
CSV, the profiles, the value rules and the logging, and hands each account's **resolved values** to the plugin.
IAMENGINE does not depend on any plugin: it loads the one the configuration names, when a run needs it.

### Install the plugin

Copy the plugin module to a folder of `$env:PSModulePath` (or `Import-Module` it before the run), and install its
prerequisites. Check it can be found:

```powershell
Get-Module -ListAvailable IAMENGINE.JsonFile
```

### Configure it

Declare the plugin in `Backends`, then give each profile a block named after the backend. The plugin's documentation
lists its settings and the parameter names it expects.

```json
{
  "Backends": {
    "JsonFile": {
      "Module": "IAMENGINE.JsonFile",
      "MinimumVersion": "0.1.0",
      "StorePath": "%TEMP%\\IAMENGINE-howto\\accounts.json"
    }
  },

  "Default": {
    "JsonFile": {
      "Parameters": {
        "UserName":    { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom}.{Nom}", "Transforms": ["RemoveDiacritics", "ToLower", "RemoveSpaces"] } },
        "DisplayName": { "Enabled": true, "ValueRule": { "Type": "Template", "Template": "{Prenom} {Nom}" } },
        "Department":  { "Enabled": true, "ValueRule": { "Type": "Field", "Field": "NomEquipe" } }
      },
      "GroupMember": {
        "Enabled": true,
        "Behavior": "add",
        "Membership": [ { "ValueRule": { "Type": "Static", "Value": "ALL-STAFF" } } ]
      }
    }
  }
}
```

| Key | Meaning |
|---|---|
| `Backends.<Backend>.Module` | **Required.** Name of the plugin module. |
| `Backends.<Backend>.MinimumVersion` | Optional. Lowest plugin version accepted. |
| `Backends.<Backend>.<setting>` | Settings of the plugin (connection, tenant, store...): the plugin reads them. |
| `<Profile>.<Backend>.Parameters` | The values to send, as in section 4. Only enabled parameters with a non-empty value are sent. |
| `<Profile>.<Backend>.GroupMember` | Optional. Groups of a new account, same shape as `ADGroupMember`. The plugin's documentation says which `Behavior` values it accepts. |

The `ActiveDirectory` block and plugin blocks can live side by side in the same profile: each cmdlet reads its own.

### Create and update accounts

```powershell
# Preview: the plugin may read the backend to check, but writes nothing
New-CustomBackendUser -ConfigPath .\config.json -CsvPath .\users.csv -WhatIf

# Create
$results = New-CustomBackendUser -ConfigPath .\config.json -CsvPath .\users.csv
$results | Format-Table Role, Identity, Status, RequestId

# Update
$results = Set-CustomBackendUser -ConfigPath .\config.json -CsvPath .\users.csv
$results | Where-Object Status -eq 'NotFound' | Select-Object Identity, Error

# Several backends declared in the file: name the one to use
New-CustomBackendUser -ConfigPath .\config.json -CsvPath .\users.csv -Backend JsonFile
```

| Parameter | Meaning |
|---|---|
| `-ConfigPath`, `-CsvPath`, `-CsvDelimiter` | As for the AD cmdlets; the `Roles` column works the same way. |
| `-Backend` | A key of `Backends` (case-insensitive). Optional when exactly one backend is declared. |
| `-Stage` | `New-CustomBackendUser` only: `All` (default), `Prepare` or `Complete`. See "Staged creation" below. |
| `-WhatIf`, `-Confirm`, `-ErrorAction` | Passed on to the plugin. `-ErrorAction Stop` stops at the first account the plugin refuses; `SilentlyContinue` hides per-account errors. |

What a run does:

1. Loads the plugin and checks it: contract version **1.x**, and the capability the cmdlet needs (`NewAccount` or
   `SetAccount`).
2. Asks the plugin to check the configuration (the `Backends` block and every profile block), once.
3. Resolves the values of every row and role, then runs the batch pre-flight (section 2): asks the plugin for each
   account's identity (`Get-IAMBackendIdentity`) and stops the namesakes. Nothing is sent yet.
4. Connects the plugin, once. A plugin may prompt here, for example for a smart-card PIN.
5. For each row and role: calls the plugin, logs the outcome, returns the result.
6. `New-CustomBackendUser` only: for each `Created` account whose profile enables `GroupMember`, resolves the group
   names and asks the plugin to add them (capability `GroupMember`).
7. Disconnects the plugin and logs a summary, also when the run stops on an error.

### Staged creation (`-Stage`)

Some backends need a prerequisite loaded **some time before** the account can be created: for example an HR record
that the backend replicates on a schedule, so that a creation requested at once is refused. A plugin that knows this
(contract **1.1**, capability `PrepareAccount`) lets you create in two passes over the same CSV:

```powershell
# 1. Load the prerequisites: Staged
New-CustomBackendUser -ConfigPath .\config.json -CsvPath .\hires.csv -Stage Prepare

# 2. Later: create the accounts whose prerequisites are ready (Created, then their groups); the others are Deferred
New-CustomBackendUser -ConfigPath .\config.json -CsvPath .\hires.csv -Stage Complete

# 3. Repeat step 2 until no account is Deferred (the created ones then show AlreadyExists)
```

| `-Stage` | Plugin function | Statuses | Groups |
|---|---|---|---|
| `All` (default) | `New-IAMBackendAccount` | `Created`, `AlreadyExists`, `Conflict`, `Deferred`, `Failed`, `WhatIf` | For `Created` |
| `Prepare` | `Initialize-IAMBackendAccount` | `Staged`, `AlreadyExists`, `Conflict`, `Failed`, `WhatIf` | Never |
| `Complete` | `New-IAMBackendAccount -Prepared` | `Created`, `AlreadyExists`, `Conflict`, `Deferred`, `Failed`, `WhatIf` | For `Created` |

- `Prepare` and `Complete` need a plugin with the `PrepareAccount` capability; otherwise the run stops before any call
  (`BackendPluginRejected`). With `All`, a plugin of contract 1.0 works as before.
- `Complete` never writes the prerequisites again: it can be run as often as needed. When to run `Prepare` again,
  and how long to wait, depends on the backend: read the plugin's documentation and its `Deferred` messages.
- `-WhatIf` works with every stage: the plugin reports what it would do.
- The summary counts `Deferred` and `Conflict` when there are any, and a last warning says when deferred accounts need
  another `Complete` run.

### Results

The results come from the plugin. They use the same property names as the AD results where they mean the same thing:

| Property | Description |
|---|---|
| `Backend` | Name of the backend |
| `Role` | Profile used |
| `Identity` | The account in the backend (login, id...) |
| `Status` | Creation: `Created`, `AlreadyExists`, `Failed`, `WhatIf`, and, from some plugins, `Staged` (stage `Prepare`), `Deferred` (cannot be created yet: run `-Stage Complete` again later) and `Conflict` (the identity belongs to someone else). Update: `Updated`, `NotFound`, `Failed`, `WhatIf` |
| `Error` | Error message when not successful |
| `GeneratedPassword` | Depends on the plugin; may be a `SecureString` |
| `ResolvedParams` | The values sent to the plugin |
| `InputRow` | The CSV row (set by IAMENGINE) |
| `RequestId` | Depends on the plugin (for example a request awaiting approval) |
| `GroupMembership` | After a creation with groups: `Behavior`, `Resolved`, `Added`, `Pending` (awaiting approval), `Failed`, `Errors`, `RequestIds` |

Groups:

- The account stays `Created` whatever happens to its groups. Added groups are logged as information, pending ones as
  warnings, failed ones as errors.
- No group is added to an account that already exists, that failed, or under `-WhatIf` (the preview logs the groups it
  would add).
- No group is added to a `Staged`, `Deferred` or `Conflict` account: the `Complete` run adds the groups of the
  accounts it creates.
- `Set-CustomBackendUser` never adds groups: a profile that enables `GroupMember` gets a warning.
- A plugin without the `GroupMember` capability: the profile gets a warning and its groups are skipped.

---

## 10. Logging

Logging is configured once, in the top-level `Logging` section, for every profile and every cmdlet:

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

| Property | Values | Default |
|---|---|---|
| `Enabled` | `true` / `false`. Without the section, nothing is logged. | - |
| `MinimumLevel` | `Information`, `Warning`, `Error`: lower levels are dropped | `Information` |
| `Mode` | `File` or `EventLog` | `File` |
| `File.Path` | Folder of the log; `%VAR%` variables are expanded | `%USERPROFILE%\Documents\Logs` |
| `File.FileName` | File name; `{yyyyMMdd}` becomes the date | `IAMENGINE-{yyyyMMdd}.log` |
| `EventLog.LogName` | Windows event log | `Application` |
| `EventLog.Source` | Event source, registered on first use if missing (needs admin rights once) | `IAMENGINE` |
| `EventLog.EventIdInformation` / `EventIdWarning` / `EventIdError` | Event ID per level | `1000` / `2000` / `3000` |

- If the event log cannot be written (for example the source cannot be registered), the entry goes to the file
  instead. If the file cannot be written either, a single warning is shown. **Logging never stops a run.**
- Runs under `-WhatIf` are logged too: the log of a preview is written, not previewed.
- Passwords and resolved values are never logged.

What is logged:

| Level | Examples |
|---|---|
| Information | Run started and completed (with counts), account created/updated, group added/removed, `-WhatIf` simulation |
| Warning | Account already exists / not found, role not found in the configuration, group membership pending |
| Error | Configuration or CSV cannot be read, value rule failure, AD or plugin failure, group failure |

A run gives lines like these:

```
2026-11-24 23:36:59 [Information] New-CustomBackendUser started: backend='JsonFile' (IAMENGINE.JsonFile 0.1.0), config='.\config.json' (2 profile(s)), csv='.\users.csv' (2 user(s)).
2026-11-24 23:36:59 [Information] Created JsonFile account 'jean.dupont' (Role: Default, request J-jean.dupont).
2026-11-24 23:36:59 [Information] Added JsonFile account 'jean.dupont' to groups: ALL-STAFF, TEAM-INFORMATIQUE (Role: Default).
2026-11-24 23:36:59 [Information] New-CustomBackendUser completed (backend 'JsonFile'): Created=3, AlreadyExists=0, Failed=0, WhatIf=0.
```

---

## 11. Passwords

`New-CustomADUser` gives each new account a random password, generated with
`System.Security.Cryptography.RandomNumberGenerator`. Its length comes from a target strength (entropy):

```
length = ceil(EntropyBits / log2(69))      69 characters: upper, lower, digits, specials (~6.11 bits each)
```

| `EntropyBits` | Length | Use |
|---|---|---|
| 80 | 14 | Minimum acceptable |
| 128 | 21 | Standard (default) |
| 256 | 42 | Privileged accounts |

- Set it per profile with `PasswordPolicy.EntropyBits` (40-512), so admin profiles can get longer passwords; or for a
  whole run with `-PasswordEntropyBits`, which wins over the configuration.
- Every password holds at least one uppercase letter, one lowercase letter, one digit and one special character, so it
  meets the AD complexity rules.
- Look-alike characters (`I`, `l`, `O`, `0`, `1`) are left out.

---

## 12. Recipes

**Preview, check, then run.**

```powershell
$preview = New-CustomADUser -ConfigPath .\config.json -CsvPath .\users.csv -WhatIf -InformationAction SilentlyContinue
$preview | Group-Object Status | Select-Object Name, Count      # WhatIf / AlreadyExists / Failed
$preview | Where-Object Status -eq 'Failed' | Select-Object Role, SamAccountName, Error
# fix the CSV or the configuration, then run without -WhatIf
```

**See the resolved values of one person.**

```powershell
$r = New-CustomADUser -ConfigPath .\config.json -CsvPath .\users.csv -WhatIf -InformationAction SilentlyContinue
$r | Where-Object { $_.InputRow.Nom -eq 'Dupont' } | ForEach-Object { $_.ResolvedParams }
```

**Process only part of the CSV.** Filter it into a temporary file:

```powershell
Import-Csv .\users.csv -Delimiter ';' -Encoding UTF8 |
    Where-Object NomEquipe -eq 'Informatique' |
    Export-Csv .\users-it.csv -Delimiter ';' -NoTypeInformation -Encoding UTF8
New-CustomADUser -ConfigPath .\config.json -CsvPath .\users-it.csv -WhatIf
```

**Give admins a second account.** Add an `Admin0` profile with its own login template (`a0-{Prenom}.{Nom}`), OU,
groups and `PasswordPolicy.EntropyBits: 256`, and write `Default,Admin0` in the `Roles` column of the people concerned.

**Stop at the first failure** (for example the first run of a new configuration):

```powershell
New-CustomADUser -ConfigPath .\config.json -CsvPath .\users.csv -ErrorAction Stop
```

**Keep a run going and collect the errors.**

```powershell
$results = New-CustomADUser -ConfigPath .\config.json -CsvPath .\users.csv -ErrorAction SilentlyContinue -ErrorVariable runErrors
$runErrors | ForEach-Object { $_.FullyQualifiedErrorId + ' - ' + $_.Exception.Message }
```

---

## 13. Write a backend plugin

A plugin connects IAMENGINE to a new backend **without changing IAMENGINE**. You write a small PowerShell module that
exports a fixed set of functions, **the plugin contract**; IAMENGINE does everything else.

| IAMENGINE does | The plugin does |
|---|---|
| Reads the CSV, the roles and the profiles | Checks its own settings and profile blocks |
| Resolves every value rule | Connects to the backend, and disconnects |
| Passes `-WhatIf`, `-Confirm`, `-ErrorAction` | Creates / updates one account from its resolved values |
| Resolves group names | Adds an account to groups |
| Logs, counts, returns the results | Returns one result per account, with a status |

This section builds a complete plugin, `IAMENGINE.JsonFile`, step by step. Its "backend" is a JSON file, so you can
run it anywhere; a real plugin calls an API at the same places. The code below was run on Windows PowerShell 5.1 and
PowerShell 7 against IAMENGINE, and PSScriptAnalyzer reports nothing on it with its default rules at every severity
(the rule set of the IAMENGINE CI pipeline).

### 13.1 The contract (version 1.x)

| Function | Called | Receives | Must |
|---|---|---|---|
| `Get-IAMBackendInfo` | When the plugin is loaded | - | Return `Name`, `ContractVersion` (major `1`; `1.1` with `PrepareAccount`, `1.2` with `Identity`) and `Capabilities` |
| `Test-IAMBackendConfiguration` | Once, before connecting | `-BackendConfiguration`: the `Backends.<Backend>` block. `-ProfileConfiguration`: role -> that profile's backend block | Throw to refuse the configuration, with a message that says what to fix |
| `Get-IAMBackendIdentity` | Per account, before connecting, by every run, also under `-WhatIf` (capability `Identity`, contract 1.2, optional) | `-Account`, `-Role`, `-ErrorAction SilentlyContinue` | Return the account's `Identity` and the person's HR `Key` (or `$null`) without reading or writing the backend; no connection is needed. For a row it cannot handle, write an error and return nothing: the account call reports it |
| `Connect-IAMBackend` | Once | `-BackendConfiguration` | Connect. Throw to stop the run. May return an object (shown with `-Verbose`) |
| `New-IAMBackendAccount` | Per account, by `New-CustomBackendUser` (capability `NewAccount`) | `-Account`: resolved values (hashtable). `-Role`. `-WhatIf`, and `-Confirm` / `-ErrorAction` when given. With `-Stage Complete`: the switch `-Prepared` (contract 1.1) | Return **one** result. With `-Prepared`, never write the prerequisites again |
| `Initialize-IAMBackendAccount` | Per account, by `New-CustomBackendUser -Stage Prepare` (capability `PrepareAccount`, contract 1.1, optional) | Same as `New-IAMBackendAccount` | Load what the account needs before it can be created; return **one** result: `Staged`, `AlreadyExists`, `Conflict`, `Failed` or `WhatIf` |
| `Set-IAMBackendAccount` | Per account, by `Set-CustomBackendUser` (capability `SetAccount`) | Same as `New-IAMBackendAccount` | Return **one** result |
| `Add-IAMBackendGroupMember` | Per created account with groups (capability `GroupMember`) | `-Account`, `-Role`, `-Identity` (the result's `Identity`), `-Group` (resolved names), `-WhatIf`, and `-Confirm` / `-ErrorAction` when given | Return one `GroupMembership` object |
| `Disconnect-IAMBackend` | At the end, also after an error | - | Release the connection. Should not throw |

Capabilities: export only the functions you implement, and list them in `Capabilities`. A plugin that only creates
accounts reports `NewAccount` and exports `New-IAMBackendAccount`; `Set-CustomBackendUser` then refuses it with a
clear message.

Statuses that are not failures (contract 1.1): `Deferred` (the account cannot be created **yet**; write a warning, not
an error record, and put the reason in `Error`), `Conflict` (the identity already belongs to someone else; write an
error record) and `Staged` (from `Initialize-IAMBackendAccount`). IAMENGINE counts each apart and adds no group to
them; a contract 1.0 IAMENGINE counted them as `Failed`. A plugin that reports `PrepareAccount` must export
`Initialize-IAMBackendAccount` and give `New-IAMBackendAccount` a `-Prepared` switch, or IAMENGINE refuses the
`Prepare` and `Complete` stages.

Call sequence of `New-CustomBackendUser`:

```
Get-IAMBackendInfo
Test-IAMBackendConfiguration -BackendConfiguration $backends.JsonFile -ProfileConfiguration @{ Default = ...; Admin0 = ... }
Get-IAMBackendIdentity       -Account @{ UserName = 'jean.dupont'; ... } -Role Default   (one per account, capability Identity)
...
Connect-IAMBackend           -BackendConfiguration $backends.JsonFile
  New-IAMBackendAccount      -Account @{ UserName = 'jean.dupont'; ... } -Role Default -WhatIf:$false
    Add-IAMBackendGroupMember -Account ... -Role Default -Identity jean.dupont -Group 'ALL-STAFF','TEAM-INFORMATIQUE'
  New-IAMBackendAccount      -Account @{ UserName = 'adm-jdupont'; ... } -Role Admin0 -WhatIf:$false
  ...
Disconnect-IAMBackend
```

### 13.2 Create the module

```
IAMENGINE.JsonFile\
  IAMENGINE.JsonFile.psd1    manifest
  IAMENGINE.JsonFile.psm1    the contract
```

The manifest exports the contract functions. Every plugin exports **the same names**; IAMENGINE always calls them
through the plugin's module, so several plugins can be loaded at once.

```powershell
# IAMENGINE.JsonFile.psd1
@{
    RootModule        = 'IAMENGINE.JsonFile.psm1'
    ModuleVersion     = '0.1.0'
    GUID              = '3f6c1a52-9d47-4e0b-8a1f-6b2d7c9e4a10'   # generate your own: New-Guid
    Author            = 'Your name'
    Description       = 'Sample IAMENGINE backend plugin: keeps accounts in a JSON file.'
    PowerShellVersion = '5.1'
    FunctionsToExport = @(
        'Get-IAMBackendInfo'
        'Test-IAMBackendConfiguration'
        'Connect-IAMBackend'
        'Disconnect-IAMBackend'
        'New-IAMBackendAccount'
        'Set-IAMBackendAccount'
        'Add-IAMBackendGroupMember'
    )
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()
}
```

### 13.3 Module state and helpers

The connection lives in script-scope variables between `Connect-IAMBackend` and `Disconnect-IAMBackend`. Two helpers
(not exported) build the result object and refuse an account.

```powershell
# IAMENGINE.JsonFile.psm1
# Sample IAMENGINE backend plugin (contract 1.x): keeps accounts in a JSON file.
# The "backend" is a file so the sample runs anywhere; a real plugin calls its API instead.

$script:StorePath = $null   # set by Connect-IAMBackend
$script:Accounts  = $null   # UserName -> account record (case-insensitive keys)
$script:Dirty     = $false  # something to save at Disconnect-IAMBackend

# --- Helpers (not exported) -----------------------------------------------------------------

function Initialize-JsonFileResult {
    param([string]$Role, [string]$Identity, [System.Collections.IDictionary]$Account)
    [PSCustomObject]@{
        PSTypeName        = 'IAMENGINE.BackendResult'
        Backend           = 'JsonFile'
        Role              = $Role
        Identity          = $Identity
        GeneratedPassword = $null
        ResolvedParams    = $Account
        InputRow          = $null      # set by IAMENGINE
        Status            = $null
        RequestId         = $null
        Error             = $null
        GroupMembership   = $null      # set by IAMENGINE after Add-IAMBackendGroupMember
    }
}

function Write-JsonFileRefusal {
    # One account refused: a non-terminating error, and a result. The run goes on.
    param($Cmdlet, $Result, [string]$Status, [string]$Message, [string]$ErrorId,
          [System.Management.Automation.ErrorCategory]$Category)
    $Result.Status = $Status
    $Result.Error  = $Message
    $Cmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
            [System.InvalidOperationException]::new($Message), $ErrorId, $Category, $Result.Identity))
    $Result
}
```

### 13.4 Describe the plugin: `Get-IAMBackendInfo`

```powershell
function Get-IAMBackendInfo {
    <#
    .SYNOPSIS
        Describes the plugin: name, contract version and capabilities.
    #>
    [CmdletBinding()]
    param()
    [PSCustomObject]@{
        PSTypeName      = 'IAMENGINE.BackendInfo'
        Name            = 'JsonFile'
        ContractVersion = [version]'1.0'
        Capabilities    = [string[]]@('NewAccount', 'SetAccount', 'GroupMember')
    }
}
```

IAMENGINE refuses a plugin whose contract major version is not `1`, or that lacks the capability the cmdlet needs
(`BackendPluginRejected`).

### 13.5 Check the configuration: `Test-IAMBackendConfiguration`

Check everything you can **before** connecting, and throw with a message that says what to fix. The error reaches the
user as `BackendInvalidConfiguration`, and nothing is processed.

```powershell
function Test-IAMBackendConfiguration {
    <#
    .SYNOPSIS
        Checks the Backends.JsonFile block and every profile block; throws to refuse them.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [AllowNull()] [object]$BackendConfiguration,
        [Parameter(Mandatory)] [AllowNull()] [System.Collections.IDictionary]$ProfileConfiguration
    )
    if ($null -eq $BackendConfiguration -or [string]::IsNullOrWhiteSpace([string]$BackendConfiguration.StorePath)) {
        throw 'Backends.JsonFile.StorePath is required: the JSON file that holds the accounts.'
    }
    foreach ($role in $ProfileConfiguration.Keys) {
        $userName = $ProfileConfiguration[$role].Parameters.UserName
        if ($null -eq $userName -or $userName.Enabled -ne $true) {
            throw "Profile '$role': the parameter UserName must be enabled, it identifies the account."
        }
    }
}
```

- `$BackendConfiguration` is the `Backends.JsonFile` object parsed from the JSON: read your settings from it.
- `$ProfileConfiguration` maps each role (case-insensitive) to its `JsonFile` block, **with the rules, not resolved
  values**: check the structure (required parameters, accepted `GroupMember.Behavior`...), not the data.

### 13.6 Connect and disconnect

```powershell
function Connect-IAMBackend {
    <#
    .SYNOPSIS
        Loads the JSON store named in StorePath.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] [AllowNull()] [object]$BackendConfiguration)
    $script:StorePath = [Environment]::ExpandEnvironmentVariables([string]$BackendConfiguration.StorePath)
    $script:Accounts  = @{}
    $script:Dirty     = $false
    if (Test-Path -LiteralPath $script:StorePath) {
        $stored = Get-Content -LiteralPath $script:StorePath -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($record in @($stored)) { $script:Accounts[[string]$record.UserName] = $record }
    }
    # Optional: IAMENGINE writes what is returned here to the verbose stream.
    [PSCustomObject]@{ Backend = 'JsonFile'; StorePath = $script:StorePath; Accounts = $script:Accounts.Count }
}

function Disconnect-IAMBackend {
    <#
    .SYNOPSIS
        Saves the store if something changed, and releases it.
    #>
    [CmdletBinding()]
    param()
    if ($script:Dirty) {
        $folder = Split-Path -Parent $script:StorePath
        if ($folder -and -not (Test-Path -LiteralPath $folder)) { $null = New-Item -ItemType Directory -Path $folder }
        ConvertTo-Json -InputObject @($script:Accounts.Values) -Depth 5 |
            Set-Content -LiteralPath $script:StorePath -Encoding UTF8
    }
    $script:Accounts = $null
    $script:Dirty    = $false
}
```

- `Connect-IAMBackend` is called once per run. This is the place for authentication, token requests, or a prompt (a
  smart-card PIN). A connection error that you throw stops the run before any account.
- `Disconnect-IAMBackend` is called at the end of the run and **also after an error that stops it**. It is called with
  `-ErrorAction Continue`, so it must be an advanced function (`[CmdletBinding()]`). Make it safe to call when the
  connection failed half-way.

### 13.7 Create an account: `New-IAMBackendAccount`

```powershell
function New-IAMBackendAccount {
    <#
    .SYNOPSIS
        Creates one account in the store and returns its result.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory)] [System.Collections.IDictionary]$Account,
        [Parameter(Mandatory)] [string]$Role
    )
    $userName = [string]$Account['UserName']
    $result = Initialize-JsonFileResult -Role $Role -Identity $userName -Account $Account

    if ([string]::IsNullOrWhiteSpace($userName)) {
        return Write-JsonFileRefusal -Cmdlet $PSCmdlet -Result $result -Status 'Failed' `
            -Message 'UserName resolved to an empty value.' -ErrorId 'JsonFileNoUserName' -Category InvalidData
    }
    if ($script:Accounts.ContainsKey($userName)) {
        return Write-JsonFileRefusal -Cmdlet $PSCmdlet -Result $result -Status 'AlreadyExists' `
            -Message "Account '$userName' already exists." -ErrorId 'JsonFileAccountExists' -Category ResourceExists
    }
    if (-not $PSCmdlet.ShouldProcess($userName, 'Create the account')) {
        $result.Status = 'WhatIf'      # a preview reads and checks, and writes nothing
        return $result
    }

    $record = [ordered]@{ Role = $Role; Groups = @() }
    foreach ($key in $Account.Keys) { $record[$key] = $Account[$key] }
    $script:Accounts[$userName] = [PSCustomObject]$record
    $script:Dirty = $true

    $result.Status    = 'Created'
    $result.RequestId = 'J-{0}' -f $userName
    $result
}
```

The rules every account function follows:

- **`SupportsShouldProcess` is required**: IAMENGINE always passes `-WhatIf`. Do the checks a preview can do (does the
  account exist? are the values valid?), then call `$PSCmdlet.ShouldProcess(...)` **before writing anything**, and
  return `Status = 'WhatIf'` when it answers no.
- **Always return exactly one result**, whatever the outcome. Returning nothing is counted as a failure
  (`BackendNoResult`).
- **Refuse one account** with `$PSCmdlet.WriteError(...)` **and** a result whose `Status` is `AlreadyExists`,
  `NotFound` or `Failed` and whose `Error` says why. The run goes on with the next account.
- **Stop the whole run** (expired credentials, backend down) with `$PSCmdlet.ThrowTerminatingError(...)` or `throw`.
  IAMENGINE logs it, disconnects, and rethrows it to the user.
- `$Account` holds only the **enabled** parameters with a **non-empty** value, under the names of the configuration.
  Do not expect a key to be there: check it.
- Return the password, if you generate one, as a `SecureString` in `GeneratedPassword`. **Never** write a password or
  a secret to the output, the verbose stream or a log: IAMENGINE logs only `Identity`, `Status`, `RequestId` and
  `Error`.
- Preference variables (`$WhatIfPreference`, `$ErrorActionPreference`) of the caller do not reach your module: rely
  on the parameters IAMENGINE passes.

### 13.8 Update an account: `Set-IAMBackendAccount`

Same parameters and rules; the statuses are `Updated`, `NotFound`, `Failed`, `WhatIf`.

```powershell
function Set-IAMBackendAccount {
    <#
    .SYNOPSIS
        Updates one existing account in the store and returns its result.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory)] [System.Collections.IDictionary]$Account,
        [Parameter(Mandatory)] [string]$Role
    )
    $userName = [string]$Account['UserName']
    $result = Initialize-JsonFileResult -Role $Role -Identity $userName -Account $Account

    if (-not $script:Accounts.ContainsKey($userName)) {
        return Write-JsonFileRefusal -Cmdlet $PSCmdlet -Result $result -Status 'NotFound' `
            -Message "Account '$userName' does not exist." -ErrorId 'JsonFileAccountNotFound' -Category ObjectNotFound
    }
    if (-not $PSCmdlet.ShouldProcess($userName, 'Update the account')) {
        $result.Status = 'WhatIf'
        return $result
    }

    $record = $script:Accounts[$userName]
    foreach ($key in $Account.Keys) {
        if ($record.PSObject.Properties[$key]) { $record.$key = $Account[$key] }
        else { $record | Add-Member -NotePropertyName $key -NotePropertyValue $Account[$key] }
    }
    $script:Dirty = $true

    $result.Status = 'Updated'
    $result
}
```

What an update sends, and in which order, is your decision: document it for the users of the plugin.

### 13.9 Add groups: `Add-IAMBackendGroupMember`

Called only after a `Created` result, with the group names already resolved. `-Identity` is the `Identity` of your
result.

```powershell
function Add-IAMBackendGroupMember {
    <#
    .SYNOPSIS
        Adds a created account to groups and returns the GroupMembership object.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Account', Justification = 'Contract parameter; this backend does not need it.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Role', Justification = 'Contract parameter; this backend does not need it.')]
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory)] [AllowNull()] [System.Collections.IDictionary]$Account,
        [Parameter(Mandatory)] [string]$Role,
        [Parameter(Mandatory)] [string]$Identity,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [string[]]$Group
    )
    $record = $script:Accounts[$Identity]
    $added  = [System.Collections.Generic.List[string]]::new()
    foreach ($name in $Group) {
        if (-not $PSCmdlet.ShouldProcess($name, "Add member $Identity")) { continue }
        if (@($record.Groups) -notcontains $name) { $record.Groups = @(@($record.Groups) + $name) }
        $added.Add($name)
    }
    $script:Dirty = $true

    [PSCustomObject]@{
        PSTypeName = 'IAMENGINE.BackendGroupMembership'
        Behavior   = 'add'
        Resolved   = [string[]]$Group
        Added      = [string[]]$added.ToArray()
        Pending    = [string[]]@()
        Failed     = [string[]]@()
        Errors     = [string[]]@()
        RequestIds = @{}
    }
}

Export-ModuleMember -Function 'Get-IAMBackendInfo', 'Test-IAMBackendConfiguration', 'Connect-IAMBackend',
    'Disconnect-IAMBackend', 'New-IAMBackendAccount', 'Set-IAMBackendAccount', 'Add-IAMBackendGroupMember'
```

- Sort each group into `Added`, `Pending` (the backend asks for an approval: put the request ids in `RequestIds`,
  keyed by group) or `Failed` (with a message in `Errors`, and a `WriteError`).
- A group that fails does not fail the account. Throw only to stop the whole run.

### 13.10 Stop namesakes: `Get-IAMBackendIdentity` (optional, contract 1.2)

Without it, IAMENGINE warns at every run that it cannot check for namesakes (section 2). The function tells
IAMENGINE, before it connects, which identity each account will have and which HR key the person has. It must give
the same identity as your account functions, and read and write nothing:

```powershell
function Get-IAMBackendIdentity {
    <#
    .SYNOPSIS
        Returns the identity an account will have and the person's HR key, without touching the store.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Role', Justification = 'Contract parameter: the identity does not depend on the role.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [System.Collections.IDictionary]$Account,
        [Parameter()] [AllowEmptyString()] [string]$Role
    )
    $userName = [string]$Account['UserName']
    if ([string]::IsNullOrWhiteSpace($userName)) {
        $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
                [System.InvalidOperationException]::new('UserName resolved to an empty value.'), 'JsonFileNoUserName',
                [System.Management.Automation.ErrorCategory]::InvalidData, $null))
        return
    }
    [PSCustomObject]@{
        PSTypeName = 'IAMENGINE.BackendIdentity'
        Identity   = $userName
        Key        = [string]$Account['EmployeeId']   # empty when the profile has no EmployeeId: every repeat then stops
    }
}
```

Then report contract `1.2` and the capability in `Get-IAMBackendInfo` (`ContractVersion = [version]'1.2'`, `Identity` in
`Capabilities`), and export the function in the manifest. To give the sample an HR key, add an `EmployeeId` parameter to
the profiles (for example a `Field` rule on an HR column); without it, any identity that appears on two CSV lines stops
both lines.

### 13.11 Try it

Put the module folder in a folder of `$env:PSModulePath`. Use the configuration of section 9, plus an `Admin0`
profile (`"Admin0": { "JsonFile": { "Parameters": { "UserName": <Template "adm-{Prenom:1}{Nom}">, "DisplayName": ... } } }`),
with this CSV:

```csv
Nom;Prenom;NomEquipe;StatutRH;Roles
Dupont;Jean;Informatique;Actif;Default,Admin0
Martin;Marie;Ressources Humaines;Inactif;
```

```powershell
New-CustomBackendUser -ConfigPath .\config-jsonfile.json -CsvPath .\users.csv -WhatIf
# What if: Performing the operation "Create the account" on target "jean.dupont".
# ...
# Role    Identity     Status
# Default jean.dupont  WhatIf
# Admin0  adm-jdupont  WhatIf
# Default marie.martin WhatIf

New-CustomBackendUser -ConfigPath .\config-jsonfile.json -CsvPath .\users.csv
# Role    Identity     Status  RequestId
# Default jean.dupont  Created J-jean.dupont
# Admin0  adm-jdupont  Created J-adm-jdupont
# Default marie.martin Created J-marie.martin

New-CustomBackendUser -ConfigPath .\config-jsonfile.json -CsvPath .\users.csv    # again
# Default jean.dupont  AlreadyExists   (plus one non-terminating error JsonFileAccountExists per account)

Set-CustomBackendUser -ConfigPath .\config-jsonfile.json -CsvPath .\users.csv
# Default jean.dupont  Updated ...
```

A configuration without `StorePath` is refused before anything happens:

```
BackendInvalidConfiguration,New-CustomBackendUser: Backend 'JsonFile' configuration in '.\bad.json':
Backends.JsonFile.StorePath is required: the JSON file that holds the accounts.
```

### 13.12 Test the plugin

Test the plugin with Pester, through IAMENGINE, the way the IAMENGINE suite tests its fake plugin
(`Tests\Stubs\Modules\IAMENGINE.FakeBackend`, a good second example of the contract):

```powershell
BeforeAll {
    $script:SavedModulePath = $env:PSModulePath
    $env:PSModulePath = "$PSScriptRoot\..\..;$env:PSModulePath"      # the folder that holds IAMENGINE.JsonFile
    Import-Module "$PSScriptRoot\..\..\..\IAMENGINE\IAMENGINE.psd1" -Force
    $script:Csv = Join-Path $TestDrive 'users.csv'
    "Nom;Prenom;NomEquipe;StatutRH`nDupont;Jean;Informatique;Actif" | Set-Content $script:Csv -Encoding UTF8
    # write a configuration whose StorePath is under $TestDrive into $script:Config ...
}
AfterAll { $env:PSModulePath = $script:SavedModulePath }

Describe 'IAMENGINE.JsonFile' {
    It 'Creates an account' {
        $r = New-CustomBackendUser -ConfigPath $script:Config -CsvPath $script:Csv
        $r.Status | Should -Be 'Created'
    }
    It 'Refuses a duplicate and goes on' {
        $r = New-CustomBackendUser -ConfigPath $script:Config -CsvPath $script:Csv -ErrorAction SilentlyContinue
        $r.Status | Should -Be 'AlreadyExists'
    }
    It 'Writes nothing under -WhatIf' { ... }
}
```

Cover at least: each status of each function, `-WhatIf` (nothing written), a refused configuration, a connection
failure (the run stops, `Disconnect-IAMBackend` still runs), and on 5.1 as well as 7 if your users run both. Run
PSScriptAnalyzer on the plugin too, with its default rules (`Invoke-ScriptAnalyzer -Path .\IAMENGINE.JsonFile -Recurse`):
`-Settings PSGallery` checks only about 20 rules and misses, for example, missing help and unused parameters.

### 13.13 Checklist before you ship

- [ ] The module is named `IAMENGINE.<Backend>` and exports only the contract functions it implements.
- [ ] `Capabilities` lists exactly those functions; `ContractVersion` is `1.x`.
- [ ] With `Get-IAMBackendIdentity` (contract 1.2): the same identity as the account functions, no read, no write, no connection needed.
- [ ] Every contract function is an advanced function; the account and group functions have `SupportsShouldProcess`.
- [ ] Nothing is written before `ShouldProcess`; a preview returns `WhatIf`.
- [ ] Every account call returns one result; refusals use `WriteError` + a status; only run-wide problems throw.
- [ ] No password, token or secret in the output, the logs or the error messages.
- [ ] Every exported function has comment-based help, and `Invoke-ScriptAnalyzer -Recurse` (default rules) reports
      nothing. A contract parameter the plugin does not use gets a `PSReviewUnusedParameter` suppression with a
      justification, as in `Add-IAMBackendGroupMember` above.
- [ ] `Disconnect-IAMBackend` works after a failed or partial connection.
- [ ] The plugin's README lists its `Backends` settings, its parameter names, its `GroupMember.Behavior` values, what an
      update sends, and its prerequisites.
- [ ] Source files are ASCII (or UTF-8 with BOM) if the plugin must run on Windows PowerShell 5.1.
- [ ] The version is bumped; users can require it with `MinimumVersion`.

Distribute it like any module: copy the folder to `$env:PSModulePath`, or publish it to your internal PowerShell
repository (`Publish-Module -Path .\IAMENGINE.JsonFile -Repository <YourRepository>`) and install it with
`Install-Module`.

---

## 14. Troubleshooting

Each error has an ID: `$Error[0].FullyQualifiedErrorId` gives it, for example
`BackendNotDefined,New-CustomBackendUser`.

| Error ID | Cmdlets | Meaning | Run |
|---|---|---|---|
| `InvalidConfig` | all | The configuration file is not valid JSON | Stops |
| `MissingConfigSection` | all | No profile has a block for the backend (`ActiveDirectory`, or the plugin's) | Stops |
| `CsvReadError` | all | The CSV file cannot be read | Stops |
| `RoleNotFoundInConfig` | all | A role of the `Roles` column has no profile for this backend | That role of the row is skipped |
| `ValueRuleResolutionFailed` | all | A value rule failed (missing `Field` property, unknown transform, `MaxLength` with `Error`...) | Account skipped |
| `IdentityCollision` | all | Two CSV lines give the same identity with different or missing HR keys (namesakes, section 2) | Both skipped, counted as `Failed` |
| `ADUserAlreadyExists` | `New-CustomADUser` | An account with this `SamAccountName` exists | Goes on |
| `ADUserNotFound` | `Set-CustomADUser` | No account with this `SamAccountName` | Goes on |
| `ADGroupMemberAddFailed` / `ADGroupMemberRemoveFailed` | AD cmdlets | A group could not be added / removed | Goes on, account stays `Created` / `Updated` |
| `BackendNotDefined` | plugin cmdlets | No `Backends` section, unknown `-Backend`, or several backends and no `-Backend` | Stops |
| `BackendPluginRejected` | plugin cmdlets | The plugin cannot be loaded, is not a plugin, has another contract version, or lacks a capability | Stops |
| `BackendInvalidConfiguration` | plugin cmdlets | The plugin refused the configuration (its message says why) | Stops |
| `BackendNoResult` | plugin cmdlets | The plugin returned no result for an account | Account counted as failed |
| the plugin's own IDs | plugin cmdlets | Per-account refusals (go on) or run-wide errors such as authentication (stop, after disconnecting) | Depends |

Common problems:

| Symptom | Fix |
|---|---|
| Accents appear as `Ã©` in the results | Save the CSV as UTF-8 |
| `Role 'Admin1' is not defined` | Add the profile, or fix the `Roles` column (names are case-insensitive, no spaces needed) |
| A value is empty for every row, or every row fails | A rule names a column that is not in the CSV (a missing column gives an empty value, not an error), or the delimiter is wrong so the whole line is one column: check the header and `-CsvDelimiter` |
| `IdentityCollision` on two different people | They are namesakes: give one of them another identity (CSV or rule). Same person on two lines: give both the same HR key, or remove the duplicate line |
| `does not provide the Identity capability` warning | The plugin predates contract 1.2: no namesake check for that backend; upgrade the plugin |
| A parameter is never sent | It is `"Enabled": false`, or its value is empty for that row |
| `BackendPluginRejected: Cannot load the plugin module` | Install the plugin in a folder of `$env:PSModulePath`, or import it first; check `MinimumVersion` |
| `BackendPluginRejected: ... does not provide the 'SetAccount' capability` | The plugin version cannot update accounts: upgrade it |
| No log file | `Logging.Enabled` is `false` or the section is missing; check `File.Path` and the rights on it |
| Event log entries go to the file instead | The event source is not registered: run once as administrator, or register it with `New-EventLog` (Windows PowerShell 5.1) |

`-Verbose` shows every step of a run: profiles, resolved values, the plugin's connection.

---

## 15. Known limits

- `FieldConstraints` is applied by the AD cmdlets only; plugin runs ignore it. Use `MaxLength` transforms in plugin
  profiles.
- `Set-CustomADUser` does not rename (`Name`) or move (`Path`) accounts, and never changes passwords.
- `Set-CustomBackendUser` does not handle groups; `New-CustomBackendUser` only adds groups to accounts it creates.
- Entra ID and REST backends are planned as plugins or native cmdlets; see the [README](README.md).

BeforeAll {
    . "$PSScriptRoot\..\..\Private\Write-IAMFileLogEntry.ps1"
}

Describe 'Write-IAMFileLogEntry' {

    Context 'Explicit File config' {
        It 'Creates the target folder if it does not exist and returns $true' {
            $folder = Join-Path $TestDrive 'NewLogsFolder'
            $cfg = [PSCustomObject]@{ Path = $folder; FileName = 'test.log' }
            Write-IAMFileLogEntry -Line 'hello' -FileConfig $cfg | Should -BeTrue
            Test-Path (Join-Path $folder 'test.log') | Should -BeTrue
        }

        It 'Appends successive lines to the same file' {
            $folder = Join-Path $TestDrive 'AppendFolder'
            $cfg = [PSCustomObject]@{ Path = $folder; FileName = 'test.log' }
            Write-IAMFileLogEntry -Line 'line1' -FileConfig $cfg | Out-Null
            Write-IAMFileLogEntry -Line 'line2' -FileConfig $cfg | Out-Null
            $content = @(Get-Content (Join-Path $folder 'test.log'))
            $content.Count | Should -Be 2
            $content[0] | Should -Be 'line1'
            $content[1] | Should -Be 'line2'
        }

        It 'Expands environment variables in Path' {
            $env:IAMENGINE_TEST_LOGROOT = $TestDrive
            try {
                $cfg = [PSCustomObject]@{ Path = '%IAMENGINE_TEST_LOGROOT%\EnvFolder'; FileName = 'test.log' }
                Write-IAMFileLogEntry -Line 'hello' -FileConfig $cfg | Should -BeTrue
                Test-Path (Join-Path $TestDrive 'EnvFolder\test.log') | Should -BeTrue
            } finally {
                Remove-Item Env:IAMENGINE_TEST_LOGROOT -ErrorAction SilentlyContinue
            }
        }

        It 'Substitutes {yyyyMMdd} in the filename with the current date' {
            $folder = Join-Path $TestDrive 'DateFolder'
            $cfg = [PSCustomObject]@{ Path = $folder; FileName = 'log-{yyyyMMdd}.log' }
            Write-IAMFileLogEntry -Line 'hello' -FileConfig $cfg | Should -BeTrue
            $expected = "log-$(Get-Date -Format 'yyyyMMdd').log"
            Test-Path (Join-Path $folder $expected) | Should -BeTrue
        }
    }

    Context 'Default path resolution (FileConfig absent)' {
        BeforeEach {
            $script:OriginalUserProfile = $env:USERPROFILE
            $env:USERPROFILE = $TestDrive
        }
        AfterEach {
            $env:USERPROFILE = $script:OriginalUserProfile
        }

        It 'Falls back to USERPROFILE\Documents\Logs and the default filename pattern' {
            Write-IAMFileLogEntry -Line 'hello' -FileConfig $null | Should -BeTrue
            $expected = Join-Path $TestDrive "Documents\Logs\IAMENGINE-$(Get-Date -Format 'yyyyMMdd').log"
            Test-Path $expected | Should -BeTrue
        }
    }

    Context 'Under -WhatIf (a cmdlet called with -WhatIf sets $WhatIfPreference for its callees)' {
        It 'Still creates the folder and writes the line: the log is not a change to preview' {
            $WhatIfPreference = $true
            $folder = Join-Path $TestDrive 'WhatIfFolder'
            $cfg = [PSCustomObject]@{ Path = $folder; FileName = 'test.log' }

            Write-IAMFileLogEntry -Line 'previewed' -FileConfig $cfg | Should -BeTrue

            Test-Path (Join-Path $folder 'test.log') | Should -BeTrue
            @(Get-Content (Join-Path $folder 'test.log')) | Should -Be @('previewed')
        }
    }

    Context 'Failure handling' {
        It 'Returns $false instead of throwing when the target cannot be written' {
            Mock Add-Content { throw 'Simulated I/O failure' }
            $folder = Join-Path $TestDrive 'FailFolder'
            $cfg = [PSCustomObject]@{ Path = $folder; FileName = 'test.log' }
            { Write-IAMFileLogEntry -Line 'hello' -FileConfig $cfg } | Should -Not -Throw
            Write-IAMFileLogEntry -Line 'hello' -FileConfig $cfg | Should -BeFalse
        }
    }
}

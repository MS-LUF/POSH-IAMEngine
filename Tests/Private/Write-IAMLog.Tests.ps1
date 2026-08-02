BeforeAll {
    . "$PSScriptRoot\..\..\Private\Write-IAMFileLogEntry.ps1"
    . "$PSScriptRoot\..\..\Private\Write-IAMEventLogEntry.ps1"
    . "$PSScriptRoot\..\..\Private\Write-IAMLog.ps1"
}

Describe 'Write-IAMLog' {

    BeforeEach {
        Mock Write-IAMFileLogEntry { $true }
        Mock Write-IAMEventLogEntry { $true }
    }

    Context 'Logging disabled or absent' {
        It 'Does nothing when LogConfig is $null' {
            Write-IAMLog -Level Information -Message 'test' -LogConfig $null
            Should -Invoke Write-IAMFileLogEntry -Times 0
            Should -Invoke Write-IAMEventLogEntry -Times 0
        }

        It 'Does nothing when Logging.Enabled is $false' {
            $cfg = [PSCustomObject]@{ Enabled = $false }
            Write-IAMLog -Level Error -Message 'test' -LogConfig $cfg
            Should -Invoke Write-IAMFileLogEntry -Times 0
        }
    }

    Context 'MinimumLevel filtering' {
        It 'Skips a level below MinimumLevel' {
            $cfg = [PSCustomObject]@{ Enabled = $true; MinimumLevel = 'Warning' }
            Write-IAMLog -Level Information -Message 'test' -LogConfig $cfg
            Should -Invoke Write-IAMFileLogEntry -Times 0
        }

        It 'Writes a level at or above MinimumLevel' {
            $cfg = [PSCustomObject]@{ Enabled = $true; MinimumLevel = 'Warning' }
            Write-IAMLog -Level Error -Message 'test' -LogConfig $cfg
            Should -Invoke Write-IAMFileLogEntry -Times 1
        }

        It 'Defaults to Information when MinimumLevel is absent' {
            $cfg = [PSCustomObject]@{ Enabled = $true }
            Write-IAMLog -Level Information -Message 'test' -LogConfig $cfg
            Should -Invoke Write-IAMFileLogEntry -Times 1
        }

        It 'Defaults to Information when MinimumLevel is an unrecognized value' {
            $cfg = [PSCustomObject]@{ Enabled = $true; MinimumLevel = 'Bogus' }
            Write-IAMLog -Level Information -Message 'test' -LogConfig $cfg
            Should -Invoke Write-IAMFileLogEntry -Times 1
        }
    }

    Context 'Mode dispatch' {
        It 'Uses file logging by default (Mode absent)' {
            $cfg = [PSCustomObject]@{ Enabled = $true }
            Write-IAMLog -Level Information -Message 'test' -LogConfig $cfg
            Should -Invoke Write-IAMFileLogEntry -Times 1
            Should -Invoke Write-IAMEventLogEntry -Times 0
        }

        It 'Uses Event Log when Mode = EventLog and does not fall back to file on success' {
            $cfg = [PSCustomObject]@{ Enabled = $true; Mode = 'EventLog' }
            Write-IAMLog -Level Information -Message 'test' -LogConfig $cfg
            Should -Invoke Write-IAMEventLogEntry -Times 1
            Should -Invoke Write-IAMFileLogEntry -Times 0
        }

        It 'Falls back to file logging when the Event Log write fails' {
            Mock Write-IAMEventLogEntry { $false }
            $cfg = [PSCustomObject]@{ Enabled = $true; Mode = 'EventLog' }
            Write-IAMLog -Level Error -Message 'test' -LogConfig $cfg
            Should -Invoke Write-IAMEventLogEntry -Times 1
            Should -Invoke Write-IAMFileLogEntry -Times 1 -ParameterFilter {
                $Line -like '*fell back to file*'
            }
        }
    }

    Context 'Message content' {
        It 'Passes a line containing the level tag and message text to the file writer' {
            $cfg = [PSCustomObject]@{ Enabled = $true }
            Write-IAMLog -Level Warning -Message 'Something happened' -LogConfig $cfg
            Should -Invoke Write-IAMFileLogEntry -Times 1 -ParameterFilter {
                $Line -match '\[Warning\]' -and $Line -match 'Something happened'
            }
        }

        It 'Forwards the EventLog config section to the event log writer' {
            $eventLogCfg = [PSCustomObject]@{ Source = 'CustomSource' }
            $cfg = [PSCustomObject]@{ Enabled = $true; Mode = 'EventLog'; EventLog = $eventLogCfg }
            Write-IAMLog -Level Error -Message 'test' -LogConfig $cfg
            Should -Invoke Write-IAMEventLogEntry -Times 1 -ParameterFilter {
                $EventLogConfig -eq $eventLogCfg
            }
        }
    }

    Context 'Both targets fail' {
        It 'Surfaces an Error-level failure via Write-Warning without throwing' {
            Mock Write-IAMFileLogEntry { $false }
            Mock Write-Warning {}
            $cfg = [PSCustomObject]@{ Enabled = $true }
            { Write-IAMLog -Level Error -Message 'boom' -LogConfig $cfg } | Should -Not -Throw
            Should -Invoke Write-Warning -Times 1
        }

        It 'Surfaces a non-Error failure via Write-Verbose without throwing' {
            Mock Write-IAMFileLogEntry { $false }
            Mock Write-Verbose {}
            $cfg = [PSCustomObject]@{ Enabled = $true }
            { Write-IAMLog -Level Information -Message 'boom' -LogConfig $cfg } | Should -Not -Throw
            Should -Invoke Write-Verbose -Times 1
        }
    }
}

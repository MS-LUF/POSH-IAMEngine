BeforeAll {
    . "$PSScriptRoot\..\..\Private\Test-IAMEventLogSourceExists.ps1"
    . "$PSScriptRoot\..\..\Private\Write-IAMEventLogEntry.ps1"
}

Describe 'Write-IAMEventLogEntry' {

    BeforeEach {
        Mock Test-IAMEventLogSourceExists { $true }
        Mock New-EventLog {}
        Mock Write-EventLog {}
    }

    Context 'Defaults' {
        It 'Uses LogName "Application" and Source "IAMENGINE" when not configured' {
            Write-IAMEventLogEntry -Level Information -Message 'hi' -EventLogConfig $null | Should -BeTrue
            Should -Invoke Write-EventLog -Times 1 -ParameterFilter {
                $LogName -eq 'Application' -and $Source -eq 'IAMENGINE'
            }
        }

        It 'Uses default event IDs 1000/2000/3000 for Information/Warning/Error' {
            Write-IAMEventLogEntry -Level Information -Message 'hi' -EventLogConfig $null | Out-Null
            Write-IAMEventLogEntry -Level Warning -Message 'hi' -EventLogConfig $null | Out-Null
            Write-IAMEventLogEntry -Level Error -Message 'hi' -EventLogConfig $null | Out-Null
            Should -Invoke Write-EventLog -Times 1 -ParameterFilter { $EventId -eq 1000 }
            Should -Invoke Write-EventLog -Times 1 -ParameterFilter { $EventId -eq 2000 }
            Should -Invoke Write-EventLog -Times 1 -ParameterFilter { $EventId -eq 3000 }
        }
    }

    Context 'Config-driven event IDs and target' {
        It 'Uses the per-level event IDs from EventLogConfig' {
            $cfg = [PSCustomObject]@{
                LogName            = 'Application'
                Source             = 'IAMENGINE'
                EventIdInformation = 1111
                EventIdWarning     = 2222
                EventIdError       = 3333
            }
            Write-IAMEventLogEntry -Level Warning -Message 'hi' -EventLogConfig $cfg | Out-Null
            Should -Invoke Write-EventLog -Times 1 -ParameterFilter { $EventId -eq 2222 -and $EntryType -eq 'Warning' }
        }

        It 'Uses a custom LogName and Source when configured' {
            $cfg = [PSCustomObject]@{ LogName = 'CustomLog'; Source = 'CustomSource' }
            Write-IAMEventLogEntry -Level Error -Message 'hi' -EventLogConfig $cfg | Out-Null
            Should -Invoke Write-EventLog -Times 1 -ParameterFilter {
                $LogName -eq 'CustomLog' -and $Source -eq 'CustomSource'
            }
        }
    }

    Context 'Event source registration' {
        It 'Registers the source via New-EventLog when it does not already exist' {
            Mock Test-IAMEventLogSourceExists { $false }
            Write-IAMEventLogEntry -Level Information -Message 'hi' -EventLogConfig $null | Out-Null
            Should -Invoke New-EventLog -Times 1
        }

        It 'Skips New-EventLog when the source already exists' {
            Write-IAMEventLogEntry -Level Information -Message 'hi' -EventLogConfig $null | Out-Null
            Should -Invoke New-EventLog -Times 0
        }
    }

    Context 'Failure handling' {
        It 'Returns $false instead of throwing when Write-EventLog fails' {
            Mock Write-EventLog { throw 'Simulated Event Log failure' }
            { Write-IAMEventLogEntry -Level Error -Message 'hi' -EventLogConfig $null } | Should -Not -Throw
            Write-IAMEventLogEntry -Level Error -Message 'hi' -EventLogConfig $null | Should -BeFalse
        }

        It 'Returns $false instead of throwing when source registration fails' {
            Mock Test-IAMEventLogSourceExists { $false }
            Mock New-EventLog { throw 'Access denied' }
            Write-IAMEventLogEntry -Level Error -Message 'hi' -EventLogConfig $null | Should -BeFalse
        }
    }
}

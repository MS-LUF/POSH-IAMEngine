BeforeAll {
    . "$PSScriptRoot\..\..\Private\Test-IAMEventLogSourceExists.ps1"
}

Describe 'Test-IAMEventLogSourceExists' {
    It 'Returns $false for a source name that is not registered' {
        Test-IAMEventLogSourceExists -Source 'IAMENGINE-Nonexistent-Source-Xyz123' | Should -BeFalse
    }

    It 'Returns a boolean value' {
        (Test-IAMEventLogSourceExists -Source 'IAMENGINE-Nonexistent-Source-Xyz123') | Should -BeOfType [bool]
    }
}

BeforeAll {
    . "$PSScriptRoot\..\..\Private\ConvertTo-IAMSecureString.ps1"
}

Describe 'ConvertTo-IAMSecureString' {

    It 'Returns a SecureString' {
        ConvertTo-IAMSecureString -PlainText 'Abc-123!' | Should -BeOfType ([System.Security.SecureString])
    }

    It 'Keeps every character of the password' {
        $secure = ConvertTo-IAMSecureString -PlainText 'Abc-123!'
        $secure.Length | Should -Be 8
        [System.Net.NetworkCredential]::new('', $secure).Password | Should -BeExactly 'Abc-123!'
    }

    It 'Refuses an empty password' {
        { ConvertTo-IAMSecureString -PlainText '' } | Should -Throw
    }
}

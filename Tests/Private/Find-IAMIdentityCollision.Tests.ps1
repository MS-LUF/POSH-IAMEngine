BeforeAll {
    . "$PSScriptRoot\..\..\Private\Find-IAMIdentityCollision.ps1"

    function script:Get-TestEntry {
        param([int]$Line, [string]$Identity, [AllowNull()] [string]$Key, [string]$Role = 'Default')
        [PSCustomObject]@{ Line = $Line; Role = $Role; Identity = $Identity; Key = $Key }
    }
}

Describe 'Find-IAMIdentityCollision' {

    It 'Returns an empty table for no entry' {
        $result = Find-IAMIdentityCollision -Entry @() -Label 'AD account'

        $result | Should -BeOfType [hashtable]
        $result.Count | Should -Be 0
    }

    It 'Reports both lines of one identity with different keys, keyed line|role' {
        $result = Find-IAMIdentityCollision -Label 'AD account' -Entry @(
            (Get-TestEntry -Line 2 -Identity 'jean.dupont' -Key 'K1')
            (Get-TestEntry -Line 3 -Identity 'anna.smith' -Key 'K2')
            (Get-TestEntry -Line 5 -Identity 'jean.dupont' -Key 'K3')
        )

        @($result.Keys | Sort-Object) | Should -Be @('2|Default', '5|Default')
        $result['2|Default'] | Should -Be ("AD account 'jean.dupont' (CSV line 2, Role: Default) is also the identity of CSV line 5 (Role: Default), " +
            'with a different or missing HR key: none of these rows is processed. Check for namesakes.')
    }

    It 'Compares identities without regard to case' {
        $result = Find-IAMIdentityCollision -Label 'X' -Entry @(
            (Get-TestEntry -Line 2 -Identity 'Jean.Dupont' -Key 'K1')
            (Get-TestEntry -Line 3 -Identity 'jean.dupont' -Key 'K2')
        )

        $result.Count | Should -Be 2
    }

    It 'Is not a collision when the keys are equal (case and spaces ignored)' {
        $result = Find-IAMIdentityCollision -Label 'X' -Entry @(
            (Get-TestEntry -Line 2 -Identity 'jean.dupont' -Key 'ab12')
            (Get-TestEntry -Line 3 -Identity 'jean.dupont' -Key ' AB12 ')
        )

        $result.Count | Should -Be 0
    }

    It 'Is a collision when either key is missing' -ForEach @(
        @{ First = $null; Second = 'K2' }
        @{ First = 'K1'; Second = '' }
        @{ First = $null; Second = $null }
    ) {
        $result = Find-IAMIdentityCollision -Label 'X' -Entry @(
            (Get-TestEntry -Line 2 -Identity 'jean.dupont' -Key $First)
            (Get-TestEntry -Line 3 -Identity 'jean.dupont' -Key $Second)
        )

        $result.Count | Should -Be 2
    }

    It 'Is not a collision for one line under two roles, even without a key' {
        $result = Find-IAMIdentityCollision -Label 'X' -Entry @(
            (Get-TestEntry -Line 2 -Identity 'jean.dupont' -Key $null -Role 'Default')
            (Get-TestEntry -Line 2 -Identity 'jean.dupont' -Key $null -Role 'Admin0')
        )

        $result.Count | Should -Be 0
    }

    It 'Reports every role of a colliding line, and lists the other lines in order' {
        $result = Find-IAMIdentityCollision -Label 'X' -Entry @(
            (Get-TestEntry -Line 4 -Identity 'jean.dupont' -Key 'K1' -Role 'Default')
            (Get-TestEntry -Line 4 -Identity 'jean.dupont' -Key 'K1' -Role 'Admin0')
            (Get-TestEntry -Line 2 -Identity 'jean.dupont' -Key 'K2')
        )

        @($result.Keys | Sort-Object) | Should -Be @('2|Default', '4|Admin0', '4|Default')
        $result['2|Default'] | Should -BeLike '*identity of CSV line 4 (Role: Admin0), line 4 (Role: Default), with*'
    }

    It 'Leaves out a line whose only partners have its own key' {
        # Lines 2 and 3 are one person (K1); line 4 is someone else: 2-4 and 3-4 collide, so all three stop.
        $result = Find-IAMIdentityCollision -Label 'X' -Entry @(
            (Get-TestEntry -Line 2 -Identity 'jean.dupont' -Key 'K1')
            (Get-TestEntry -Line 3 -Identity 'jean.dupont' -Key 'K1')
            (Get-TestEntry -Line 4 -Identity 'jean.dupont' -Key 'K2')
            (Get-TestEntry -Line 5 -Identity 'anna.smith' -Key 'K1')
        )

        @($result.Keys | Sort-Object) | Should -Be @('2|Default', '3|Default', '4|Default')
    }

    It 'Ignores entries without an identity, and accepts dictionaries' {
        $result = Find-IAMIdentityCollision -Label 'X' -Entry @(
            @{ Line = 2; Role = 'Default'; Identity = ''; Key = 'K1' }
            @{ Line = 3; Role = 'Default'; Identity = $null; Key = 'K2' }
            $null
            @{ Line = 4; Role = 'Default'; Identity = 'jean.dupont'; Key = 'K3' }
        )

        $result.Count | Should -Be 0
    }

    It 'Matches the role of a key without regard to case' {
        $result = Find-IAMIdentityCollision -Label 'X' -Entry @(
            (Get-TestEntry -Line 2 -Identity 'jean.dupont' -Key 'K1' -Role 'Admin0')
            (Get-TestEntry -Line 3 -Identity 'jean.dupont' -Key 'K2')
        )

        $result.ContainsKey('2|ADMIN0') | Should -BeTrue
    }
}

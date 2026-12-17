BeforeDiscovery {
    # Windows PowerShell 5.1 reads BOM-less UTF-8 files as ANSI: a non-ASCII character in a
    # PowerShell file (em dash, arrow, accented letter) can change a test, or stop the file
    # from parsing at all. Every PowerShell file of the repository must stay ASCII.
    $repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
    $script:PowerShellFiles = Get-ChildItem -Path $repoRoot -Recurse -File -Include '*.ps1', '*.psm1', '*.psd1' |
        Where-Object { $_.FullName -notmatch '[\\/]\.git[\\/]' } |
        ForEach-Object { @{ Path = $_.FullName; Name = $_.FullName.Substring($repoRoot.Length + 1) } }
}

Describe 'Repository encoding' {

    # Discovery-time variables are not visible when tests run: pass the count as test data.
    It 'Finds PowerShell files to check' -ForEach @(@{ FileCount = @($script:PowerShellFiles).Count }) {
        $FileCount | Should -BeGreaterThan 0
    }

    It '<Name> contains only ASCII characters' -ForEach $script:PowerShellFiles {
        # Latin-1 maps every byte to one character, so any byte above 127 shows up as non-ASCII.
        $text  = [System.Text.Encoding]::GetEncoding(28591).GetString([System.IO.File]::ReadAllBytes($Path))
        $lines = $text -split "`n"
        $bad   = for ($i = 0; $i -lt $lines.Count; $i++) {
            if ($lines[$i] -match '[^\x00-\x7F]') { $i + 1 }
        }
        $bad -join ', ' | Should -BeNullOrEmpty -Because 'non-ASCII characters break Windows PowerShell 5.1 (lines listed)'
    }
}

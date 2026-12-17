function New-IAMRandomPassword {
    <#
    .SYNOPSIS
        Generates a cryptographically random password sized to reach a target entropy.
    .DESCRIPTION
        Computes the required character count as ceil(EntropyBits / log2(charsetSize)).
        The charset is 69 characters (upper + lower + digits + special), giving ~6.11 bits
        per character. Examples: 80 bits -> 14 chars, 128 bits -> 21 chars, 256 bits -> 42 chars.

        At least one character from each category is guaranteed to satisfy AD complexity rules.
    .PARAMETER EntropyBits
        Desired password entropy in bits. Defaults to 128.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Only generates and returns a string; it changes no system state.')]
    param(
        [ValidateRange(40, 512)]
        [int]$EntropyBits = 128
    )

    $upper   = 'ABCDEFGHJKLMNPQRSTUVWXYZ'
    $lower   = 'abcdefghjkmnpqrstuvwxyz'
    $digits  = '23456789'
    $special = '!@#$%^&*()-_=+'
    $allChars = $upper + $lower + $digits + $special

    # Derive required length from entropy target
    $bitsPerChar = [Math]::Log($allChars.Length, 2)
    $length      = [Math]::Max(4, [Math]::Ceiling($EntropyBits / $bitsPerChar))

    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    $getChar = {
        param([string]$charset)
        $bytes = [byte[]]::new(1)
        do { $rng.GetBytes($bytes) } while ($bytes[0] -ge (256 - 256 % $charset.Length))
        $charset[$bytes[0] % $charset.Length]
    }

    # Guarantee at least one character from each category (AD complexity)
    $mandatory = @(
        (& $getChar $upper)
        (& $getChar $lower)
        (& $getChar $digits)
        (& $getChar $special)
    )

    $extra    = for ($i = 4; $i -lt $length; $i++) { & $getChar $allChars }
    $password = ($mandatory + @($extra)) | Get-Random -Count $length

    $rng.Dispose()
    return -join $password
}

# Test double of a broken IAMENGINE backend plugin (tests only): it describes itself, but exports none of
# the run-level contract functions, so Import-IAMBackendPlugin must refuse it.

function Get-IAMBackendInfo {
    <#
    .SYNOPSIS
        Contract: describes the partial plugin, which exports no run-level contract function.
    #>
    [CmdletBinding()]
    param()
    [PSCustomObject]@{
        Name            = 'Partial'
        ContractVersion = [version]'1.0'
        Capabilities    = [string[]]@('NewAccount')
    }
}

Export-ModuleMember -Function 'Get-IAMBackendInfo'

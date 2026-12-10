$installer = Join-Path (Split-Path -Parent $PSScriptRoot) "install-navlight.ps1"
$ast = [System.Management.Automation.Language.Parser]::ParseFile($installer, [ref]$null, [ref]$null)
foreach ($functionName in @("Get-HostNetworkAddresses", "Assert-HostAddress")) {
    $definition = $ast.Find({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $functionName
    }, $true)
    Invoke-Expression $definition.Extent.Text
}

Describe "Host installer address validation" {
    BeforeEach {
        Mock Get-HostNetworkAddresses { [Net.IPAddress]::Parse("192.0.2.10") }
    }

    It "accepts the address assigned to the host without ping" {
        { Assert-HostAddress -Server "192.0.2.10" } | Should Not Throw
    }

    It "rejects a different address and reports the available host address" {
        { Assert-HostAddress -Server "192.0.2.11" } | Should Throw "192.0.2.10"
    }

    It "rejects loopback even if returned as a local address" {
        Mock Get-HostNetworkAddresses { [Net.IPAddress]::Loopback }
        { Assert-HostAddress -Server "127.0.0.1" } | Should Throw "does not resolve to an active network address"
    }
}

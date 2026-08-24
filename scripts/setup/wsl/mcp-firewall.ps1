#Requires -Version 5.1
<#
.SYNOPSIS
  Diagnose / apply the single repo-owned Windows Firewall rule for WSL NAT → Burp MCP.

.DESCRIPTION
  Owned rule (one name only):
    Name / DisplayName : BurpSuite-MCP-WSL
    Direction Inbound, Action Allow, Protocol TCP
    LocalPort          = MCP port
    LocalAddress       = Any   (gateway-only LocalAddress is often NotApplicable on WSL NAT)
    RemoteAddress      = WSL NAT CIDR
    Profile            = Any

  On Apply:
    - create/update that owned rule
    - remove known legacy rules from earlier troubleshooting
      (BurpSuite-MCP-WSL-HostAny, BurpSuite-MCP-WSL-vEth, BurpSuite-MCP-WSL-HyperV)

  Does NOT disable Windows Firewall, flip Hyper-V defaults, or allow all WSL traffic.

  Actions:
    Diagnose  Read-only JSON (no elevation required for typical queries)
    WhatIf    Print create/update/cleanup plan (no mutation)
    Apply     Create/update owned rule + remove legacy (requires Administrator)
#>
[CmdletBinding()]
param(
    [ValidateSet('Diagnose', 'Apply', 'WhatIf')]
    [string] $Action = 'Diagnose',

    [Parameter(Mandatory = $true)]
    [string] $Gateway,

    [Parameter(Mandatory = $true)]
    [string] $Subnet,

    [Parameter(Mandatory = $true)]
    [int] $Port,

    [string] $RuleName = 'BurpSuite-MCP-WSL',

    [string] $DisplayName = '',

    [string] $Description = 'managed-by=burpsuite-mcp; Allow WSL2 NAT clients to reach Burp Suite MCP'
)

$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($DisplayName)) {
    $DisplayName = $RuleName
}

# Previous temporary rules from troubleshooting — removed on Apply.
$LegacyHostRuleNames = @(
    'BurpSuite-MCP-WSL-HostAny',
    'BurpSuite-MCP-WSL-vEth'
)
$LegacyHyperVRuleNames = @(
    'BurpSuite-MCP-WSL-HyperV'
)

$ExpectedLocalAddress = 'Any'

function Get-BurpMcpListeners {
    param([int] $ListenPort)
    $addrs = @()
    try {
        $conns = Get-NetTCPConnection -LocalPort $ListenPort -State Listen -ErrorAction SilentlyContinue
        foreach ($c in @($conns)) {
            if ($null -ne $c.LocalAddress -and $c.LocalAddress -ne '') {
                $addrs += [string]$c.LocalAddress
            }
        }
    } catch { }
    return @($addrs | Select-Object -Unique)
}

function Get-BurpListenerClass {
    param(
        [string[]] $Listeners,
        [string] $GatewayAddress
    )
    if (-not $Listeners -or $Listeners.Count -eq 0) {
        return 'none'
    }
    $hasLoopback = $false
    $hasGateway = $false
    $hasWildcard = $false
    foreach ($a in $Listeners) {
        switch -Regex ($a) {
            '^(127\.0\.0\.1|::1)$' { $hasLoopback = $true; continue }
            '^(0\.0\.0\.0|::|\*|\[::\])$' { $hasWildcard = $true; continue }
            default {
                if ($GatewayAddress -and $a -eq $GatewayAddress) {
                    $hasGateway = $true
                }
            }
        }
    }
    if ($hasWildcard) { return 'wildcard' }
    if ($hasGateway) { return 'gateway' }
    if ($hasLoopback) { return 'loopback_only' }
    return 'gateway'
}

function Get-BurpHyperVContext {
    $result = [ordered]@{
        outbound         = 'Unknown'
        inbound          = 'Unknown'
        loopback         = $null
        enabled          = $null
        vm_setting_name  = $null
        vm_creator_id    = $null
    }
    try {
        $settings = @(Get-NetFirewallHyperVVMSetting -ErrorAction SilentlyContinue)
        if (-not $settings -or $settings.Count -eq 0) {
            return $result
        }
        $pick = $settings | Where-Object {
            $_.Name -match 'WSL|Ubuntu|Linux' -or $_.VMCreatorId -match 'WSL|40E0AC32'
        } | Select-Object -First 1
        if (-not $pick) {
            $pick = $settings | Select-Object -First 1
        }
        if ($pick) {
            if ($null -ne $pick.DefaultOutboundAction) {
                $result.outbound = [string]$pick.DefaultOutboundAction
            }
            if ($pick.PSObject.Properties.Name -contains 'DefaultInboundAction' -and $null -ne $pick.DefaultInboundAction) {
                $result.inbound = [string]$pick.DefaultInboundAction
            }
            if ($null -ne $pick.LoopbackEnabled) {
                $result.loopback = [bool]$pick.LoopbackEnabled
            }
            if ($null -ne $pick.Enabled) {
                $result.enabled = [bool]$pick.Enabled
            }
            $result.vm_setting_name = [string]$pick.Name
            $result.vm_creator_id = [string]$pick.VMCreatorId
        }
    } catch { }
    return $result
}

function ConvertTo-BurpNetworkCidr {
    param([string] $Value)
    if ([string]::IsNullOrWhiteSpace($Value)) { return $Value }
    $v = $Value.Trim()
    if ($v -match '^(\d+\.\d+\.\d+\.\d+)/(\d+)$') {
        return $v
    }
    if ($v -match '^(\d+\.\d+\.\d+\.\d+)/(\d+\.\d+\.\d+\.\d+)$') {
        $ip = $Matches[1]
        $maskDots = $Matches[2]
        $parts = $maskDots.Split('.') | ForEach-Object { [int]$_ }
        $maskInt = ($parts[0] -shl 24) + ($parts[1] -shl 16) + ($parts[2] -shl 8) + $parts[3]
        $prefix = 0
        for ($bit = 31; $bit -ge 0; $bit--) {
            if ( (($maskInt -shr $bit) -band 1) -eq 1 ) {
                $prefix++
            } else {
                break
            }
        }
        return "$ip/$prefix"
    }
    return $v
}

function Test-BurpLocalAddressAny {
    param([string] $Value)
    if ([string]::IsNullOrWhiteSpace($Value)) { return $false }
    switch -Regex ($Value.Trim()) {
        '^(?i)any|\*$' { return $true }
        default { return $false }
    }
}

function Test-BurpInterfaceAliasAny {
    param([string] $Value)
    if ([string]::IsNullOrWhiteSpace($Value)) { return $true }
    switch -Regex ($Value.Trim()) {
        '^(?i)any|\*$' { return $true }
        default { return $false }
    }
}

function Get-BurpOwnedRuleState {
    param(
        [string] $Name,
        [string] $ExpectedSubnet,
        [int] $ExpectedPort
    )
    $state = [ordered]@{
        exists            = $false
        enabled           = $false
        rule_name         = $null
        rule_display_name = $null
        local_address     = $null
        remote_address    = $null
        local_port        = $null
        interface_alias   = $null
        enforcement       = $null
        mismatches        = @()
        decision          = 'missing'
    }

    $rule = $null
    try {
        $rule = Get-NetFirewallRule -Name $Name -ErrorAction SilentlyContinue
    } catch {
        $rule = $null
    }
    if (-not $rule) {
        return $state
    }

    $state.exists = $true
    $state.enabled = [bool]($rule.Enabled -eq 'True' -or $rule.Enabled -eq $true)
    $state.rule_name = [string]$rule.Name
    $state.rule_display_name = [string]$rule.DisplayName
    $state.enforcement = [string]$rule.EnforcementStatus

    try {
        $addr = $rule | Get-NetFirewallAddressFilter -ErrorAction SilentlyContinue
        if ($addr) {
            $local = @($addr.LocalAddress)
            $remote = @($addr.RemoteAddress)
            if ($local.Count -eq 1) { $state.local_address = [string]$local[0] }
            elseif ($local.Count -gt 1) { $state.local_address = ($local -join ',') }
            if ($remote.Count -eq 1) { $state.remote_address = [string]$remote[0] }
            elseif ($remote.Count -gt 1) { $state.remote_address = ($remote -join ',') }
        }
    } catch { }

    try {
        $portFilter = $rule | Get-NetFirewallPortFilter -ErrorAction SilentlyContinue
        if ($portFilter -and $null -ne $portFilter.LocalPort) {
            $lp = $portFilter.LocalPort
            if ($lp -is [Array]) {
                $state.local_port = ($lp -join ',')
            } else {
                $state.local_port = [string]$lp
            }
        }
    } catch { }

    try {
        $iface = $rule | Get-NetFirewallInterfaceFilter -ErrorAction SilentlyContinue
        if ($iface -and $null -ne $iface.InterfaceAlias) {
            $ia = $iface.InterfaceAlias
            if ($ia -is [Array]) {
                $state.interface_alias = ($ia -join ',')
            } else {
                $state.interface_alias = [string]$ia
            }
        }
    } catch { }

    if (-not $state.enabled) {
        $state.mismatches += 'enabled'
    }
    # Gateway-only LocalAddress is often NotApplicable for WSL NAT → host; require Any.
    if (-not (Test-BurpLocalAddressAny -Value ([string]$state.local_address))) {
        $state.mismatches += 'LocalAddress'
    }
    # Stale/wrong InterfaceAlias (GUID or specific NIC) makes the rule NotApplicable.
    if (-not (Test-BurpInterfaceAliasAny -Value ([string]$state.interface_alias))) {
        $state.mismatches += 'InterfaceAlias'
    }
    if ($state.enforcement -match '(?i)NotApplicable') {
        $state.mismatches += 'EnforcementStatus'
    }
    $expNet = ConvertTo-BurpNetworkCidr -Value $ExpectedSubnet
    $actNet = ConvertTo-BurpNetworkCidr -Value ([string]$state.remote_address)
    if ($actNet -ne $expNet) {
        $state.mismatches += 'RemoteAddress'
    }
    if ([string]$state.local_port -ne [string]$ExpectedPort) {
        $state.mismatches += 'LocalPort'
    }

    if ($state.mismatches.Count -eq 0) {
        $state.decision = 'correct'
    } elseif (-not $state.enabled -and $state.mismatches.Count -eq 1) {
        $state.decision = 'disabled'
    } else {
        $state.decision = 'stale'
    }
    return $state
}

function Get-BurpLegacyPresence {
    $hostFound = @()
    $hypervFound = @()
    foreach ($n in $LegacyHostRuleNames) {
        try {
            if (Get-NetFirewallRule -Name $n -ErrorAction SilentlyContinue) {
                $hostFound += $n
            }
        } catch { }
    }
    foreach ($n in $LegacyHyperVRuleNames) {
        try {
            if (Get-NetFirewallHyperVRule -Name $n -ErrorAction SilentlyContinue) {
                $hypervFound += $n
            }
        } catch { }
    }
    return [ordered]@{
        host_rules   = @($hostFound)
        hyperv_rules = @($hypervFound)
    }
}

function Get-BurpClassification {
    param(
        [string] $ListenerClass,
        [string] $HyperVOutbound,
        [string] $RuleDecision
    )
    switch ($ListenerClass) {
        'none' { return 'no_listener' }
        'loopback_only' { return 'loopback_only' }
    }
    switch -Regex ($HyperVOutbound) {
        '^(?i)block|blocked|deny|denied$' { return 'hyperv_outbound_block' }
    }
    switch ($RuleDecision) {
        'missing' { return 'firewall_missing' }
        'stale' { return 'firewall_stale' }
        'disabled' { return 'firewall_disabled' }
        'correct' { return 'ok' }
    }
    return 'ok_investigate'
}

function Write-BurpJson {
    param([hashtable] $Object)
    $json = $Object | ConvertTo-Json -Compress -Depth 6
    [Console]::Out.WriteLine($json)
}

function Remove-BurpLegacyRules {
    param([switch] $WhatIfOnly)
    $removed = @()
    foreach ($n in $LegacyHostRuleNames) {
        $r = Get-NetFirewallRule -Name $n -ErrorAction SilentlyContinue
        if ($r) {
            if ($WhatIfOnly) {
                Write-Host "Remove-NetFirewallRule -Name '$n'"
            } else {
                Remove-NetFirewallRule -Name $n -ErrorAction SilentlyContinue
            }
            $removed += $n
        }
    }
    foreach ($n in $LegacyHyperVRuleNames) {
        $r = Get-NetFirewallHyperVRule -Name $n -ErrorAction SilentlyContinue
        if ($r) {
            if ($WhatIfOnly) {
                Write-Host "Remove-NetFirewallHyperVRule -Name '$n'"
            } else {
                Remove-NetFirewallHyperVRule -Name $n -ErrorAction SilentlyContinue
            }
            $removed += $n
        }
    }
    return @($removed)
}

function New-OrUpdate-BurpRule {
    param([switch] $WhatIfOnly)

    # Always remove+recreate the owned rule. Partial Set-NetFirewall* updates can leave a
    # stale InterfaceAlias (GUID) that makes EnforcementStatus=NotApplicable on WSL NAT.
    $existing = Get-NetFirewallRule -Name $RuleName -ErrorAction SilentlyContinue
    $plan = if ($existing) { 'recreate' } else { 'create' }

    $msg = @"
$(if ($existing) { "Remove-NetFirewallRule -Name '$RuleName'" + [Environment]::NewLine })New-NetFirewallRule ``
  -Name '$RuleName' ``
  -DisplayName '$DisplayName' ``
  -Description '$Description' ``
  -Direction Inbound ``
  -Action Allow ``
  -Protocol TCP ``
  -LocalAddress Any ``
  -LocalPort $Port ``
  -RemoteAddress $Subnet ``
  -InterfaceAlias Any ``
  -Profile Any
"@
    if ($WhatIfOnly) {
        Write-Host $msg
        return $plan
    }

    if ($existing) {
        Remove-NetFirewallRule -Name $RuleName -ErrorAction SilentlyContinue
    }

    New-NetFirewallRule `
        -Name $RuleName `
        -DisplayName $DisplayName `
        -Description $Description `
        -Direction Inbound `
        -Action Allow `
        -Protocol TCP `
        -LocalAddress Any `
        -LocalPort $Port `
        -RemoteAddress $Subnet `
        -InterfaceAlias Any `
        -Profile Any | Out-Null

    # Belt-and-suspenders: force interface filter to Any if the create path ignored it.
    $rule = Get-NetFirewallRule -Name $RuleName -ErrorAction SilentlyContinue
    if ($rule) {
        $rule | Get-NetFirewallInterfaceFilter | Set-NetFirewallInterfaceFilter -InterfaceAlias Any | Out-Null
    }
    return $plan
}

# --- main ---
$listeners = Get-BurpMcpListeners -ListenPort $Port
$listenerClass = Get-BurpListenerClass -Listeners $listeners -GatewayAddress $Gateway
$hv = Get-BurpHyperVContext
$ruleState = Get-BurpOwnedRuleState -Name $RuleName -ExpectedSubnet $Subnet -ExpectedPort $Port
$legacy = Get-BurpLegacyPresence
$classification = Get-BurpClassification -ListenerClass $listenerClass `
    -HyperVOutbound ([string]$hv.outbound) -RuleDecision ([string]$ruleState.decision)

switch ($Action) {
    'Diagnose' {
        $payload = [ordered]@{
            action            = 'Diagnose'
            gateway           = $Gateway
            subnet            = $Subnet
            port              = $Port
            rule_name         = $RuleName
            expected_local_address = $ExpectedLocalAddress
            listeners         = @($listeners)
            listener_class    = $listenerClass
            hyperv_outbound   = [string]$hv.outbound
            hyperv_inbound    = [string]$hv.inbound
            hyperv_loopback   = $hv.loopback
            hyperv_enabled    = $hv.enabled
            hyperv_vm_setting = [string]$hv.vm_setting_name
            rule              = [ordered]@{
                exists         = [bool]$ruleState.exists
                enabled        = [bool]$ruleState.enabled
                name           = $ruleState.rule_name
                display_name   = $ruleState.rule_display_name
                local_address  = $ruleState.local_address
                remote_address = $ruleState.remote_address
                local_port     = $ruleState.local_port
                interface_alias = $ruleState.interface_alias
                enforcement    = $ruleState.enforcement
                decision       = [string]$ruleState.decision
                mismatches     = @($ruleState.mismatches)
            }
            legacy_rules      = [ordered]@{
                host   = @($legacy.host_rules)
                hyperv = @($legacy.hyperv_rules)
            }
            classification    = $classification
        }
        Write-BurpJson -Object $payload
    }
    'WhatIf' {
        $plan = New-OrUpdate-BurpRule -WhatIfOnly
        $cleanup = Remove-BurpLegacyRules -WhatIfOnly
        $payload = [ordered]@{
            action         = 'WhatIf'
            plan           = $plan
            legacy_cleanup = @($cleanup)
            classification = $classification
            rule_decision  = [string]$ruleState.decision
            gateway        = $Gateway
            subnet         = $Subnet
            port           = $Port
            rule_name      = $RuleName
        }
        Write-BurpJson -Object $payload
    }
    'Apply' {
        $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = [Security.Principal.WindowsPrincipal]$identity
        if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
            Write-Error "Apply requires an elevated Administrator PowerShell. Re-run with UAC elevation."
            exit 2
        }
        $results = @()
        # Always recreate owned rule so InterfaceAlias/Enforcement cannot silently rot.
        $results += New-OrUpdate-BurpRule
        $cleanup = Remove-BurpLegacyRules
        if ($cleanup.Count -gt 0) {
            $results += ('cleanup:' + ($cleanup -join '+'))
        }
        if ($results.Count -eq 0) {
            $payload = [ordered]@{
                action    = 'Apply'
                result    = 'noop'
                rule_name = $RuleName
                gateway   = $Gateway
                subnet    = $Subnet
                port      = $Port
            }
            Write-BurpJson -Object $payload
            exit 0
        }
        $payload = [ordered]@{
            action         = 'Apply'
            result         = ($results -join ',')
            rule_name      = $RuleName
            legacy_removed = @($cleanup)
            gateway        = $Gateway
            subnet         = $Subnet
            port           = $Port
        }
        Write-BurpJson -Object $payload
    }
}

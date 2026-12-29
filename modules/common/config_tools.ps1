param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('derive', 'validate')]
    [string]$Action
)

$ErrorActionPreference = 'Stop'

function ConvertTo-UInt32 {
    param([string]$Address)
    $ip = $null
    if (-not [System.Net.IPAddress]::TryParse($Address, [ref]$ip) -or
        $ip.AddressFamily -ne [System.Net.Sockets.AddressFamily]::InterNetwork) {
        throw "Некорректный IPv4-адрес: $Address"
    }
    $b = $ip.GetAddressBytes()
    return ([uint64]$b[0] * 16777216) + ([uint64]$b[1] * 65536) + ([uint64]$b[2] * 256) + [uint64]$b[3]
}

function Convert-UInt32ToIp {
    param([uint64]$Value)
    return ('{0}.{1}.{2}.{3}' -f (($Value -shr 24) -band 255), (($Value -shr 16) -band 255), (($Value -shr 8) -band 255), ($Value -band 255))
}

function Convert-MaskToPrefix {
    param([string]$Mask)
    $maskNum = ConvertTo-UInt32 $Mask
    $prefix = 0
    $zeroSeen = $false
    for ($i = 31; $i -ge 0; $i--) {
        $bit = ($maskNum -shr $i) -band 1
        if ($bit -eq 1) {
            if ($zeroSeen) { throw "Некорректная маска подсети: $Mask" }
            $prefix++
        } else {
            $zeroSeen = $true
        }
    }
    if ($prefix -lt 8 -or $prefix -gt 30) {
        throw "Маска $Mask даёт неподдерживаемый префикс /$prefix. Допустимы /8../30."
    }
    return $prefix
}

function Get-NetworkPlan {
    param([string]$Ip, [string]$Mask)
    $ipNum = ConvertTo-UInt32 $Ip
    $maskNum = ConvertTo-UInt32 $Mask
    $prefix = Convert-MaskToPrefix $Mask
    $network = $ipNum -band $maskNum
    $broadcast = $network -bor (([uint64]4294967295) -bxor $maskNum)
    if ($ipNum -eq $network -or $ipNum -eq $broadcast) {
        throw "IP $Ip не может быть адресом сети или широковещательным адресом."
    }
    $firstUsable = $network + 1
    $lastUsable = $broadcast - 1
    if ($prefix -le 24) {
        $dhcpStart = $network + 100
        $dhcpEnd = $network + 249
    } else {
        $dhcpStart = $firstUsable
        $dhcpEnd = $lastUsable
        if ($dhcpStart -eq $ipNum) { $dhcpStart++ }
        if ($dhcpEnd -eq $ipNum) { $dhcpEnd-- }
    }
    if ($dhcpStart -lt $firstUsable -or $dhcpEnd -gt $lastUsable -or $dhcpStart -gt $dhcpEnd) {
        throw "Для сети $Ip/$prefix невозможно безопасно вычислить DHCP-пул."
    }
    if ($dhcpStart -le $ipNum -and $dhcpEnd -ge $ipNum) {
        throw "DHCP-пул включает LAN IP роутера $Ip."
    }
    if ($prefix -le 24) {
        $pcStatic = $network + 254
    } else {
        $pcStatic = $lastUsable
        if ($pcStatic -eq $ipNum) { $pcStatic-- }
    }
    if ($pcStatic -le $network -or $pcStatic -ge $broadcast -or $pcStatic -eq $ipNum) {
        throw "Для сети $Ip/$prefix невозможно вычислить резервный статический IP ПК."
    }
    return [pscustomobject]@{
        Prefix = $prefix
        Network = (Convert-UInt32ToIp $network)
        Broadcast = (Convert-UInt32ToIp $broadcast)
        DhcpStart = (Convert-UInt32ToIp $dhcpStart)
        DhcpEnd = (Convert-UInt32ToIp $dhcpEnd)
        PcStatic = (Convert-UInt32ToIp $pcStatic)
    }
}

function Test-Flag {
    param([string]$Name)
    $value = [Environment]::GetEnvironmentVariable($Name)
    if ($value -ne '0' -and $value -ne '1') {
        throw "Параметр $Name должен быть 0 или 1 (сейчас: '$value')."
    }
}

function Add-ConfigErrorLog {
    param([string]$Message)
    $log = [Environment]::GetEnvironmentVariable('NX_SESSION_LOG')
    if ([string]::IsNullOrWhiteSpace($log)) { return }
    try {
        $line = ('{0} [ERROR] {1}{2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message, [Environment]::NewLine)
        [System.IO.File]::AppendAllText($log, $line, [System.Text.Encoding]::GetEncoding(866))
    } catch { }
}

try {
    if ($Action -eq 'derive') {
        $plan = Get-NetworkPlan -Ip ([Environment]::GetEnvironmentVariable('CFG_LAN_IP')) -Mask ([Environment]::GetEnvironmentVariable('CFG_LAN_MASK'))
        $prePlan = Get-NetworkPlan -Ip ([Environment]::GetEnvironmentVariable('CFG_PREFLASH_LAN_IP')) -Mask ([Environment]::GetEnvironmentVariable('CFG_PREFLASH_LAN_MASK'))
        [Console]::Out.WriteLine('CFG_LAN_PREFIX=' + $plan.Prefix)
        [Console]::Out.WriteLine('CFG_LAN_NETWORK=' + $plan.Network)
        [Console]::Out.WriteLine('CFG_LAN_BROADCAST=' + $plan.Broadcast)
        [Console]::Out.WriteLine('CFG_LAN_DHCP_START=' + $plan.DhcpStart)
        [Console]::Out.WriteLine('CFG_LAN_DHCP_END=' + $plan.DhcpEnd)
        [Console]::Out.WriteLine('CFG_LAN_PC_STATIC_IP=' + $plan.PcStatic)
        [Console]::Out.WriteLine('CFG_PREFLASH_LAN_PREFIX=' + $prePlan.Prefix)
        [Console]::Out.WriteLine('CFG_PREFLASH_LAN_NETWORK=' + $prePlan.Network)
        exit 0
    }

    $errors = New-Object System.Collections.Generic.List[string]
    try {
        foreach ($flag in @('CFG_LAN_DHCP_ENABLED', 'CFG_WIFI_2G_ENABLED', 'CFG_WIFI_5G_ENABLED', 'CFG_INSTALL_RUSSIAN', 'CFG_INSTALL_PODKOP', 'CFG_API_READY', 'CFG_PREFLASH_DHCP_ENABLED')) {
            Test-Flag $flag
        }

        $lanPlan = Get-NetworkPlan -Ip ([Environment]::GetEnvironmentVariable('CFG_LAN_IP')) -Mask ([Environment]::GetEnvironmentVariable('CFG_LAN_MASK'))
        if ([Environment]::GetEnvironmentVariable('CFG_LAN_PREFIX') -ne [string]$lanPlan.Prefix) {
            $errors.Add('CFG_LAN_PREFIX не соответствует CFG_LAN_MASK.')
        }
        if ([Environment]::GetEnvironmentVariable('CFG_LAN_NETWORK') -ne $lanPlan.Network) {
            $errors.Add('CFG_LAN_NETWORK не соответствует CFG_LAN_IP/CFG_LAN_MASK.')
        }

        $prePlan = Get-NetworkPlan -Ip ([Environment]::GetEnvironmentVariable('CFG_PREFLASH_LAN_IP')) -Mask ([Environment]::GetEnvironmentVariable('CFG_PREFLASH_LAN_MASK'))
        if ([Environment]::GetEnvironmentVariable('CFG_PREFLASH_LAN_PREFIX') -ne [string]$prePlan.Prefix) {
            $errors.Add('CFG_PREFLASH_LAN_PREFIX не соответствует CFG_PREFLASH_LAN_MASK.')
        }
        if ($prePlan.Network -ne ([Environment]::GetEnvironmentVariable('CFG_PREFLASH_LAN_NETWORK'))) {
            $errors.Add('CFG_PREFLASH_LAN_NETWORK не соответствует CFG_PREFLASH_LAN_IP/CFG_PREFLASH_LAN_MASK.')
        }
        $preMaskNum = ConvertTo-UInt32 ([Environment]::GetEnvironmentVariable('CFG_PREFLASH_LAN_MASK'))
        $preRouterNum = ConvertTo-UInt32 ([Environment]::GetEnvironmentVariable('CFG_PREFLASH_LAN_IP'))
        $start = ConvertTo-UInt32 ([Environment]::GetEnvironmentVariable('CFG_PREFLASH_DHCP_START'))
        $end = ConvertTo-UInt32 ([Environment]::GetEnvironmentVariable('CFG_PREFLASH_DHCP_END'))
        $preNetworkNum = ConvertTo-UInt32 $prePlan.Network
        $preBroadcastNum = ConvertTo-UInt32 $prePlan.Broadcast
        if ($start -gt $end) { $errors.Add('CFG_PREFLASH_DHCP_START больше CFG_PREFLASH_DHCP_END.') }
        if (($start -band $preMaskNum) -ne $preNetworkNum -or ($end -band $preMaskNum) -ne $preNetworkNum) {
            $errors.Add('Диапазон stock DHCP не входит в сеть CFG_PREFLASH_LAN_IP/CFG_PREFLASH_LAN_MASK.')
        }
        if ($start -le $preNetworkNum -or $end -ge $preBroadcastNum) {
            $errors.Add('Диапазон stock DHCP включает адрес сети или широковещательный адрес.')
        }
        if ($start -le $preRouterNum -and $end -ge $preRouterNum) {
            $errors.Add('Диапазон stock DHCP включает LAN IP роутера.')
        }
        $lease = 0
        if (-not [int]::TryParse([Environment]::GetEnvironmentVariable('CFG_PREFLASH_DHCP_LEASE_MIN'), [ref]$lease) -or $lease -le 0) {
            $errors.Add('CFG_PREFLASH_DHCP_LEASE_MIN должен быть положительным числом.')
        }

        $encryption = [Environment]::GetEnvironmentVariable('CFG_WIFI_ENCRYPTION')
        if ($encryption -ne 'psk2' -and $encryption -ne 'sae-mixed') {
            $errors.Add("CFG_WIFI_ENCRYPTION должен быть psk2 или sae-mixed (сейчас: '$encryption').")
        }
        $ssid = [Environment]::GetEnvironmentVariable('CFG_WIFI_SSID')
        if ([string]::IsNullOrWhiteSpace($ssid) -or $ssid -match '[\x00-\x1f\x7f]') {
            $errors.Add('CFG_WIFI_SSID пуст или содержит управляющие символы.')
        } else {
            if ([System.Text.Encoding]::UTF8.GetByteCount($ssid) -gt 32) {
                $errors.Add('CFG_WIFI_SSID длиннее 32 байт.')
            }
            if ([Environment]::GetEnvironmentVariable('CFG_WIFI_5G_ENABLED') -eq '1' -and
                [System.Text.Encoding]::UTF8.GetByteCount($ssid + '-5G') -gt 32) {
                $errors.Add('CFG_WIFI_SSID с суффиксом -5G длиннее 32 байт.')
            }
        }

        foreach ($name in @('CFG_POLL_INTERVAL', 'CFG_LINK_TIMEOUT', 'CFG_DHCP_TIMEOUT', 'CFG_ROUTER_READY_TIMEOUT', 'CFG_HTTP_CONNECT_TIMEOUT', 'CFG_SSH_WAIT_RETRIES', 'CFG_MAX_RETRIES', 'CFG_SSH_PORT', 'CFG_SSH_CONNECT_TIMEOUT')) {
            $number = 0
            $raw = [Environment]::GetEnvironmentVariable($name)
            if (-not [int]::TryParse($raw, [ref]$number) -or $number -le 0) {
                $errors.Add("Параметр $name должен быть положительным числом (сейчас: '$raw').")
            }
        }
    } catch {
        $errors.Add($_.Exception.Message)
    }

    if ($errors.Count -gt 0) {
        foreach ($errorText in $errors) {
            Write-Host ('[ERROR] ' + $errorText) -ForegroundColor Red
            Add-ConfigErrorLog $errorText
        }
        exit 1
    }
    exit 0
} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
}

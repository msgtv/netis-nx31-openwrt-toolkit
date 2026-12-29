param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('detect', 'set-static', 'verify-static', 'wait-link', 'reset-dhcp', 'renew-dhcp', 'is-target-subnet', 'test-router', 'test-web')]
    [string]$Mode,
    [string]$OutputFile = '',
    [string]$InterfaceName = '',
    [int]$InterfaceIndex = 0,
    [string]$IP = '',
    [string]$Mask = '',
    [int]$Prefix = 0,
    [string]$Gateway = '',
    [string]$DNS = '',
    [string]$TargetIP = '',
    [string]$TargetMask = '',
    [int]$TimeoutSec = 30,
    [int]$PollSec = 5
)

$ErrorActionPreference = 'Stop'

function Convert-MaskToPrefix {
    param([Parameter(Mandatory = $true)][string]$MaskText)
    $bytes = ([System.Net.IPAddress]::Parse($MaskText)).GetAddressBytes()
    $count = 0
    $zeroSeen = $false
    foreach ($b in $bytes) {
        for ($i = 7; $i -ge 0; $i--) {
            $bit = ($b -shr $i) -band 1
            if ($bit -eq 1) {
                if ($zeroSeen) { throw "Некорректная маска подсети: $MaskText" }
                $count++
            } else {
                $zeroSeen = $true
            }
        }
    }
    return $count
}

function Convert-PrefixToMask {
    param([Parameter(Mandatory = $true)][int]$PrefixLength)
    if ($PrefixLength -lt 0 -or $PrefixLength -gt 32) { throw "Некорректная длина префикса: $PrefixLength" }
    $bytes = New-Object byte[] 4
    for ($i = 0; $i -lt 4; $i++) {
        if ($PrefixLength -ge (($i + 1) * 8)) {
            $bytes[$i] = 255
        } elseif ($PrefixLength -le ($i * 8)) {
            $bytes[$i] = 0
        } else {
            $bits = $PrefixLength - ($i * 8)
            $bytes[$i] = [byte](([int]0xFF -shl (8 - $bits)) -band 0xFF)
        }
    }
    $addr = New-Object System.Net.IPAddress -ArgumentList (,$bytes)
    return $addr.IPAddressToString
}

function Convert-IPv4ToUInt32 {
    param([Parameter(Mandatory = $true)][string]$Address)
    $b = ([System.Net.IPAddress]::Parse($Address)).GetAddressBytes()
    return ([uint32]$b[0] -shl 24) -bor ([uint32]$b[1] -shl 16) -bor ([uint32]$b[2] -shl 8) -bor [uint32]$b[3]
}

function Test-SameSubnet {
    param(
        [Parameter(Mandatory = $true)][string]$Address1,
        [Parameter(Mandatory = $true)][string]$Mask1,
        [Parameter(Mandatory = $true)][string]$Address2,
        [Parameter(Mandatory = $true)][string]$Mask2
    )
    $a1 = Convert-IPv4ToUInt32 $Address1
    $m1 = Convert-IPv4ToUInt32 $Mask1
    $a2 = Convert-IPv4ToUInt32 $Address2
    $m2 = Convert-IPv4ToUInt32 $Mask2
    if ($m1 -ne $m2) { return $false }
    return (($a1 -band $m1) -eq ($a2 -band $m2))
}

function Test-TcpPort {
    param(
        [Parameter(Mandatory = $true)][string]$Address,
        [Parameter(Mandatory = $true)][int]$Port,
        [int]$TimeoutMs = 1000
    )
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $iar = $client.BeginConnect($Address, $Port, $null, $null)
        if (-not $iar.AsyncWaitHandle.WaitOne($TimeoutMs, $false)) {
            $client.Close()
            return $false
        }
        $client.EndConnect($iar)
        $client.Close()
        return $true
    } catch {
        try { $client.Close() } catch { }
        return $false
    }
}

function Test-RouterReachable {
    param([Parameter(Mandatory = $true)][string]$Address)
    try {
        $ping = New-Object System.Net.NetworkInformation.Ping
        $reply = $ping.Send($Address, 1000)
        if ($reply.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) { return $true }
    } catch { }
    foreach ($port in @(80, 443, 22)) {
        if (Test-TcpPort -Address $Address -Port $port -TimeoutMs 1000) { return $true }
    }
    return $false
}

function Wait-RouterReachable {
    param(
        [Parameter(Mandatory = $true)][string]$Address,
        [int]$TimeoutSec = 30,
        [int]$PollSec = 5
    )
    $waitSec = [Math]::Max(1, $TimeoutSec)
    $pollSec = [Math]::Max(1, $PollSec)
    $deadline = (Get-Date).AddSeconds($waitSec)
    while ($true) {
        if (Test-RouterReachable -Address $Address) { return $true }
        if ((Get-Date) -ge $deadline) { return $false }
        $remainingMs = [int][Math]::Max(0, ($deadline - (Get-Date)).TotalMilliseconds)
        Start-Sleep -Milliseconds ([Math]::Min($pollSec * 1000, $remainingMs))
    }
}

function Test-WebReachable {
    param([Parameter(Mandatory = $true)][string]$Address)
    foreach ($port in @(80, 443)) {
        if (Test-TcpPort -Address $Address -Port $port -TimeoutMs 1500) { return $true }
    }
    return $false
}

function Write-ResultFile {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][System.Collections.IDictionary]$Values
    )
    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($key in $Values.Keys) {
        $lines.Add("$key=$($Values[$key])")
    }
    $oem = [System.Text.Encoding]::GetEncoding(866)
    [System.IO.File]::WriteAllLines($Path, $lines, $oem)
}

function Get-IPv4InfoForIndex {
    param([Parameter(Mandatory = $true)][int]$Index)
    $ipConfig = $null
    if (Get-Command Get-NetIPConfiguration -ErrorAction SilentlyContinue) {
        $ipConfig = Get-NetIPConfiguration -InterfaceIndex $Index -ErrorAction SilentlyContinue | Select-Object -First 1
    }
    $ipObj = Get-NetIPAddress -InterfaceIndex $Index -AddressFamily IPv4 -ErrorAction SilentlyContinue |
        Where-Object { $_.IPAddress -notlike '169.254.*' } |
        Select-Object -First 1
    if ($null -eq $ipObj -and $null -ne $ipConfig -and $null -ne $ipConfig.IPv4Address) {
        $ipObj = @($ipConfig.IPv4Address) |
            Where-Object { [string]$_.IPAddress -notlike '169.254.*' } |
            Select-Object -First 1
    }
    if ($null -eq $ipObj) { return $null }
    $route = Get-NetRoute -InterfaceIndex $Index -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
        Sort-Object { $_.RouteMetric + $_.InterfaceMetric } |
        Select-Object -First 1
    $nextHop = ''
    if ($null -ne $route) {
        $nextHop = [string]$route.NextHop
    } elseif ($null -ne $ipConfig -and $null -ne $ipConfig.IPv4DefaultGateway) {
        $gatewayObj = @($ipConfig.IPv4DefaultGateway) | Select-Object -First 1
        if ($null -ne $gatewayObj) { $nextHop = [string]$gatewayObj.NextHop }
    }
    if (-not $nextHop) { return $null }
    $prefix = [int]$ipObj.PrefixLength
    $mask = Convert-PrefixToMask $prefix
    $dhcp = '0'
    $ipIf = Get-NetIPInterface -InterfaceIndex $Index -AddressFamily IPv4 -ErrorAction SilentlyContinue
    if ($null -ne $ipIf -and [string]$ipIf.Dhcp -eq 'Enabled') { $dhcp = '1' }
    return [pscustomobject]@{
        Name = ''
        Index = $Index
        IPAddress = [string]$ipObj.IPAddress
        Prefix = $prefix
        Mask = $mask
        Gateway = $nextHop
        DHCP = $dhcp
        Description = ''
    }
}

function Get-CandidatesWithNetAdapter {
    $adapters = Get-NetAdapter -Physical -ErrorAction Stop | Where-Object {
        $wirelessLike = ($_.PhysicalMediaType -match '(?i)802\.11|wireless|bluetooth|wwan|mobile|wlan|беспровод|блютуз|виртуал|туннель') -or
                        ($_.MediaType -match '(?i)802\.11|wireless|bluetooth|wwan|mobile|wlan|беспровод|блютуз|виртуал|туннель') -or
                        ($_.Name -match '(?i)wi-fi|wifi|wlan|wireless|bluetooth|vpn|virtual|hyper-v|vmware|vbox|vmnet|loopback|tap|tun|беспровод|вай-фай|вайфай|блютуз|виртуал|туннель|точка-сеть') -or
                        ($_.InterfaceDescription -match '(?i)wi-fi|wifi|wireless|wlan|bluetooth|wwan|vpn|virtual|hyper-v|vmware|virtualbox|vbox|vmnet|vethernet|loopback|tap|tun|беспровод|вай-фай|вайфай|блютуз|виртуал|туннель|точка-сеть')
        $notWireless = -not $wirelessLike
        $statusUp = ($_.Status -eq 'Up')
        $ethernetLike = ($_.PhysicalMediaType -match '802\.3') -or ($_.MediaType -match '802\.3') -or
                        ($_.PhysicalMediaType -match '(?i)^unspecified$|unknown') -or (-not $_.PhysicalMediaType)
        return ($statusUp -and $notWireless -and $ethernetLike)
    }
    $list = @()
    foreach ($adapter in $adapters) {
        $info = Get-IPv4InfoForIndex -Index ([int]$adapter.ifIndex)
        if ($null -eq $info) { continue }
        $info.Name = [string]$adapter.Name
        $info.Description = [string]$adapter.InterfaceDescription
        $list += $info
    }
    return $list
}

function Get-NetshIPv4Config {
    param([Parameter(Mandatory = $true)][string]$Name)
    $cfg = @(& netsh interface ipv4 show config "name=$Name" 2>$null)
    $ip = ''
    $prefix = 0
    $mask = ''
    $gateway = ''
    $dhcp = '0'

    $ipLine = $cfg | Where-Object {
        $t = [string]$_
        ($t -match '\d+\.\d+\.\d+\.\d+') -and
        ($t -notmatch '(?i)mask|маск|gateway|шлюз|dns|dhcp|wins|netbios|broadcast')
    } | Select-Object -First 1
    if ($null -ne $ipLine -and ([string]$ipLine) -match '(\d+\.\d+\.\d+\.\d+)') { $ip = $Matches[1] }
    if (-not $ip) { return $null }

    $prefixLine = $cfg | Where-Object { [string]$_ -match '/\s*(\d+)' } | Select-Object -First 1
    if ($null -ne $prefixLine -and ([string]$prefixLine) -match '/\s*(\d+)') {
        $prefix = [int]$Matches[1]
    }
    $maskLine = $cfg | Where-Object {
        $t = [string]$_
        ($t -match '(?i)mask|маск') -and ($t -match '(\d+\.\d+\.\d+\.\d+)')
    } | Select-Object -First 1
    if ($null -ne $maskLine -and ([string]$maskLine) -match '(\d+\.\d+\.\d+\.\d+)') {
        $mask = $Matches[1]
    }
    if ($prefix -le 0 -and $mask) {
        try { $prefix = Convert-MaskToPrefix $mask } catch { $prefix = 0 }
    } elseif ($prefix -gt 0 -and -not $mask) {
        $mask = Convert-PrefixToMask $prefix
    }
    if ($prefix -le 0 -or -not $mask) { return $null }

    $gwLine = $cfg | Where-Object {
        $t = [string]$_
        ($t -match '(?i)gateway|шлюз') -and ($t -match '(\d+\.\d+\.\d+\.\d+)')
    } | Select-Object -First 1
    if ($null -ne $gwLine -and ([string]$gwLine) -match '(\d+\.\d+\.\d+\.\d+)') {
        $gateway = $Matches[1]
    }

    foreach ($line in $cfg) {
        $t = [string]$line
        if ($t -match '(?i)DHCP' -and $t -match ':\s*(.+)$') {
            $value = $Matches[1].Trim()
            if ($value -match '(?i)^(yes|true|1|да|вкл)') { $dhcp = '1' }
            break
        }
    }

    return [pscustomobject]@{
        IPAddress = $ip
        Prefix = $prefix
        Mask = $mask
        Gateway = $gateway
        DHCP = $dhcp
    }
}

function Get-DotNetEthernetMap {
    $map = @{}
    $ok = $false
    try {
        $allowedTypes = @('Ethernet', 'Ethernet3Megabit', 'FastEthernetT', 'FastEthernetFx', 'GigabitEthernet')
        foreach ($ni in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
            if ($ni.OperationalStatus -ne [System.Net.NetworkInformation.OperationalStatus]::Up) { continue }
            if ($allowedTypes -notcontains [string]$ni.NetworkInterfaceType) { continue }
            $text = ([string]$ni.Name) + ' ' + ([string]$ni.Description)
            if ($text -match '(?i)wi-fi|wifi|wireless|wlan|802\.11|bluetooth|vpn|virtual|hyper-v|vmware|virtualbox|vbox|vmnet|vethernet|loopback|tap|tun|wwan|mobile|беспровод|вай-фай|вайфай|блютуз|виртуал|туннель|точка-сеть') { continue }
            $v4 = $ni.GetIPProperties().GetIPv4Properties()
            if ($null -ne $v4) { $map[[int]$v4.Index] = $ni }
        }
        $ok = $true
    } catch { }
    return [pscustomobject]@{ Ok = $ok; Map = $map }
}

function Get-DotNetInterfaceByIndex {
    param([Parameter(Mandatory = $true)][int]$Index)
    foreach ($ni in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
        try {
            $v4 = $ni.GetIPProperties().GetIPv4Properties()
            if ($null -ne $v4 -and [int]$v4.Index -eq $Index) { return $ni }
        } catch { }
    }
    return $null
}

function Enable-DhcpOnInterface {
    param(
        [Parameter(Mandatory = $true)][int]$Index,
        [string]$Name = ''
    )
    if (Get-Command Get-NetIPInterface -ErrorAction SilentlyContinue) {
        $ipIf = Get-NetIPInterface -InterfaceIndex $Index -AddressFamily IPv4 -ErrorAction SilentlyContinue
        $changed = $false
        if ($null -eq $ipIf -or [string]$ipIf.Dhcp -ne 'Enabled') {
            Write-Host '[INFO] Переключение выбранного Ethernet-адаптера на DHCP...'
            Get-NetRoute -InterfaceIndex $Index -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
                Remove-NetRoute -Confirm:$false -ErrorAction SilentlyContinue
            Get-NetIPAddress -InterfaceIndex $Index -AddressFamily IPv4 -ErrorAction SilentlyContinue |
                Remove-NetIPAddress -Confirm:$false -ErrorAction SilentlyContinue
            Set-NetIPInterface -InterfaceIndex $Index -AddressFamily IPv4 -Dhcp Enabled -ErrorAction Stop
            $changed = $true
        }
        $dnsReset = $false
        if (Get-Command Set-DnsClientServerAddress -ErrorAction SilentlyContinue) {
            try {
                Set-DnsClientServerAddress -InterfaceIndex $Index -ResetServerAddresses -ErrorAction Stop
                $dnsReset = $true
            } catch { }
        }
        if (-not $dnsReset -and $Name) {
            & netsh interface ipv4 set dnsservers "name=$Name" source=dhcp | Out-Null
        }
        return $changed
    }
    if ($Name) {
        & netsh interface ipv4 set address "name=$Name" source=dhcp | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'netsh не смог включить DHCP на выбранном адаптере.' }
        & netsh interface ipv4 set dnsservers "name=$Name" source=dhcp | Out-Null
        return $true
    }
    throw 'Не удалось переключить выбранный адаптер на DHCP.'
}

function Get-CandidatesWithNetsh {
    $ifOut = & netsh interface ipv4 show interfaces 2>$null
    $routeOut = & route print -4 0.0.0.0 2>$null
    $dotNet = Get-DotNetEthernetMap
    $defaults = @()
    foreach ($line in @($routeOut)) {
        if ($line -match '^\s*0\.0\.0\.0\s+0\.0\.0\.0\s+(\d+\.\d+\.\d+\.\d+)\s+(\d+\.\d+\.\d+\.\d+)\s+(\d+)') {
            $defaults += [pscustomobject]@{
                Gateway = $Matches[1]
                InterfaceIp = $Matches[2]
                Metric = [int]$Matches[3]
            }
        }
    }
    $list = @()
    foreach ($line in @($ifOut)) {
        if ($line -notmatch '^\s*(\d+)\s+\d+\s+\d+\s+(\S+)\s+(.+?)\s*$') { continue }
        $idx = [int]$Matches[1]
        $state = $Matches[2]
        $name = $Matches[3].Trim()
        if ($dotNet.Ok) {
            # DotNet map already excludes non-Ethernet/virtual types and non-Up interfaces.
            if (-not $dotNet.Map.ContainsKey($idx)) { continue }
        } else {
            if ($state -match '(?i)^disconnected|отключ|не подключ|недоступ') { continue }
            if ($name -match '(?i)loopback|pseudo|isatap|teredo|wi-fi|wifi|wireless|wlan|bluetooth|блютуз|vpn|virtual|виртуал|hyper-v|vmware|virtualbox|vbox|vmnet|vethernet|tap|tun|беспровод|вай-фай|вайфай|туннель|точка-сеть') { continue }
        }
        $cfg = Get-NetshIPv4Config -Name $name
        if ($null -eq $cfg) { continue }
        $rt = $defaults | Where-Object { $_.InterfaceIp -eq $cfg.IPAddress } | Sort-Object Metric | Select-Object -First 1
        if ($null -eq $rt) { continue }
        $description = 'netsh fallback'
        if ($dotNet.Ok -and $dotNet.Map.ContainsKey($idx)) {
            $description = [string]$dotNet.Map[$idx].Description
        }
        $list += [pscustomobject]@{
            Name = $name
            Index = $idx
            IPAddress = $cfg.IPAddress
            Prefix = $cfg.Prefix
            Mask = $cfg.Mask
            Gateway = [string]$rt.Gateway
            DHCP = $cfg.DHCP
            Description = $description
        }
    }
    return $list
}

function Get-EthernetCandidates {
    if (Get-Command Get-NetAdapter -ErrorAction SilentlyContinue) {
        $primary = @()
        try { $primary = @(Get-CandidatesWithNetAdapter) } catch { $primary = @() }
        if ($primary.Count -gt 0) { return $primary }
    }
    return @(Get-CandidatesWithNetsh)
}

function Select-Candidate {
    param([Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Candidates)
    if ($Candidates.Count -eq 0) {
        Write-Host '[ОШИБКА] Не найдено активных физических Ethernet-адаптеров с IPv4 и шлюзом.' -ForegroundColor Red
        exit 1
    }
    if ($Candidates.Count -eq 1) { return $Candidates[0] }

    Write-Host 'Найдено несколько активных Ethernet-адаптеров:' -ForegroundColor Yellow
    for ($i = 0; $i -lt $Candidates.Count; $i++) {
        $c = $Candidates[$i]
        Write-Host ("  [{0}] {1} | IP {2}/{3} | шлюз {4} | {5}" -f ($i + 1), $c.Name, $c.IPAddress, $c.Prefix, $c.Gateway, $c.Description)
    }
    $number = 0
    do {
        $answer = Read-Host ("Выберите адаптер номером 1..{0}" -f $Candidates.Count)
        $parsed = [int]::TryParse([string]$answer, [ref]$number)
        $valid = $parsed -and $number -ge 1 -and $number -le $Candidates.Count
        if (-not $valid) {
            Write-Host '[ОШИБКА] Некорректный номер адаптера.' -ForegroundColor Yellow
        }
    } while (-not $valid)
    return $Candidates[$number - 1]
}

try {
    switch ($Mode) {
        'detect' {
            $candidates = @(Get-EthernetCandidates)
            $selected = Select-Candidate -Candidates $candidates
            $reachable = Test-RouterReachable -Address $selected.Gateway
            $result = [ordered]@{
                ADAPTER_NAME = $selected.Name
                IF_INDEX = $selected.Index
                IPV4 = $selected.IPAddress
                MASK = $selected.Mask
                PREFIX = $selected.Prefix
                GATEWAY = $selected.Gateway
                ROUTER_IP = $selected.Gateway
                DHCP = $selected.DHCP
                ROUTER_REACHABLE = if ($reachable) { '1' } else { '0' }
            }
            if ($OutputFile) { Write-ResultFile -Path $OutputFile -Values $result }
            if (-not $reachable) {
                Write-Host ("[ОШИБКА] Шлюз/роутер {0} не отвечает через адаптер {1}." -f $selected.Gateway, $selected.Name) -ForegroundColor Red
                exit 1
            }
            Write-Host ("[OK] Адаптер: {0}; IP: {1}/{2}; роутер: {3}; DHCP: {4}" -f $selected.Name, $selected.IPAddress, $selected.Prefix, $selected.Gateway, $selected.DHCP)
            exit 0
        }

        'set-static' {
            if (-not $IP -or -not $Gateway -or -not $DNS) { throw 'Не указаны IP, шлюз или DNS для статической настройки.' }
            if ($Prefix -le 0) { $Prefix = Convert-MaskToPrefix $Mask }
            $useCmdlets = $null -ne (Get-Command Get-NetAdapter -ErrorAction SilentlyContinue)
            if ($useCmdlets) {
                if ($InterfaceIndex -le 0) { throw 'Не задан InterfaceIndex.' }
                try {
                    Set-NetIPInterface -InterfaceIndex $InterfaceIndex -AddressFamily IPv4 -Dhcp Disabled -ErrorAction SilentlyContinue
                    Get-NetRoute -InterfaceIndex $InterfaceIndex -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
                        Remove-NetRoute -Confirm:$false -ErrorAction SilentlyContinue
                    Get-NetIPAddress -InterfaceIndex $InterfaceIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue |
                        Remove-NetIPAddress -Confirm:$false -ErrorAction SilentlyContinue
                    New-NetIPAddress -InterfaceIndex $InterfaceIndex -IPAddress $IP -PrefixLength $Prefix -DefaultGateway $Gateway -ErrorAction Stop | Out-Null
                    Set-DnsClientServerAddress -InterfaceIndex $InterfaceIndex -ServerAddresses $DNS -ErrorAction Stop
                } catch {
                    try { Set-NetIPInterface -InterfaceIndex $InterfaceIndex -AddressFamily IPv4 -Dhcp Enabled -ErrorAction SilentlyContinue } catch { }
                    throw
                }
            } else {
                if (-not $InterfaceName) { throw 'Не задано имя Ethernet-адаптера для netsh fallback.' }
                & netsh interface ipv4 set address "name=$InterfaceName" source=static "address=$IP" "mask=$Mask" "gateway=$Gateway" | Out-Null
                if ($LASTEXITCODE -ne 0) { throw 'netsh не смог назначить статический IP.' }
                & netsh interface ipv4 set dnsservers "name=$InterfaceName" source=static "address=$DNS" register=primary validate=no | Out-Null
                if ($LASTEXITCODE -ne 0) { throw 'netsh не смог назначить DNS.' }
            }
            Write-Host ("[OK] Статическая настройка применена: {0} {1} шлюз {2} DNS {3}" -f $IP, $Mask, $Gateway, $DNS)
            exit 0
        }

        'verify-static' {
            if ($Prefix -le 0) { $Prefix = Convert-MaskToPrefix $Mask }
            $verified = $false
            if (Get-Command Get-NetIPAddress -ErrorAction SilentlyContinue) {
                $addr = Get-NetIPAddress -InterfaceIndex $InterfaceIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue |
                    Where-Object { $_.IPAddress -eq $IP -and [int]$_.PrefixLength -eq $Prefix } |
                    Select-Object -First 1
                $route = Get-NetRoute -InterfaceIndex $InterfaceIndex -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
                    Where-Object { $_.NextHop -eq $Gateway } |
                    Select-Object -First 1
                $dnsInfo = Get-DnsClientServerAddress -InterfaceIndex $InterfaceIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue
                $dnsOk = $false
                if ($null -ne $dnsInfo) {
                    foreach ($server in @($dnsInfo.ServerAddresses)) {
                        if ([string]$server -eq $DNS) { $dnsOk = $true; break }
                    }
                }
                if ($null -ne $addr -and $null -ne $route -and $dnsOk) { $verified = $true }
            } else {
                if (-not $InterfaceName) { throw 'Не задано имя адаптера для проверки через netsh.' }
                $cfg = (& netsh interface ipv4 show config name="$InterfaceName" 2>$null) -join "`n"
                if ($cfg.Contains($IP) -and $cfg.Contains($Mask) -and $cfg.Contains($Gateway) -and $cfg.Contains($DNS)) {
                    $verified = $true
                }
            }
            if (-not $verified) {
                Write-Host '[ОШИБКА] Статические IP/маска/шлюз/DNS не подтверждены на выбранном адаптере.' -ForegroundColor Red
                exit 1
            }
            if (-not (Wait-RouterReachable -Address $Gateway -TimeoutSec $TimeoutSec -PollSec $PollSec)) {
                Write-Host ("[ОШИБКА] Роутер {0} недоступен после применения статических настроек." -f $Gateway) -ForegroundColor Red
                exit 1
            }
            Write-Host ("[OK] Проверено: {0}/{1}, шлюз {2}, DNS {3}, роутер доступен." -f $IP, $Prefix, $Gateway, $DNS)
            exit 0
        }

        'wait-link' {
            $deadline = (Get-Date).AddSeconds($TimeoutSec)
            while ((Get-Date) -lt $deadline) {
                if (Get-Command Get-NetAdapter -ErrorAction SilentlyContinue) {
                    $adapter = Get-NetAdapter -InterfaceIndex $InterfaceIndex -ErrorAction SilentlyContinue
                    if ($null -ne $adapter -and $adapter.Status -eq 'Up') {
                        Write-Host ("[OK] Ethernet-адаптер {0} активен." -f $adapter.Name)
                        exit 0
                    }
                } else {
                    $ni = $null
                    if ($InterfaceIndex -gt 0) {
                        $ni = Get-DotNetInterfaceByIndex -Index $InterfaceIndex
                    }
                    if ($null -eq $ni -and $InterfaceName) {
                        $ni = [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() |
                            Where-Object { $_.Name -eq $InterfaceName } |
                            Select-Object -First 1
                    }
                    if ($null -ne $ni -and $ni.OperationalStatus -eq [System.Net.NetworkInformation.OperationalStatus]::Up) {
                        Write-Host ("[OK] Ethernet-адаптер {0} активен." -f $ni.Name)
                        exit 0
                    }
                }
                Start-Sleep -Seconds $PollSec
            }
            Write-Host ("[ОШИБКА] Ethernet-адаптер не восстановил соединение за {0} с." -f $TimeoutSec) -ForegroundColor Red
            exit 1
        }

        'reset-dhcp' {
            $deadline = (Get-Date).AddSeconds($TimeoutSec)
            $nextRenew = Get-Date
            $dhcpPrepared = $false
            $useCmdlets = $null -ne (Get-Command Get-NetAdapter -ErrorAction SilentlyContinue)
            $adapterName = $InterfaceName
            $targetProvided = -not [string]::IsNullOrWhiteSpace($TargetIP)
            if ($targetProvided -and [string]::IsNullOrWhiteSpace($TargetMask)) {
                throw 'Для проверки целевой подсети нужен TargetMask.'
            }
            if (-not $adapterName -and $useCmdlets) {
                $a = Get-NetAdapter -InterfaceIndex $InterfaceIndex -ErrorAction SilentlyContinue
                if ($null -ne $a) { $adapterName = [string]$a.Name }
            }
            if (-not $adapterName -and -not $useCmdlets) {
                $ni = Get-DotNetInterfaceByIndex -Index $InterfaceIndex
                if ($null -ne $ni) { $adapterName = [string]$ni.Name }
            }
            if (-not $adapterName) { throw 'Не удалось определить имя выбранного Ethernet-адаптера для DHCP.' }

            while ((Get-Date) -lt $deadline) {
                $linkUp = $false
                if ($useCmdlets) {
                    $adapter = Get-NetAdapter -InterfaceIndex $InterfaceIndex -ErrorAction SilentlyContinue
                    if ($null -ne $adapter -and $adapter.Status -eq 'Up') {
                        $linkUp = $true
                        $adapterName = [string]$adapter.Name
                    }
                } else {
                    $ni = Get-DotNetInterfaceByIndex -Index $InterfaceIndex
                    if ($null -ne $ni -and $ni.OperationalStatus -eq [System.Net.NetworkInformation.OperationalStatus]::Up) {
                        $linkUp = $true
                        $adapterName = [string]$ni.Name
                    }
                }

                if ($linkUp) {
                    if (-not $dhcpPrepared) {
                        Enable-DhcpOnInterface -Index $InterfaceIndex -Name $adapterName | Out-Null
                        & ipconfig.exe /release $adapterName | Out-Null
                        $nextRenew = Get-Date
                        $dhcpPrepared = $true
                    }
                    if ((Get-Date) -ge $nextRenew) {
                        & ipconfig.exe /renew $adapterName | Out-Null
                        $nextRenew = (Get-Date).AddSeconds([Math]::Max(10, $PollSec * 2))
                    }

                    $currentIp = ''
                    $currentPrefix = 0
                    $currentMask = ''
                    $currentGateway = ''
                    if ($useCmdlets) {
                        $ipObj = Get-NetIPAddress -InterfaceIndex $InterfaceIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue |
                            Where-Object { $_.IPAddress -notlike '169.254.*' } |
                            Select-Object -First 1
                        if ($null -ne $ipObj) {
                            $currentIp = [string]$ipObj.IPAddress
                            $currentPrefix = [int]$ipObj.PrefixLength
                            $currentMask = Convert-PrefixToMask $currentPrefix
                            $route = Get-NetRoute -InterfaceIndex $InterfaceIndex -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
                                Sort-Object { $_.RouteMetric + $_.InterfaceMetric } |
                                Select-Object -First 1
                            if ($null -ne $route) { $currentGateway = [string]$route.NextHop }
                        }
                    } else {
                        $cfg = Get-NetshIPv4Config -Name $adapterName
                        if ($null -ne $cfg) {
                            $currentIp = [string]$cfg.IPAddress
                            $currentPrefix = [int]$cfg.Prefix
                            $currentMask = [string]$cfg.Mask
                            $currentGateway = [string]$cfg.Gateway
                        }
                    }

                    if ($currentIp -and $currentMask -and $currentGateway) {
                        $ok = $false
                        if ($targetProvided) {
                            if ((Test-SameSubnet -Address1 $currentIp -Mask1 $currentMask -Address2 $TargetIP -Mask2 $TargetMask) -and ($currentGateway -eq $TargetIP)) {
                                if (Test-RouterReachable -Address $TargetIP) { $ok = $true }
                            }
                        } else {
                            if (Test-RouterReachable -Address $currentGateway) { $ok = $true }
                        }
                        if ($ok) {
                            $result = [ordered]@{
                                IPV4 = $currentIp
                                MASK = $currentMask
                                PREFIX = $currentPrefix
                                GATEWAY = $currentGateway
                                ROUTER_IP = $currentGateway
                                DHCP = '1'
                            }
                            if ($OutputFile) { Write-ResultFile -Path $OutputFile -Values $result }
                            Write-Host ("[OK] DHCP: {0}/{1}; шлюз {2} доступен." -f $currentIp, $currentPrefix, $currentGateway)
                            exit 0
                        }
                    }
                }
                Start-Sleep -Seconds $PollSec
            }
            if ($targetProvided) {
                Write-Host ("[ОШИБКА] Не удалось получить DHCP-адрес в целевой подсети и проверить {0} за {1} с." -f $TargetIP, $TimeoutSec) -ForegroundColor Red
            } else {
                Write-Host ("[ОШИБКА] Не удалось получить DHCP-настройки и проверить шлюз за {0} с." -f $TimeoutSec) -ForegroundColor Red
            }
            exit 1
        }

        'renew-dhcp' {
            $deadline = (Get-Date).AddSeconds($TimeoutSec)
            $nextRenew = Get-Date
            $dhcpPrepared = $false
            $useCmdlets = $null -ne (Get-Command Get-NetAdapter -ErrorAction SilentlyContinue)
            $adapterName = $InterfaceName
            if (-not $adapterName -and $useCmdlets) {
                $a = Get-NetAdapter -InterfaceIndex $InterfaceIndex -ErrorAction SilentlyContinue
                if ($null -ne $a) { $adapterName = [string]$a.Name }
            }
            if (-not $adapterName -and -not $useCmdlets) {
                $ni = Get-DotNetInterfaceByIndex -Index $InterfaceIndex
                if ($null -ne $ni) { $adapterName = [string]$ni.Name }
            }
            if (-not $adapterName) { throw 'Не удалось определить имя выбранного Ethernet-адаптера для DHCP.' }

            while ((Get-Date) -lt $deadline) {
                $linkUp = $false
                if ($useCmdlets) {
                    $adapter = Get-NetAdapter -InterfaceIndex $InterfaceIndex -ErrorAction SilentlyContinue
                    if ($null -ne $adapter -and $adapter.Status -eq 'Up') {
                        $linkUp = $true
                        $adapterName = [string]$adapter.Name
                    }
                } else {
                    $ni = Get-DotNetInterfaceByIndex -Index $InterfaceIndex
                    if ($null -ne $ni -and $ni.OperationalStatus -eq [System.Net.NetworkInformation.OperationalStatus]::Up) {
                        $linkUp = $true
                        $adapterName = [string]$ni.Name
                    }
                }

                if ($linkUp) {
                    if (-not $dhcpPrepared) {
                        if (Enable-DhcpOnInterface -Index $InterfaceIndex -Name $adapterName) {
                            $nextRenew = Get-Date
                        }
                        $dhcpPrepared = $true
                    }
                    if ((Get-Date) -ge $nextRenew) {
                        & ipconfig.exe /renew $adapterName | Out-Null
                        $nextRenew = (Get-Date).AddSeconds([Math]::Max(10, $PollSec * 2))
                    }

                    $currentIp = ''
                    $currentPrefix = 0
                    $currentMask = ''
                    $routeOk = $false
                    if ($useCmdlets) {
                        $ipObj = Get-NetIPAddress -InterfaceIndex $InterfaceIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue |
                            Where-Object { $_.IPAddress -notlike '169.254.*' } |
                            Select-Object -First 1
                        if ($null -ne $ipObj) {
                            $currentIp = [string]$ipObj.IPAddress
                            $currentPrefix = [int]$ipObj.PrefixLength
                            $currentMask = Convert-PrefixToMask $currentPrefix
                            $route = Get-NetRoute -InterfaceIndex $InterfaceIndex -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
                                Where-Object { $_.NextHop -eq $TargetIP } |
                                Select-Object -First 1
                            $routeOk = ($null -ne $route)
                        }
                    } else {
                        $cfg = Get-NetshIPv4Config -Name $adapterName
                        if ($null -ne $cfg) {
                            $currentIp = [string]$cfg.IPAddress
                            $currentPrefix = [int]$cfg.Prefix
                            $currentMask = [string]$cfg.Mask
                            $routeOk = ($cfg.Gateway -eq $TargetIP -or [string]::IsNullOrEmpty($cfg.Gateway))
                        }
                    }

                    if ($currentIp -and $currentMask) {
                        if (Test-SameSubnet -Address1 $currentIp -Mask1 $currentMask -Address2 $TargetIP -Mask2 $TargetMask) {
                            if ($routeOk -and (Test-RouterReachable -Address $TargetIP)) {
                                $result = [ordered]@{
                                    IPV4 = $currentIp
                                    MASK = $currentMask
                                    PREFIX = $currentPrefix
                                    GATEWAY = $TargetIP
                                    ROUTER_IP = $TargetIP
                                    DHCP = '1'
                                }
                                if ($OutputFile) { Write-ResultFile -Path $OutputFile -Values $result }
                                Write-Host ("[OK] DHCP: {0}/{1}; роутер {2} доступен." -f $currentIp, $currentPrefix, $TargetIP)
                                exit 0
                            }
                        }
                    }
                }
                Start-Sleep -Seconds $PollSec
            }
            Write-Host ("[ОШИБКА] Не удалось получить адрес в целевой подсети и проверить {0} за {1} с." -f $TargetIP, $TimeoutSec) -ForegroundColor Red
            exit 1
        }

        'is-target-subnet' {
            if (-not $IP -or -not $Mask -or -not $TargetIP -or -not $TargetMask) { throw 'Недостаточно параметров для сравнения подсетей.' }
            if (Test-SameSubnet -Address1 $IP -Mask1 $Mask -Address2 $TargetIP -Mask2 $TargetMask) {
                if ($IP -eq $TargetIP) { exit 0 }
                exit 2
            }
            exit 1
        }

        'test-router' {
            if (-not $TargetIP) { throw 'Не указан TargetIP.' }
            if (Wait-RouterReachable -Address $TargetIP -TimeoutSec $TimeoutSec -PollSec $PollSec) { exit 0 }
            exit 1
        }

        'test-web' {
            if (-not $TargetIP) { throw 'Не указан TargetIP.' }
            $deadline = (Get-Date).AddSeconds($TimeoutSec)
            while ($true) {
                if (Test-WebReachable -Address $TargetIP) { exit 0 }
                if ((Get-Date) -ge $deadline) { exit 1 }
                Start-Sleep -Seconds ([Math]::Max(1, $PollSec))
            }
        }
    }
} catch {
    Write-Host ('[ОШИБКА] ' + $_.Exception.Message) -ForegroundColor Red
    exit 1
}

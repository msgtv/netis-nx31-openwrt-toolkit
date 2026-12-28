param(
    [Parameter(Mandatory = $true)][string]$SecretFile,
    [Parameter(Mandatory = $true)][string]$NetScript,
    [Parameter(Mandatory = $true)][string]$SshExe,
    [Parameter(Mandatory = $true)][string]$InterfaceName,
    [Parameter(Mandatory = $true)][int]$InterfaceIndex,
    [int]$SshPort = 22,
    [int]$SshConnectTimeout = 5,
    [int]$PollSec = 5,
    [int]$DhcpTimeout = 180,
    [int]$RouterReadyTimeout = 180,
    [Parameter(Mandatory = $true)][string]$PostLanIp,
    [string]$PostLanMask = '255.255.255.0',
    [int]$PostLanPrefix = 24
)

$ErrorActionPreference = 'Stop'

function Write-Step {
    param([string]$Message)
    Write-Host ''
    Write-Host ('─' * 64) -ForegroundColor Magenta
    Write-Host ('  ЭТАП   ' + $Message) -ForegroundColor Magenta
    Write-Host ('─' * 64) -ForegroundColor Magenta
}

function Write-Ok {
    param([string]$Message)
    Write-Host ('  ГОТОВО    ' + $Message) -ForegroundColor Green
}

function Write-Warn {
    param([string]$Message)
    Write-Host ('  ВНИМАНИЕ  ' + $Message) -ForegroundColor Yellow
}

function Write-Err {
    param([string]$Message)
    Write-Host ('┌─ ОШИБКА ' + ('─' * 53) + '┐') -ForegroundColor Red
    Write-Host ('│ ' + $Message) -ForegroundColor Red
    Write-Host ('└' + ('─' * 62) + '┘') -ForegroundColor Red
}

function ConvertTo-ShQuoted {
    param([AllowEmptyString()][string]$Text)
    if ($null -eq $Text) { $Text = '' }
    return "'" + $Text.Replace("'", "'\''") + "'"
}

function Quote-WinArg {
    param([AllowEmptyString()][string]$Value)
    if ($null -eq $Value -or $Value.Length -eq 0) { return '""' }
    if ($Value -notmatch '[\s"]') { return $Value }
    $escaped = $Value -replace '(\\*)"', '$1$1\"'
    $escaped = $escaped -replace '(\\+)$', '$1$1'
    return '"' + $escaped + '"'
}

function Read-PostFlashSecret {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) {
        throw 'Защищённый файл параметров Wi-Fi и подписки не найден. Запускайте через netis_nx31_full_setup.bat.'
    }
    $utf8 = [System.Text.Encoding]::UTF8
    $encrypted = [System.IO.File]::ReadAllText($Path, $utf8)
    $secure = ConvertTo-SecureString -String $encrypted
    $bstr = [IntPtr]::Zero
    $json = ''
    try {
        $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
        $encoded = [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
        $plainBytes = [Convert]::FromBase64String($encoded)
        $json = [System.Text.Encoding]::UTF8.GetString($plainBytes)
        [Array]::Clear($plainBytes, 0, $plainBytes.Length)
        $encoded = $null
    } finally {
        if ($bstr -ne [IntPtr]::Zero) {
            [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
        }
        $secure.Dispose()
    }
    $payload = $json | ConvertFrom-Json
    $json = $null
    $wifiName = [string]$payload.wifi_name
    $wifiPass = [string]$payload.wifi_pass
    $subLink = [string]$payload.sub_link
    if (-not $wifiName -or -not $wifiPass -or -not $subLink) {
        throw 'В защищённом файле отсутствуют обязательные параметры postflash.'
    }
    if ($wifiName.IndexOfAny([char[]]@(13, 10)) -ge 0 -or $wifiPass.IndexOfAny([char[]]@(13, 10)) -ge 0 -or $subLink.IndexOfAny([char[]]@(13, 10)) -ge 0) {
        throw 'Параметры postflash содержат недопустимые переводы строк.'
    }
    if ([System.Text.Encoding]::UTF8.GetByteCount($wifiName + '-5G') -gt 32) {
        throw 'Имя Wi-Fi с суффиксом -5G длиннее 32 байт.'
    }
    if ($wifiPass.Length -lt 8 -or $wifiPass.Length -gt 63) {
        throw 'Пароль Wi-Fi должен быть длиной от 8 до 63 символов.'
    }
    if ($subLink -notmatch '^https?://' -or $subLink -match '\s') {
        throw 'Ссылка подписки имеет недопустимый формат.'
    }
    return [pscustomobject]@{
        WifiName = $wifiName
        WifiPass = $wifiPass
        SubLink = $subLink
    }
}

function Invoke-OpenSsh {
    param(
        [Parameter(Mandatory = $true)][string]$HostAddress,
        [Parameter(Mandatory = $true)][string]$Command,
        [string]$StdInText = $null,
        [int]$TimeoutSec = 30
    )
    $argList = New-Object System.Collections.Generic.List[string]
    $argList.Add('-o'); $argList.Add('BatchMode=yes')
    $argList.Add('-o'); $argList.Add('PasswordAuthentication=no')
    $argList.Add('-o'); $argList.Add('KbdInteractiveAuthentication=no')
    $argList.Add('-o'); $argList.Add('StrictHostKeyChecking=accept-new')
    $argList.Add('-o'); $argList.Add('UserKnownHostsFile=NUL')
    $argList.Add('-o'); $argList.Add(('ConnectTimeout={0}' -f [Math]::Max(1, $SshConnectTimeout)))
    $argList.Add('-p'); $argList.Add([string]$SshPort)
    $argList.Add(('root@{0}' -f $HostAddress))
    $argList.Add($Command)
    $argLine = ($argList | ForEach-Object { Quote-WinArg $_ }) -join ' '

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $SshExe
    $psi.Arguments = $argLine
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = New-Object System.Text.UTF8Encoding($false)
    $psi.StandardErrorEncoding = New-Object System.Text.UTF8Encoding($false)

    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi
    [void]$proc.Start()
    $outTask = $proc.StandardOutput.ReadToEndAsync()
    $errTask = $proc.StandardError.ReadToEndAsync()

    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $writer = New-Object System.IO.StreamWriter($proc.StandardInput.BaseStream, $utf8NoBom)
    if ($null -ne $StdInText) {
        $writer.Write($StdInText)
    }
    $writer.Flush()
    $writer.Close()

    $timedOut = $false
    if ($TimeoutSec -gt 0) {
        if (-not $proc.WaitForExit($TimeoutSec * 1000)) {
            $timedOut = $true
            try { $proc.Kill() } catch { }
        }
    } else {
        $proc.WaitForExit()
    }
    $stdout = ''
    $stderr = ''
    try { $stdout = $outTask.Result } catch { }
    try { $stderr = $errTask.Result } catch { }
    $exitCode = 124
    if (-not $timedOut) { $exitCode = $proc.ExitCode }
    $proc.Dispose()
    return [pscustomobject]@{
        ExitCode = $exitCode
        StdOut = $stdout
        StdErr = $stderr
        TimedOut = $timedOut
    }
}

function Invoke-RootScript {
    param(
        [Parameter(Mandatory = $true)][string]$Target,
        [Parameter(Mandatory = $true)][string]$ScriptText,
        [int]$TimeoutSec = 300
    )
    $remotePath = '/tmp/nx31_postflash_' + [Guid]::NewGuid().ToString('N') + '.sh'
    $createCommand = 'umask 077; cat > ' + $remotePath
    $normalizedText = [regex]::Replace($ScriptText, "`r?`n", "`n")
    $created = Invoke-OpenSsh -HostAddress $Target -Command $createCommand -StdInText ($normalizedText + "`n") -TimeoutSec 30
    if ($created.ExitCode -ne 0) {
        $detail = (($created.StdErr + ' ' + $created.StdOut) -replace '\s+', ' ').Trim()
        throw ('Не удалось создать временный скрипт на роутере: ' + $detail)
    }
    try {
        return Invoke-OpenSsh -HostAddress $Target -Command ('sh ' + $remotePath + ' </dev/null') -TimeoutSec $TimeoutSec
    } finally {
        try {
            $null = Invoke-OpenSsh -HostAddress $Target -Command ('rm -f ' + $remotePath) -TimeoutSec 15
        } catch { }
    }
}

function Invoke-NetReset {
    param(
        [string]$TargetIp = '',
        [string]$TargetMask = ''
    )
    $outFile = Join-Path $env:TEMP ('netis_nx31_postdhcp_' + [Guid]::NewGuid().ToString('N') + '.txt')
    if (Test-Path -LiteralPath $outFile) { Remove-Item -LiteralPath $outFile -Force -ErrorAction SilentlyContinue }
    try {
        $netArgs = @(
            '-NoProfile', '-ExecutionPolicy', 'Bypass',
            '-File', $NetScript,
            '-Mode', 'reset-dhcp',
            '-InterfaceName', $InterfaceName,
            '-InterfaceIndex', [string]$InterfaceIndex,
            '-TimeoutSec', [string]$DhcpTimeout,
            '-PollSec', [string]$PollSec,
            '-OutputFile', $outFile
        )
        if ($TargetIp) {
            $netArgs += @('-TargetIP', $TargetIp, '-TargetMask', $TargetMask)
        }
        & powershell.exe @netArgs
        if ($LASTEXITCODE -ne 0) {
            throw ('net.ps1 reset-dhcp завершился с кодом {0}.' -f $LASTEXITCODE)
        }
        if (-not (Test-Path -LiteralPath $outFile)) {
            throw 'net.ps1 reset-dhcp не создал файл результата DHCP.'
        }
        $values = @{}
        $enc = [System.Text.Encoding]::GetEncoding(866)
        foreach ($line in [System.IO.File]::ReadAllLines($outFile, $enc)) {
            $idx = $line.IndexOf('=')
            if ($idx -gt 0) {
                $values[$line.Substring(0, $idx)] = $line.Substring($idx + 1)
            }
        }
        if (-not $values.ContainsKey('IPV4') -or -not $values.ContainsKey('GATEWAY') -or -not $values['GATEWAY']) {
            throw 'В результате DHCP не получены IPv4 или шлюз.'
        }
        return [pscustomobject]@{
            IPV4 = $values['IPV4']
            MASK = $values['MASK']
            PREFIX = $values['PREFIX']
            GATEWAY = $values['GATEWAY']
        }
    } finally {
        if (Test-Path -LiteralPath $outFile) {
            Remove-Item -LiteralPath $outFile -Force -ErrorAction SilentlyContinue
        }
    }
}

function Wait-RootSsh {
    param(
        [Parameter(Mandatory = $true)][string]$Target,
        [int]$WaitSeconds = 180
    )
    $deadline = (Get-Date).AddSeconds([Math]::Max(10, $WaitSeconds))
    $lastError = ''
    while ((Get-Date) -lt $deadline) {
        $result = Invoke-OpenSsh -HostAddress $Target -Command 'echo nx31-ssh-ok' -TimeoutSec ([Math]::Max(8, $SshConnectTimeout + 5))
        if ($result.ExitCode -eq 0 -and $result.StdOut -match 'nx31-ssh-ok') {
            return
        }
        $lastError = (($result.StdErr + ' ' + $result.StdOut) -replace '\s+', ' ').Trim()
        if ($lastError -match '(?i)permission denied|host key verification failed') {
            throw ('SSH root без пароля отклонён на {0}: {1}' -f $Target, $lastError)
        }
        Start-Sleep -Seconds ([Math]::Max(1, $PollSec))
    }
    throw ('SSH root без пароля на {0} не стал доступен за {1} с. Последняя ошибка: {2}' -f $Target, $WaitSeconds, $lastError)
}

function Wait-RouterInternet {
    param(
        [Parameter(Mandatory = $true)][string]$Target,
        [int]$WaitSeconds = 180
    )
    $deadline = (Get-Date).AddSeconds([Math]::Max(15, $WaitSeconds))
    $checkCommand = 'wget -q -T 8 -O /dev/null https://raw.githubusercontent.com/itdoginfo/podkop/refs/heads/main/install.sh'
    while ((Get-Date) -lt $deadline) {
        $result = Invoke-OpenSsh -HostAddress $Target -Command $checkCommand -TimeoutSec 20
        if ($result.ExitCode -eq 0) {
            return
        }
        Start-Sleep -Seconds ([Math]::Max(1, $PollSec))
    }
    throw ('Интернет на роутере {0} не подтверждён за {1} с. Проверьте подключение WAN-кабеля.' -f $Target, $WaitSeconds)
}

function Get-SanitizedText {
    param(
        [string]$Text,
        [string[]]$Secrets
    )
    if ([string]::IsNullOrEmpty($Text)) { return '' }
    foreach ($s in $Secrets) {
        if (-not [string]::IsNullOrEmpty($s)) {
            $Text = $Text.Replace($s, '***')
        }
    }
    $lines = $Text -split "`r?`n"
    $safeLines = New-Object System.Collections.Generic.List[string]
    foreach ($line in $lines) {
        if ($line -match '(?i)(?:vless|vmess|ssr?|trojan|hysteria2?|hy2|socks[45]?|wireguard|wg)://') {
            $safeLines.Add('***')
        } else {
            $safeLines.Add($line)
        }
    }
    $result = ($safeLines -join [Environment]::NewLine).Trim()
    if ($result.Length -gt 6000) {
        $result = $result.Substring($result.Length - 6000)
    }
    return $result
}

function Show-RemoteOutput {
    param(
        $Result,
        [string[]]$Secrets,
        [switch]$Quiet
    )
    if ($Quiet) { return }
    $out = Get-SanitizedText -Text ([string]$Result.StdOut) -Secrets $Secrets
    $err = Get-SanitizedText -Text ([string]$Result.StdErr) -Secrets $Secrets
    if ($out) { Write-Host $out }
    if ($err) { Write-Host $err -ForegroundColor DarkYellow }
}

function Get-RemoteFailure {
    param(
        $Result,
        [string[]]$Secrets
    )
    $out = Get-SanitizedText -Text ([string]$Result.StdOut) -Secrets $Secrets
    $err = Get-SanitizedText -Text ([string]$Result.StdErr) -Secrets $Secrets
    $combined = (($err + "`n" + $out) -replace '\s+', ' ').Trim()
    if ($combined.Length -gt 1200) {
        $combined = $combined.Substring($combined.Length - 1200)
    }
    return $combined
}

$exitCode = 1
try {
    $secret = Read-PostFlashSecret -Path $SecretFile
    $logSecrets = @($secret.WifiPass, $secret.SubLink)

    Write-Step 'Сброс сетевых настроек ПК на автоматический DHCP...'
    $dhcp = Invoke-NetReset
    $gateway = $dhcp.GATEWAY
    Write-Ok ('ПК получил DHCP-адрес {0}/{1}, шлюз {2}.' -f $dhcp.IPV4, $dhcp.PREFIX, $gateway)

    Write-Step ('Ожидание SSH root без пароля на {0}...' -f $gateway)
    Wait-RootSsh -Target $gateway -WaitSeconds $RouterReadyTimeout
    Write-Ok ('SSH root без пароля доступен на {0}.' -f $gateway)

    Write-Step ('Установка LAN {0}/{1} через UCI...' -f $PostLanIp, $PostLanPrefix)
    $setLanScript = @'
set -e
uci set network.lan.ipaddr=__LAN_IP__
uci set network.lan.netmask=__LAN_MASK__
uci commit network
(sleep 2; /etc/init.d/network reload) >/dev/null 2>&1 &
exit 0
'@
    $setLanScript = $setLanScript.Replace('__LAN_IP__', (ConvertTo-ShQuoted $PostLanIp)).Replace('__LAN_MASK__', (ConvertTo-ShQuoted $PostLanMask))
    $result = Invoke-RootScript -Target $gateway -ScriptText $setLanScript -TimeoutSec 60
    if ($result.ExitCode -ne 0) {
        throw ('Не удалось применить LAN-настройки: ' + (Get-RemoteFailure -Result $result -Secrets $logSecrets))
    }

    Write-Step ('Переподключение ПК на DHCP в подсети {0}/{1}...' -f $PostLanIp, $PostLanPrefix)
    $dhcp = Invoke-NetReset -TargetIp $PostLanIp -TargetMask $PostLanMask
    $gateway = $PostLanIp
    Write-Ok ('ПК получил DHCP-адрес {0}/{1}, шлюз {2}.' -f $dhcp.IPV4, $dhcp.PREFIX, $gateway)

    Write-Step ('Ожидание SSH root без пароля на {0}...' -f $gateway)
    Wait-RootSsh -Target $gateway -WaitSeconds $RouterReadyTimeout
    Write-Ok ('SSH root без пароля доступен на {0}.' -f $gateway)

    Write-Host ''
    Write-Host 'Подключите роутер к интернет и нажмите продолжить (Enter)...' -ForegroundColor Yellow
    $null = Read-Host
    Write-Step 'Проверка доступа в интернет с роутера...'
    Wait-RouterInternet -Target $gateway -WaitSeconds $RouterReadyTimeout
    Write-Ok 'Доступ в интернет с роутера подтверждён.'

    Write-Step 'Установка пакета luci-i18n-base-ru...'
    $packageScript = @'
set -e
if command -v apk >/dev/null 2>&1; then
  apk update
  apk add luci-i18n-base-ru
else
  opkg update
  opkg install luci-i18n-base-ru
fi
'@
    $result = Invoke-RootScript -Target $gateway -ScriptText $packageScript -TimeoutSec 600
    Show-RemoteOutput -Result $result -Secrets $logSecrets
    if ($result.ExitCode -ne 0) {
        throw ('Не удалось установить luci-i18n-base-ru: ' + (Get-RemoteFailure -Result $result -Secrets $logSecrets))
    }
    Write-Ok 'Пакет luci-i18n-base-ru установлен.'

    Write-Step 'Настройка Wi-Fi 2.4 ГГц и 5 ГГц...'
    $wifiScriptTemplate = @'
set -e
WIFI_NAME=__WIFI_NAME__
WIFI_PASS=__WIFI_PASS__
uci -q get wireless.radio0 >/dev/null 2>&1 || uci set wireless.radio0='wifi-device'
uci set wireless.radio0.type='mac80211'
uci set wireless.radio0.path='platform/soc/18000000.wifi'
uci set wireless.radio0.band='2g'
uci set wireless.radio0.channel='auto'
uci set wireless.radio0.htmode='HE40'
uci set wireless.radio0.country='RU'
uci set wireless.radio0.cell_density='0'
uci set wireless.radio0.disabled='0'
uci -q get wireless.default_radio0 >/dev/null 2>&1 || uci set wireless.default_radio0='wifi-iface'
uci set wireless.default_radio0.device='radio0'
uci set wireless.default_radio0.network='lan'
uci set wireless.default_radio0.mode='ap'
uci set wireless.default_radio0.ssid="$WIFI_NAME"
uci set wireless.default_radio0.encryption='psk2'
uci set wireless.default_radio0.disabled='0'
uci set wireless.default_radio0.key="$WIFI_PASS"
uci set wireless.default_radio0.ocv='0'
uci -q get wireless.radio1 >/dev/null 2>&1 || uci set wireless.radio1='wifi-device'
uci set wireless.radio1.type='mac80211'
uci set wireless.radio1.path='platform/soc/18000000.wifi+1'
uci set wireless.radio1.band='5g'
uci set wireless.radio1.channel='auto'
uci set wireless.radio1.htmode='HE80'
uci set wireless.radio1.country='RU'
uci set wireless.radio1.cell_density='0'
uci set wireless.radio1.disabled='0'
uci -q get wireless.default_radio1 >/dev/null 2>&1 || uci set wireless.default_radio1='wifi-iface'
uci set wireless.default_radio1.device='radio1'
uci set wireless.default_radio1.network='lan'
uci set wireless.default_radio1.mode='ap'
uci set wireless.default_radio1.ssid="${WIFI_NAME}-5G"
uci set wireless.default_radio1.encryption='psk2'
uci set wireless.default_radio1.disabled='0'
uci set wireless.default_radio1.key="$WIFI_PASS"
uci set wireless.default_radio1.ocv='0'
uci commit wireless
wifi reload
'@
    $wifiScript = $wifiScriptTemplate.Replace('__WIFI_NAME__', (ConvertTo-ShQuoted $secret.WifiName)).Replace('__WIFI_PASS__', (ConvertTo-ShQuoted $secret.WifiPass))
    $result = Invoke-RootScript -Target $gateway -ScriptText $wifiScript -TimeoutSec 120
    Show-RemoteOutput -Result $result -Secrets $logSecrets
    if ($result.ExitCode -ne 0) {
        throw ('Не удалось настроить Wi-Fi: ' + (Get-RemoteFailure -Result $result -Secrets $logSecrets))
    }
    Write-Ok 'Wi-Fi настроен.'

    Write-Step 'Установка podkop...'
    $podkopInstallScript = @'
set -e
trap 'rm -f /tmp/podkop-install.sh' 0
wget -O /tmp/podkop-install.sh https://raw.githubusercontent.com/itdoginfo/podkop/refs/heads/main/install.sh
chmod +x /tmp/podkop-install.sh
printf 'y\ny\ny\ny\ny\ny\ny\ny\ny\ny\n' | sh /tmp/podkop-install.sh
'@
    $result = Invoke-RootScript -Target $gateway -ScriptText $podkopInstallScript -TimeoutSec 900
    Show-RemoteOutput -Result $result -Secrets $logSecrets
    if ($result.ExitCode -ne 0) {
        throw ('Не удалось установить podkop: ' + (Get-RemoteFailure -Result $result -Secrets $logSecrets))
    }
    Write-Ok 'Podkop установлен.'

    Write-Step 'Применение настроек podkop...'
    $podkopConfigScript = @'
set -e
uci -q get podkop.settings >/dev/null 2>&1 || uci set podkop.settings='settings'
uci set podkop.settings.dns_type='doh'
uci set podkop.settings.dns_server='9.9.9.9'
uci set podkop.settings.bootstrap_dns_server='9.9.9.11'
uci set podkop.settings.dns_rewrite_ttl='60'
uci set podkop.settings.enable_output_network_interface='0'
uci set podkop.settings.enable_badwan_interface_monitoring='0'
uci set podkop.settings.enable_yacd='0'
uci set podkop.settings.disable_quic='0'
uci set podkop.settings.update_interval='1d'
uci set podkop.settings.download_lists_via_proxy='0'
uci set podkop.settings.dont_touch_dhcp='1'
uci set podkop.settings.config_path='/etc/sing-box/config.json'
uci set podkop.settings.cache_path='/tmp/sing-box/cache.db'
uci set podkop.settings.log_level='warn'
uci set podkop.settings.exclude_ntp='0'
uci set podkop.settings.shutdown_correctly='0'
uci set podkop.settings.source_network_interfaces='br-lan'
uci set podkop.settings.enable_yacd_wan_access='0'
uci -q get podkop.main >/dev/null 2>&1 || uci set podkop.main='section'
uci set podkop.main.connection_type='proxy'
uci set podkop.main.proxy_config_type='urltest'
uci set podkop.main.enable_udp_over_tcp='0'
uci set podkop.main.urltest_check_interval='3m'
uci set podkop.main.urltest_tolerance='50'
uci set podkop.main.urltest_testing_url='https://cp.cloudflare.com/generate_204'
uci set podkop.main.user_domain_list_type='disabled'
uci set podkop.main.user_subnet_list_type='disabled'
uci set podkop.main.mixed_proxy_enabled='0'
uci set podkop.main.resolve_real_ip_for_routing='0'
uci -q delete podkop.main.remote_domain_lists || true
uci add_list podkop.main.remote_domain_lists='https://raw.githubusercontent.com/msgtv/podkop-allow-lists/refs/heads/main/domains.txt'
uci -q delete podkop.main.remote_subnet_lists || true
uci add_list podkop.main.remote_subnet_lists='https://raw.githubusercontent.com/msgtv/podkop-allow-lists/refs/heads/main/subnets.txt'
uci -q delete podkop.main.community_lists || true
uci add_list podkop.main.community_lists='russia_inside'
uci add_list podkop.main.community_lists='twitter'
uci add_list podkop.main.community_lists='telegram'
uci add_list podkop.main.community_lists='meta'
uci add_list podkop.main.community_lists='cloudflare'
uci set podkop.main.urltest_proxy_links=''
uci commit podkop
'@
    $result = Invoke-RootScript -Target $gateway -ScriptText $podkopConfigScript -TimeoutSec 120
    Show-RemoteOutput -Result $result -Secrets $logSecrets
    if ($result.ExitCode -ne 0) {
        throw ('Не удалось применить настройки podkop: ' + (Get-RemoteFailure -Result $result -Secrets $logSecrets))
    }
    Write-Ok 'Настройки podkop применены.'

    Write-Step 'Сохранение ссылки подписки и установка updater...'
    $updaterScriptTemplate = @'
set -e
umask 077
trap 'rm -f /tmp/nx31_updater_install.sh' 0
printf '%s\n' __SUB_LINK__ > /root/sub_link
chmod 600 /root/sub_link
wget -O /tmp/nx31_updater_install.sh https://raw.githubusercontent.com/msgtv/podkop_urltest_proxy_links_updater/refs/heads/main/install.sh
chmod +x /tmp/nx31_updater_install.sh
/tmp/nx31_updater_install.sh /root/sub_link
if [ -f /etc/podkop_urltest_proxy_links_updater/sub_link ]; then
  chmod 600 /etc/podkop_urltest_proxy_links_updater/sub_link
fi
'@
    $updaterScript = $updaterScriptTemplate.Replace('__SUB_LINK__', (ConvertTo-ShQuoted $secret.SubLink))
    $result = Invoke-RootScript -Target $gateway -ScriptText $updaterScript -TimeoutSec 600
    Show-RemoteOutput -Result $result -Secrets $logSecrets
    if ($result.ExitCode -ne 0) {
        throw ('Не удалось установить updater подписки: ' + (Get-RemoteFailure -Result $result -Secrets $logSecrets))
    }
    Write-Ok 'Updater подписки установлен, первичное обновление выполнено.'

    Write-Step 'Применение настроек dnsmasq...'
    $dnsmasqScript = @'
set -e
uci set dhcp.@dnsmasq[0].noresolv='1'
uci set dhcp.@dnsmasq[0].cachesize='0'
uci -q delete dhcp.@dnsmasq[0].server || true
uci add_list dhcp.@dnsmasq[0].server='127.0.0.42'
uci add_list dhcp.@dnsmasq[0].server='/*.ufanet.ru/79.140.16.5'
uci commit dhcp
/etc/init.d/dnsmasq restart
'@
    $result = Invoke-RootScript -Target $gateway -ScriptText $dnsmasqScript -TimeoutSec 120
    Show-RemoteOutput -Result $result -Secrets $logSecrets
    if ($result.ExitCode -ne 0) {
        throw ('Не удалось применить настройки dnsmasq: ' + (Get-RemoteFailure -Result $result -Secrets $logSecrets))
    }
    Write-Ok 'Настройки dnsmasq применены.'

    Write-Step 'Установка пароля пользователя root (финальный шаг)...'
    $rootPasswordScript = @'
set -e
printf 'root\nroot\n' | passwd root
if ! awk -F: '$1=="root" {print $2}' /etc/shadow | grep -q '^\$'; then
  echo 'Не удалось подтвердить установку хеша пароля root.' >&2
  exit 1
fi
'@
    $result = Invoke-RootScript -Target $gateway -ScriptText $rootPasswordScript -TimeoutSec 60
    if ($result.ExitCode -ne 0) {
        throw ('Не удалось установить пароль root: ' + (Get-RemoteFailure -Result $result -Secrets $logSecrets))
    }
    $passwordlessCheck = Invoke-OpenSsh -HostAddress $gateway -Command 'echo nx31-ssh-open' -TimeoutSec 15
    if ($passwordlessCheck.ExitCode -eq 0) {
        throw 'Пароль root установлен, но вход SSH root без пароля всё ещё разрешён.'
    }
    Write-Ok 'Пароль пользователя root установлен, вход SSH без пароля закрыт.'

    Write-Ok ('Postflash-настройка OpenWrt завершена. Роутер доступен по адресу {0}.' -f $gateway)
    $exitCode = 0
} catch {
    Write-Err $_.Exception.Message
    $exitCode = 1
} finally {
    if ($SecretFile -and (Test-Path -LiteralPath $SecretFile)) {
        Remove-Item -LiteralPath $SecretFile -Force -ErrorAction SilentlyContinue
    }
}
exit $exitCode

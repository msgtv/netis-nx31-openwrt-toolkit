param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('postflash', 'lan', 'wifi', 'russian', 'podkop', 'set-root')]
    [string]$Action
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\common\openwrt_remote.ps1')

$script:AllSecrets = New-Object System.Collections.Generic.List[string]

function Add-LogSecret {
    param([string]$Value)
    if (-not [string]::IsNullOrEmpty($Value)) {
        $script:AllSecrets.Add($Value)
    }
}

function Get-RequiredSecret {
    param(
        [Parameter(Mandatory = $true)][string]$EnvName,
        [Parameter(Mandatory = $true)][string]$Label
    )
    $path = Get-NxEnv $EnvName
    if (-not $path) {
        throw ('Не запрошен секрет: {0} ({1}).' -f $Label, $EnvName)
    }
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw ('Защищённый файл секрета не найден: {0}.' -f $Label)
    }
    return $path
}

function Get-WifiEnabledFlags {
    $enable2 = (Get-NxEnv 'CFG_WIFI_2G_ENABLED' '0') -eq '1'
    $enable5 = (Get-NxEnv 'CFG_WIFI_5G_ENABLED' '0') -eq '1'
    return [pscustomobject]@{ Enable2G = $enable2; Enable5G = $enable5; Any = ($enable2 -or $enable5) }
}

function Install-RussianLanguage {
    Write-Step 'Установка пакета luci-i18n-base-ru...'
    $packageScript = @'
set -e
if [ -r /etc/openwrt_release ]; then
  . /etc/openwrt_release
  echo "OpenWrt: ${DISTRIB_DESCRIPTION:-unknown}"
fi
if command -v apk >/dev/null 2>&1; then
  MANAGER=apk
elif command -v opkg >/dev/null 2>&1; then
  MANAGER=opkg
else
  echo 'Не найден пакетный менеджер apk/opkg.' >&2
  exit 1
fi
echo "Package manager: $MANAGER"
if [ "$MANAGER" = "apk" ]; then
  if apk info -e luci-i18n-base-ru >/dev/null 2>&1; then
    echo 'Package luci-i18n-base-ru already installed.'
  else
    apk update
    apk add luci-i18n-base-ru
  fi
  apk info -e luci-i18n-base-ru >/dev/null 2>&1 || { echo 'Package verification failed.' >&2; exit 1; }
else
  if opkg status luci-i18n-base-ru 2>/dev/null | grep -q '^Status:.*installed'; then
    echo 'Package luci-i18n-base-ru already installed.'
  else
    opkg update
    opkg install luci-i18n-base-ru
  fi
  opkg status luci-i18n-base-ru 2>/dev/null | grep -q '^Status:.*installed' || { echo 'Package verification failed.' >&2; exit 1; }
fi
'@
    $result = Invoke-RootScript -Target $script:NxRemoteHost -ScriptText $packageScript -TimeoutSec 600
    Show-RemoteOutput -Result $result -Secrets $script:AllSecrets.ToArray()
    if ($result.ExitCode -ne 0) {
        throw ('Не удалось установить luci-i18n-base-ru: ' + (Get-RemoteFailure -Result $result -Secrets $script:AllSecrets.ToArray()))
    }
    Write-Ok 'Пакет luci-i18n-base-ru установлен и подтверждён.'
    Write-Host 'Выбор языка LuCI: System -> Language and Style -> Language -> Русский -> Save & Apply.' -ForegroundColor Cyan
    Write-NxLog 'INFO' 'Инструкция: System -> Language and Style -> Language -> Русский -> Save & Apply.'
}

function Set-WifiSettings {
    param([Parameter(Mandatory = $true)][string]$WifiSecretFile)
    $flags = Get-WifiEnabledFlags
    if (-not $flags.Any) {
        Write-Warn 'Wi-Fi отключён в конфигурации; настройки радиомодулей не изменяются.'
        return
    }
    $wifiName = Get-NxEnv 'CFG_WIFI_SSID'
    $encryption = Get-NxEnv 'CFG_WIFI_ENCRYPTION'
    if (-not $wifiName -or ($encryption -ne 'psk2' -and $encryption -ne 'sae-mixed')) {
        throw 'Некорректные параметры CFG_WIFI_SSID/CFG_WIFI_ENCRYPTION.'
    }
    $wifiPass = Read-NxDpapiSecret -Path $WifiSecretFile
    Add-LogSecret $wifiPass
    if ($wifiPass.Length -lt 8 -or $wifiPass.Length -gt 63 -or $wifiPass.IndexOfAny([char[]]@(13, 10)) -ge 0) {
        throw 'Пароль Wi-Fi должен быть длиной 8-63 символа и не содержать переводы строк.'
    }

    Write-Step 'Настройка Wi-Fi 2.4 ГГц и 5 ГГц...'
    $wifiScriptTemplate = @'
set -e
WIFI_NAME=__WIFI_NAME__
WIFI_PASS=__WIFI_PASS__
ENCRYPTION=__ENCRYPTION__
ENABLE_2G=__ENABLE_2G__
ENABLE_5G=__ENABLE_5G__

if [ "$ENABLE_2G" = "1" ]; then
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
  uci set wireless.default_radio0.encryption="$ENCRYPTION"
  uci set wireless.default_radio0.disabled='0'
  uci set wireless.default_radio0.key="$WIFI_PASS"
  uci set wireless.default_radio0.ocv='0'
fi

if [ "$ENABLE_5G" = "1" ]; then
  SSID_5G="${WIFI_NAME}-5G"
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
  uci set wireless.default_radio1.ssid="$SSID_5G"
  uci set wireless.default_radio1.encryption="$ENCRYPTION"
  uci set wireless.default_radio1.disabled='0'
  uci set wireless.default_radio1.key="$WIFI_PASS"
  uci set wireless.default_radio1.ocv='0'
fi

uci commit wireless

if [ "$ENABLE_2G" = "1" ]; then
  [ "$(uci -q get wireless.default_radio0.ssid)" = "$WIFI_NAME" ]
  [ "$(uci -q get wireless.default_radio0.encryption)" = "$ENCRYPTION" ]
  [ "$(uci -q get wireless.default_radio0.key)" = "$WIFI_PASS" ]
  [ "$(uci -q get wireless.radio0.disabled)" = "0" ]
fi
if [ "$ENABLE_5G" = "1" ]; then
  [ "$(uci -q get wireless.default_radio1.ssid)" = "${WIFI_NAME}-5G" ]
  [ "$(uci -q get wireless.default_radio1.encryption)" = "$ENCRYPTION" ]
  [ "$(uci -q get wireless.default_radio1.key)" = "$WIFI_PASS" ]
  [ "$(uci -q get wireless.radio1.disabled)" = "0" ]
fi

wifi reload
echo 'Wireless configuration committed and reloaded.'
'@
    $wifiScript = $wifiScriptTemplate.Replace('__WIFI_NAME__', (ConvertTo-ShQuoted $wifiName))
    $wifiScript = $wifiScript.Replace('__WIFI_PASS__', (ConvertTo-ShQuoted $wifiPass))
    $wifiScript = $wifiScript.Replace('__ENCRYPTION__', (ConvertTo-ShQuoted $encryption))
    $wifiScript = $wifiScript.Replace('__ENABLE_2G__', $(if ($flags.Enable2G) { "'1'" } else { "'0'" }))
    $wifiScript = $wifiScript.Replace('__ENABLE_5G__', $(if ($flags.Enable5G) { "'1'" } else { "'0'" }))
    $result = Invoke-RootScript -Target $script:NxRemoteHost -ScriptText $wifiScript -TimeoutSec 120
    Show-RemoteOutput -Result $result -Secrets $script:AllSecrets.ToArray()
    if ($result.ExitCode -ne 0) {
        throw ('Не удалось настроить Wi-Fi: ' + (Get-RemoteFailure -Result $result -Secrets $script:AllSecrets.ToArray()))
    }
    Write-Ok ('Wi-Fi настроен: 2.4 ГГц={0}, 5 ГГц={1}, шифрование {2}.' -f $(if ($flags.Enable2G) { 'вкл' } else { 'выкл' }), $(if ($flags.Enable5G) { 'вкл' } else { 'выкл' }), $encryption)
}

function Install-Podkop {
    param([Parameter(Mandatory = $true)][string]$SubSecretFile)
    $subLink = Read-NxDpapiSecret -Path $SubSecretFile
    Add-LogSecret $subLink
    if ($subLink.IndexOfAny([char[]]@(13, 10)) -ge 0 -or $subLink -match '\s') {
        throw 'Ссылка подписки содержит недопустимые символы.'
    }

    Write-Step 'Проверка версии OpenWrt, архитектуры и установка Podkop...'
    $podkopInstallScript = @'
set -e
if [ -r /etc/openwrt_release ]; then
  . /etc/openwrt_release
  echo "OpenWrt: ${DISTRIB_DESCRIPTION:-unknown}"
fi
echo "Architecture: $(uname -m)"
trap 'rm -f /tmp/podkop-install.sh' 0
if [ -x /etc/init.d/podkop ] || command -v podkop >/dev/null 2>&1; then
  echo 'Podkop already installed; install script skipped.'
else
  wget -O /tmp/podkop-install.sh https://raw.githubusercontent.com/itdoginfo/podkop/refs/heads/main/install.sh
  chmod +x /tmp/podkop-install.sh
  printf 'y\ny\ny\ny\ny\ny\ny\ny\ny\ny\n' | sh /tmp/podkop-install.sh
fi
if [ ! -x /etc/init.d/podkop ] && ! command -v podkop >/dev/null 2>&1; then
  echo 'Podkop installation was not confirmed.' >&2
  exit 1
fi
'@
    $result = Invoke-RootScript -Target $script:NxRemoteHost -ScriptText $podkopInstallScript -TimeoutSec 900
    Show-RemoteOutput -Result $result -Secrets $script:AllSecrets.ToArray()
    if ($result.ExitCode -ne 0) {
        throw ('Не удалось установить podkop: ' + (Get-RemoteFailure -Result $result -Secrets $script:AllSecrets.ToArray()))
    }
    Write-Ok 'Podkop установлен или уже присутствует.'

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
    $result = Invoke-RootScript -Target $script:NxRemoteHost -ScriptText $podkopConfigScript -TimeoutSec 120
    Show-RemoteOutput -Result $result -Secrets $script:AllSecrets.ToArray()
    if ($result.ExitCode -ne 0) {
        throw ('Не удалось применить настройки podkop: ' + (Get-RemoteFailure -Result $result -Secrets $script:AllSecrets.ToArray()))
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
    $updaterScript = $updaterScriptTemplate.Replace('__SUB_LINK__', (ConvertTo-ShQuoted $subLink))
    $result = Invoke-RootScript -Target $script:NxRemoteHost -ScriptText $updaterScript -TimeoutSec 600
    Show-RemoteOutput -Result $result -Secrets $script:AllSecrets.ToArray()
    if ($result.ExitCode -ne 0) {
        throw ('Не удалось установить updater подписки: ' + (Get-RemoteFailure -Result $result -Secrets $script:AllSecrets.ToArray()))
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
    $result = Invoke-RootScript -Target $script:NxRemoteHost -ScriptText $dnsmasqScript -TimeoutSec 120
    Show-RemoteOutput -Result $result -Secrets $script:AllSecrets.ToArray()
    if ($result.ExitCode -ne 0) {
        throw ('Не удалось применить настройки dnsmasq: ' + (Get-RemoteFailure -Result $result -Secrets $script:AllSecrets.ToArray()))
    }
    Write-Ok 'Настройки dnsmasq применены.'

    Write-Step 'Проверка конфигурации Podkop и DNS...'
    $verifyScript = @'
set -e
[ "$(uci -q get podkop.settings.dns_type)" = "doh" ]
[ "$(uci -q get dhcp.@dnsmasq[0].noresolv)" = "1" ]
uci -q get dhcp.@dnsmasq[0].server | grep -q '127.0.0.42'
[ -f /root/sub_link ]
ls -ld /root/sub_link | grep -q '^-rw-------'
if command -v pidof >/dev/null 2>&1; then
  pidof dnsmasq >/dev/null
fi
if [ -x /etc/init.d/podkop ] || command -v podkop >/dev/null 2>&1; then
  echo 'Podkop installation confirmed.'
else
  echo 'Podkop installation not found; проверьте установленный пакет.' >&2
  exit 1
fi
echo 'Podkop UCI и dnsmasq проверены.'
'@
    $result = Invoke-RootScript -Target $script:NxRemoteHost -ScriptText $verifyScript -TimeoutSec 120
    Show-RemoteOutput -Result $result -Secrets $script:AllSecrets.ToArray()
    if ($result.ExitCode -ne 0) {
        throw ('Проверка Podkop/DNS не пройдена: ' + (Get-RemoteFailure -Result $result -Secrets $script:AllSecrets.ToArray()))
    }
    Write-Ok 'Конфигурация Podkop и DNS проверены.'
}

function Set-LanConfiguration {
    param(
        [Parameter(Mandatory = $true)][string]$LanIp,
        [Parameter(Mandatory = $true)][string]$LanMask,
        [Parameter(Mandatory = $true)][int]$LanPrefix,
        [Parameter(Mandatory = $true)][bool]$DhcpEnabled
    )
    Write-Step ('Установка LAN {0}/{1} через UCI (DHCP: {2})...' -f $LanIp, $LanPrefix, $(if ($DhcpEnabled) { 'включён' } else { 'выключен' }))
    $setLanScriptTemplate = @'
set -e
LAN_IP=__LAN_IP__
LAN_MASK=__LAN_MASK__
DHCP_ENABLED=__DHCP_ENABLED__
uci set network.lan.ipaddr="$LAN_IP"
uci set network.lan.netmask="$LAN_MASK"
uci commit network
if [ "$DHCP_ENABLED" = "1" ]; then
  if uci -q get dhcp.lan >/dev/null 2>&1; then
    uci set dhcp.lan.ignore='0'
  else
    uci set dhcp.lan='dhcp'
    uci set dhcp.lan.interface='lan'
    uci set dhcp.lan.ignore='0'
  fi
else
  if uci -q get dhcp.lan >/dev/null 2>&1; then
    uci set dhcp.lan.ignore='1'
  fi
fi
uci commit dhcp
[ "$(uci -q get network.lan.ipaddr)" = "$LAN_IP" ]
[ "$(uci -q get network.lan.netmask)" = "$LAN_MASK" ]
(sleep 2; /etc/init.d/network reload) >/dev/null 2>&1 &
exit 0
'@
    $setLanScript = $setLanScriptTemplate.Replace('__LAN_IP__', (ConvertTo-ShQuoted $LanIp))
    $setLanScript = $setLanScript.Replace('__LAN_MASK__', (ConvertTo-ShQuoted $LanMask))
    $setLanScript = $setLanScript.Replace('__DHCP_ENABLED__', $(if ($DhcpEnabled) { "'1'" } else { "'0'" }))
    $result = Invoke-RootScript -Target $script:NxRemoteHost -ScriptText $setLanScript -TimeoutSec 60
    Show-RemoteOutput -Result $result -Secrets $script:AllSecrets.ToArray()
    if ($result.ExitCode -ne 0) {
        throw ('Не удалось применить LAN-настройки: ' + (Get-RemoteFailure -Result $result -Secrets $script:AllSecrets.ToArray()))
    }
}

function Reconnect-AfterLanChange {
    param(
        [Parameter(Mandatory = $true)][string]$TargetIp,
        [Parameter(Mandatory = $true)][string]$TargetMask,
        [Parameter(Mandatory = $true)][int]$TargetPrefix,
        [Parameter(Mandatory = $true)][bool]$DhcpEnabled,
        [Parameter(Mandatory = $true)][string]$AuthMode,
        [string]$SecretFile = ''
    )
    if ($DhcpEnabled) {
        Write-Step ('Переподключение ПК на DHCP в подсети {0}/{1}...' -f $TargetIp, $TargetPrefix)
        $dhcp = Invoke-NetReset -TargetIp $TargetIp -TargetMask $TargetMask
        Write-Ok ('ПК получил DHCP-адрес {0}/{1}, шлюз {2}.' -f $dhcp.IPV4, $dhcp.PREFIX, $dhcp.GATEWAY)
    } else {
        Write-Step ('Переключение ПК на статический IP в подсети {0}/{1}...' -f $TargetIp, $TargetPrefix)
        $pcIp = Get-NxEnv 'CFG_LAN_PC_STATIC_IP'
        if (-not $pcIp) {
            throw 'Не рассчитан резервный статический IP ПК для LAN.'
        }
        Set-NetStaticPc -IP $pcIp -Mask $TargetMask -Prefix $TargetPrefix -Gateway $TargetIp -DNS $TargetIp
        Write-Ok ('ПК настроен статически: {0}/{1}, шлюз {2}.' -f $pcIp, $TargetPrefix, $TargetIp)
    }
    Write-Step ('Ожидание SSH root на {0}...' -f $TargetIp)
    Wait-RootSsh -Target $TargetIp -AuthMode $AuthMode -SecretFile $SecretFile -WaitSeconds (Get-NxIntEnv 'CFG_ROUTER_READY_TIMEOUT' 180)
    Write-Ok ('SSH root доступен на {0}.' -f $TargetIp)
}

function Set-RootPassword {
    param(
        [Parameter(Mandatory = $true)][string]$HostAddress,
        [Parameter(Mandatory = $true)][string]$RootSecretFile
    )
    $rootPass = Read-NxDpapiSecret -Path $RootSecretFile
    Add-LogSecret $rootPass
    if ($rootPass.Length -lt 8 -or $rootPass.IndexOfAny([char[]]@(13, 10)) -ge 0) {
        throw 'Пароль root должен быть не короче 8 символов и не содержать переводы строк.'
    }
    Write-Step 'Установка пароля пользователя root (финальный шаг)...'
    $rootPasswordScriptTemplate = @'
set -e
NEW_ROOT_PASSWORD=__ROOT_PASSWORD__
printf '%s\n%s\n' "$NEW_ROOT_PASSWORD" "$NEW_ROOT_PASSWORD" | passwd root
if ! awk -F: '$1=="root" {print $2}' /etc/shadow | grep -q '^\$'; then
  echo 'Не удалось подтвердить установку хеша пароля root.' >&2
  exit 1
fi
'@
    $rootPasswordScript = $rootPasswordScriptTemplate.Replace('__ROOT_PASSWORD__', (ConvertTo-ShQuoted $rootPass))
    $rootPass = $null
    $result = Invoke-RootScript -Target $HostAddress -ScriptText $rootPasswordScript -TimeoutSec 60
    Show-RemoteOutput -Result $result -Secrets $script:AllSecrets.ToArray()
    if ($result.ExitCode -ne 0) {
        throw ('Не удалось установить пароль root: ' + (Get-RemoteFailure -Result $result -Secrets $script:AllSecrets.ToArray()))
    }
    $passwordlessCheck = Invoke-OpenSsh -HostAddress $HostAddress -Command 'echo nx31-ssh-open' -TimeoutSec 15 -AuthMode 'open'
    if ($passwordlessCheck.ExitCode -eq 0 -and $passwordlessCheck.StdOut -match 'nx31-ssh-open') {
        throw 'Пароль root установлен, но вход SSH root без пароля всё ещё разрешён.'
    }
    $passwordCheck = Invoke-OpenSsh -HostAddress $HostAddress -Command 'echo nx31-ssh-pass' -TimeoutSec 20 -AuthMode 'password' -SecretFile $RootSecretFile
    if ($passwordCheck.ExitCode -ne 0 -or $passwordCheck.StdOut -notmatch 'nx31-ssh-pass') {
        $detail = Get-RemoteFailure -Result $passwordCheck -Secrets $script:AllSecrets.ToArray()
        throw ('Пароль root установлен, но вход по новому паролю не подтверждён: ' + $detail)
    }
    Write-Ok 'Пароль root установлен, вход по новому паролю подтверждён, беспарольный SSH закрыт.'
}

function Invoke-PostflashSetup {
    $postLanIp = Get-NxEnv 'CFG_LAN_IP'
    $postLanMask = Get-NxEnv 'CFG_LAN_MASK'
    $postLanPrefix = Get-NxIntEnv 'CFG_LAN_PREFIX' 0
    $dhcpEnabled = (Get-NxEnv 'CFG_LAN_DHCP_ENABLED' '1') -eq '1'
    if (-not $postLanIp -or -not $postLanMask -or $postLanPrefix -le 0) {
        throw 'Некорректные параметры LAN OpenWrt в конфигурации.'
    }
    $rootSecretFile = Get-RequiredSecret -EnvName 'NETIS_ROOT_SECRET_FILE' -Label 'новый пароль root'
    $flags = Get-WifiEnabledFlags
    $wifiSecretFile = ''
    if ($flags.Any) {
        $wifiSecretFile = Get-RequiredSecret -EnvName 'NETIS_WIFI_SECRET_FILE' -Label 'пароль Wi-Fi'
    }
    $installPodkop = (Get-NxEnv 'CFG_INSTALL_PODKOP' '0') -eq '1'
    $subSecretFile = ''
    if ($installPodkop) {
        $subSecretFile = Get-RequiredSecret -EnvName 'NETIS_SUB_SECRET_FILE' -Label 'ссылка подписки'
    }

    Write-Step 'Сброс сетевых настроек ПК на автоматический DHCP...'
    $dhcp = Invoke-NetReset
    $gateway = $dhcp.GATEWAY
    Write-Ok ('ПК получил DHCP-адрес {0}/{1}, шлюз {2}.' -f $dhcp.IPV4, $dhcp.PREFIX, $gateway)

    Wait-RootSsh -Target $gateway -AuthMode 'open' -WaitSeconds (Get-NxIntEnv 'CFG_ROUTER_READY_TIMEOUT' 180)
    Write-Ok ('SSH root без пароля доступен на {0}.' -f $gateway)

    Set-LanConfiguration -LanIp $postLanIp -LanMask $postLanMask -LanPrefix $postLanPrefix -DhcpEnabled $dhcpEnabled
    Reconnect-AfterLanChange -TargetIp $postLanIp -TargetMask $postLanMask -TargetPrefix $postLanPrefix -DhcpEnabled $dhcpEnabled -AuthMode 'open'
    $gateway = $postLanIp

    Write-Host ''
    Write-Host 'Подключите роутер к интернет и нажмите продолжить (Enter)...' -ForegroundColor Yellow
    $null = Read-Host
    Write-Step 'Проверка доступа в интернет с роутера...'
    Wait-RouterInternet -Target $gateway -WaitSeconds (Get-NxIntEnv 'CFG_ROUTER_READY_TIMEOUT' 180)
    Write-Ok 'Доступ в интернет с роутера подтверждён.'

    if ((Get-NxEnv 'CFG_INSTALL_RUSSIAN' '0') -eq '1') {
        Install-RussianLanguage
    } else {
        Write-Warn 'Русификация отключена в конфигурации; шаг пропущен.'
    }

    if ($flags.Any) {
        Set-WifiSettings -WifiSecretFile $wifiSecretFile
    } else {
        Write-Warn 'Wi-Fi отключён в конфигурации; шаг пропущен.'
    }

    if ($installPodkop) {
        Install-Podkop -SubSecretFile $subSecretFile
    } else {
        Write-Warn 'Podkop отключён в конфигурации; шаг пропущен.'
    }

    Set-RootPassword -HostAddress $gateway -RootSecretFile $rootSecretFile
    Write-Ok ('Postflash-настройка OpenWrt завершена. Роутер доступен по адресу {0}.' -f $gateway)
}

$exitCode = 1
try {
    Write-NxLog 'INFO' ('OpenWrt действие: ' + $Action)
    switch ($Action) {
        'postflash' {
            Invoke-PostflashSetup
        }
        'lan' {
            Initialize-StandaloneRemote
            $targetIp = Get-NxEnv 'CFG_LAN_IP'
            $targetMask = Get-NxEnv 'CFG_LAN_MASK'
            $targetPrefix = Get-NxIntEnv 'CFG_LAN_PREFIX' 0
            $dhcpEnabled = (Get-NxEnv 'CFG_LAN_DHCP_ENABLED' '1') -eq '1'
            $authMode = $script:NxRemoteAuthMode
            $secretFile = $script:NxRemoteSecretFile
            Set-LanConfiguration -LanIp $targetIp -LanMask $targetMask -LanPrefix $targetPrefix -DhcpEnabled $dhcpEnabled
            Reconnect-AfterLanChange -TargetIp $targetIp -TargetMask $targetMask -TargetPrefix $targetPrefix -DhcpEnabled $dhcpEnabled -AuthMode $authMode -SecretFile $secretFile
            Write-Ok ('LAN OpenWrt настроен: {0}/{1}.' -f $targetIp, $targetPrefix)
        }
        'wifi' {
            Initialize-StandaloneRemote
            $wifiSecretFile = Get-RequiredSecret -EnvName 'NETIS_WIFI_SECRET_FILE' -Label 'пароль Wi-Fi'
            Set-WifiSettings -WifiSecretFile $wifiSecretFile
        }
        'russian' {
            Initialize-StandaloneRemote
            Install-RussianLanguage
        }
        'podkop' {
            Initialize-StandaloneRemote
            $subSecretFile = Get-RequiredSecret -EnvName 'NETIS_SUB_SECRET_FILE' -Label 'ссылка подписки'
            Install-Podkop -SubSecretFile $subSecretFile
        }
        'set-root' {
            $hostAddress = Get-NxEnv 'NX_OPENWRT_SSH_HOST'
            if (-not $hostAddress) { throw 'Не определён адрес OpenWrt-роутера.' }
            $rootSecretFile = Get-RequiredSecret -EnvName 'NETIS_ROOT_SECRET_FILE' -Label 'новый пароль root'
            Set-RemoteContext -HostAddress $hostAddress -AuthMode 'open'
            Wait-RootSsh -Target $hostAddress -AuthMode 'open' -WaitSeconds (Get-NxIntEnv 'CFG_ROUTER_READY_TIMEOUT' 180)
            Write-Ok ('SSH root без пароля доступен на {0}.' -f $hostAddress)
            Set-RootPassword -HostAddress $hostAddress -RootSecretFile $rootSecretFile
        }
    }
    $exitCode = 0
} catch {
    $safeMessage = Get-SanitizedText -Text $_.Exception.Message -Secrets $script:AllSecrets.ToArray()
    Write-Err $safeMessage
    $exitCode = 1
} finally {
    $script:AllSecrets.Clear()
}
exit $exitCode

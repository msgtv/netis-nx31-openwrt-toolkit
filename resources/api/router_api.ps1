param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('Check', 'QuickSetup', 'SetLan')]
    [string]$Action
)

# Reverse API integration point for Netis NX31 stock firmware.
#
# Implemented:
#   QuickSetup - initial setup via the router's unauthenticated /ubus endpoint
#                on first boot (initialized=0), reproducing the captured
#                Netis guide request sequence.
#   SetLan     - authenticated change of the LAN subnet and DHCP pool via
#                routerd lan_config_set/lan_config_get. Login uses rkey
#                get_rand_key + AES-128-CBC and rkey.session login.
#   Check      - side-effect-free validation of the environment/configuration
#                required by QuickSetup and SetLan.
#
# The router admin password is read from the DPAPI-encrypted NETIS_SECRET_FILE
# only in memory. The ubus session id is kept in memory only and is never
# logged or written to disk. Passwords and session ids must never be printed.
#
# Readiness contract:
#   CFG_API_READY=0 means the API is not ready; batch callers stop before
#   Quick Setup and SetLan. The presence of this file is NOT proof of readiness.
#   Action Check must return 0 only when all actions are implemented and
#   configured. It has no router side effects. Returning 3 means the API is not
#   implemented or not configured; any other nonzero code means an
#   implementation/configuration error.
#
#   QuickSetup must perform initial setup using CFG_QUICK_* and set the router
#   admin password from the DPAPI secret file in NETIS_SECRET_FILE. Exit 0 only
#   after verified success.
#
#   SetLan applies CFG_PREFLASH_LAN_IP, CFG_PREFLASH_LAN_MASK,
#   CFG_PREFLASH_LAN_PREFIX, CFG_PREFLASH_DHCP_ENABLED and the DHCP pool from
#   CFG_PREFLASH_DHCP_START/END via lan_config_set. The
#   captured API does not accept dhcp_leasetime or dhcp_dns in lan_config_set;
#   the router updates DNS itself and returns the default lease time. External
#   batch scripts wait for link, renew DHCP, verify CFG_PREFLASH_LAN_IP and check SSH.
#
# Available environment inherited from the batch scripts:
#   NET_ROUTER_IP, NET_IPV4, NET_MASK, NET_PREFIX, NET_GATEWAY, NET_DHCP
#   NET_IF_INDEX, NET_ADAPTER_NAME
#   CFG_QUICK_WIFI_SSID (alias CFG_WIFI_SSID), CFG_QUICK_ROUTER_MODE
#   CFG_PREFLASH_LAN_*, CFG_PREFLASH_DHCP_* values
#   CFG_API_READY, CFG_API_MODULE
#   CFG_HTTP_CONNECT_TIMEOUT, CFG_ROUTER_READY_TIMEOUT
#   NETIS_SECRET_FILE - path to a DPAPI-encrypted admin password.
#   NETIS_WIFI_SECRET_FILE - path to a DPAPI-encrypted Wi-Fi password.
#
# Exit codes:
#   0 - action completed and verified (or Check confirmed readiness)
#   3 - Reverse API is not implemented or not configured
#   other nonzero - detailed error diagnostics without passwords/tokens

$ErrorActionPreference = 'Stop'

$UbusSessionId = '00000000000000000000000000000000'
$LoginAesIv = 'poiewjhw49q35j4n'
$script:RpcId = 0

function Add-ApiLog {
    param([string]$Level, [string]$Message)
    $log = [Environment]::GetEnvironmentVariable('NX_SESSION_LOG')
    if ([string]::IsNullOrWhiteSpace($log)) { return }
    try {
        $line = ('{0} [{1}] {2}{3}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message, [Environment]::NewLine)
        [System.IO.File]::AppendAllText($log, $line, [System.Text.Encoding]::GetEncoding(866))
    } catch { }
}

function Write-ApiError {
    param([Parameter(Mandatory = $true)][string]$Message)
    Write-Host ('[ERROR] ' + $Message) -ForegroundColor Red
    Add-ApiLog 'ERROR' $Message
}

function Write-ApiInfo {
    param([Parameter(Mandatory = $true)][string]$Message)
    Write-Host ('[INFO] ' + $Message) -ForegroundColor Cyan
    Add-ApiLog 'INFO' $Message
}

function Write-ApiWarning {
    param([Parameter(Mandatory = $true)][string]$Message)
    Write-Host ('[WARNING] ' + $Message) -ForegroundColor Yellow
    Add-ApiLog 'WARNING' $Message
}

function Get-RequiredEnv {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [switch]$AllowWhitespace
    )
    $value = [Environment]::GetEnvironmentVariable($Name)
    if ($null -eq $value) {
        throw ("Не задана обязательная переменная окружения {0}." -f $Name)
    }
    if (-not $AllowWhitespace -and [string]::IsNullOrWhiteSpace($value)) {
        throw ("Пустое значение обязательной переменной окружения {0}." -f $Name)
    }
    return $value
}

function Get-PositiveIntEnv {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][int]$DefaultValue
    )
    $raw = [Environment]::GetEnvironmentVariable($Name)
    if ([string]::IsNullOrWhiteSpace($raw)) {
        return $DefaultValue
    }
    $parsed = 0
    if (-not [int]::TryParse($raw, [ref]$parsed) -or $parsed -le 0) {
        return $DefaultValue
    }
    return $parsed
}

function ConvertTo-IPv4Number {
    param([Parameter(Mandatory = $true)][string]$Address)
    $ip = $null
    if (-not [System.Net.IPAddress]::TryParse($Address, [ref]$ip) -or
        $ip.AddressFamily -ne [System.Net.Sockets.AddressFamily]::InterNetwork) {
        throw ("Некорректный IPv4-адрес: {0}." -f $Address)
    }
    $bytes = $ip.GetAddressBytes()
    return ([uint64]$bytes[0] * 16777216) + ([uint64]$bytes[1] * 65536) + ([uint64]$bytes[2] * 256) + [uint64]$bytes[3]
}

function Read-AdminPassword {
    param([Parameter(Mandatory = $true)][string]$SecretFile)
    if (-not (Test-Path -LiteralPath $SecretFile -PathType Leaf)) {
        throw 'Файл пароля администратора не найден.'
    }
    $encrypted = [System.IO.File]::ReadAllText($SecretFile, [System.Text.Encoding]::UTF8)
    if ([string]::IsNullOrWhiteSpace($encrypted)) {
        throw 'Файл пароля администратора пуст.'
    }
    $secure = $null
    $bstr = [IntPtr]::Zero
    try {
        $secure = ConvertTo-SecureString -String $encrypted -ErrorAction Stop
        $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
        $plain = [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
        if ([string]::IsNullOrEmpty($plain)) {
            throw 'Не удалось расшифровать пароль администратора.'
        }
        return $plain
    } finally {
        if ($bstr -ne [IntPtr]::Zero) {
            [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
        }
        if ($null -ne $secure) {
            $secure.Dispose()
        }
    }
}

function Get-SetLanSettings {
    $lanIp = Get-RequiredEnv -Name 'CFG_PREFLASH_LAN_IP'
    $lanMask = Get-RequiredEnv -Name 'CFG_PREFLASH_LAN_MASK'
    $prefixRaw = Get-RequiredEnv -Name 'CFG_PREFLASH_LAN_PREFIX'
    $dhcpEnabledRaw = Get-RequiredEnv -Name 'CFG_PREFLASH_DHCP_ENABLED'
    $dhcpStartIp = Get-RequiredEnv -Name 'CFG_PREFLASH_DHCP_START'
    $dhcpEndIp = Get-RequiredEnv -Name 'CFG_PREFLASH_DHCP_END'
    $leaseRaw = Get-RequiredEnv -Name 'CFG_PREFLASH_DHCP_LEASE_MIN'

    $prefix = 0
    if (-not [int]::TryParse($prefixRaw, [ref]$prefix) -or $prefix -lt 0 -or $prefix -gt 32) {
        throw 'CFG_PREFLASH_LAN_PREFIX должен быть числом от 0 до 32.'
    }
    if ($dhcpEnabledRaw -ne '0' -and $dhcpEnabledRaw -ne '1') {
        throw 'CFG_PREFLASH_DHCP_ENABLED должен быть 0 или 1.'
    }
    $leaseMin = 0
    if (-not [int]::TryParse($leaseRaw, [ref]$leaseMin) -or $leaseMin -le 0) {
        throw 'CFG_PREFLASH_DHCP_LEASE_MIN должен быть положительным числом минут.'
    }

    $lanNumber = ConvertTo-IPv4Number -Address $lanIp
    $maskNumber = ConvertTo-IPv4Number -Address $lanMask
    if ($prefix -eq 0) {
        $prefixMask = [uint64]0
    } else {
        $prefixMask = (([uint64]4294967295) -shl (32 - $prefix)) -band [uint64]4294967295
    }
    if ($maskNumber -ne $prefixMask) {
        throw 'CFG_PREFLASH_LAN_MASK не соответствует CFG_PREFLASH_LAN_PREFIX.'
    }
    $network = $lanNumber -band $prefixMask
    $broadcast = $network -bor (([uint64]4294967295) -bxor $prefixMask)
    if ($prefix -le 30 -and ($lanNumber -eq $network -or $lanNumber -eq $broadcast)) {
        throw 'CFG_PREFLASH_LAN_IP не может быть адресом сети или широковещательным адресом.'
    }

    $startNumber = ConvertTo-IPv4Number -Address $dhcpStartIp
    $endNumber = ConvertTo-IPv4Number -Address $dhcpEndIp
    if ($startNumber -gt $endNumber) {
        throw 'CFG_PREFLASH_DHCP_START больше CFG_PREFLASH_DHCP_END.'
    }
    if (($startNumber -band $prefixMask) -ne $network -or ($endNumber -band $prefixMask) -ne $network) {
        throw 'Диапазон DHCP не входит в целевую LAN-подсеть.'
    }
    if ($prefix -le 30) {
        if ($startNumber -le $network -or $endNumber -ge $broadcast) {
            throw 'Диапазон DHCP включает адрес сети или широковещательный адрес.'
        }
        if ($startNumber -le $lanNumber -and $endNumber -ge $lanNumber) {
            throw 'Диапазон DHCP включает LAN IP роутера.'
        }
    }
    $startOffset = $startNumber - $network
    $dhcpLimit = $endNumber - $startNumber + [uint64]1
    if ($startOffset -gt [int]::MaxValue -or $dhcpLimit -gt [int]::MaxValue) {
        throw 'Параметры DHCP слишком велики для lan_config_set.'
    }

    return [ordered]@{
        LanIp       = $lanIp
        Netmask     = $lanMask
        Prefix      = $prefix
        DhcpEnabled = ($dhcpEnabledRaw -eq '1')
        DhcpStart   = [int]$startOffset
        DhcpLimit   = [int]$dhcpLimit
        LeaseMin    = $leaseMin
    }
}

function Test-ApiConfiguration {
    $routerIp = Get-RequiredEnv -Name 'NET_ROUTER_IP'
    $null = ConvertTo-IPv4Number -Address $routerIp
    $secretFile = Get-RequiredEnv -Name 'NETIS_SECRET_FILE'
    $null = Get-RequiredEnv -Name 'CFG_QUICK_WIFI_SSID'
    $wifiSecretFile = Get-RequiredEnv -Name 'NETIS_WIFI_SECRET_FILE'
    $null = Read-AdminPassword -SecretFile $wifiSecretFile
    $routerMode = Get-RequiredEnv -Name 'CFG_QUICK_ROUTER_MODE'
    if (-not [string]::Equals($routerMode, 'router', [System.StringComparison]::OrdinalIgnoreCase)) {
        throw ("Режим '{0}' не поддерживается захваченной последовательностью Quick Setup." -f $routerMode)
    }
    $null = Get-SetLanSettings
    $testPassword = Read-AdminPassword -SecretFile $secretFile
    $testPassword = $null
}

function New-UbusCall {
    param(
        [Parameter(Mandatory = $true)][string]$Object,
        [Parameter(Mandatory = $true)][string]$Method,
        [Parameter(Mandatory = $true)][System.Collections.IDictionary]$Arguments,
        [string]$SessionToken = ''
    )
    $script:RpcId++
    $session = if ([string]::IsNullOrEmpty($SessionToken)) { $UbusSessionId } else { $SessionToken }
    return [ordered]@{
        jsonrpc = '2.0'
        id      = $script:RpcId
        method  = 'call'
        params  = @($session, $Object, $Method, $Arguments)
    }
}

function Get-RetryAfterMilliseconds {
    param([AllowNull()][string]$HeaderValue)
    $seconds = 5.0
    if (-not [string]::IsNullOrWhiteSpace($HeaderValue)) {
        $parsedSeconds = 0.0
        if ([double]::TryParse($HeaderValue.Trim(), [System.Globalization.NumberStyles]::Float,
                [System.Globalization.CultureInfo]::InvariantCulture, [ref]$parsedSeconds)) {
            $seconds = $parsedSeconds
        } else {
            $when = [DateTimeOffset]::MinValue
            if ([DateTimeOffset]::TryParse($HeaderValue.Trim(), [ref]$when)) {
                $seconds = ($when.ToUniversalTime() - [DateTimeOffset]::UtcNow).TotalSeconds
            }
        }
    }
    if ($seconds -lt 0) { $seconds = 0 }
    if ($seconds -gt 60) { $seconds = 60 }
    return [int]([Math]::Ceiling($seconds * 1000))
}

function Invoke-UbusRpc {
    param(
        [Parameter(Mandatory = $true)][string]$RouterIp,
        [Parameter(Mandatory = $true)][object[]]$Requests,
        [Parameter(Mandatory = $true)][int]$TimeoutSec,
        [string]$ContentType = 'application/x-www-form-urlencoded; charset=UTF-8'
    )
    if ($Requests.Count -lt 1) {
        throw 'Не сформирован запрос к UBUS.'
    }
    $endpoint = 'http://{0}/ubus' -f $RouterIp
    $payload = if ($Requests.Count -eq 1) { $Requests[0] } else { $Requests }
    $json = ConvertTo-Json -InputObject $payload -Compress -Depth 12
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
    $timeoutMs = [int]([Math]::Max(1, $TimeoutSec) * 1000)

    $response = $null
    for ($attempt = 0; $attempt -lt 2; $attempt++) {
        $request = [System.Net.HttpWebRequest]::Create($endpoint)
        $request.Method = 'POST'
        $request.ContentType = $ContentType
        $request.Accept = 'application/json, text/javascript, */*; q=0.01'
        $request.UserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36'
        $request.Headers.Add('X-Requested-With', 'XMLHttpRequest')
        $request.Proxy = $null
        $request.Timeout = $timeoutMs
        $request.ReadWriteTimeout = $timeoutMs
        $request.ContentLength = $bytes.Length

        $requestStream = $request.GetRequestStream()
        try {
            $requestStream.Write($bytes, 0, $bytes.Length)
        } finally {
            $requestStream.Dispose()
        }

        try {
            $response = $request.GetResponse()
            break
        } catch [System.Net.WebException] {
            $statusCode = 0
            $retryAfter = $null
            if ($null -ne $_.Exception.Response) {
                $statusCode = [int]$_.Exception.Response.StatusCode
                $retryAfter = $_.Exception.Response.Headers['Retry-After']
                $_.Exception.Response.Close()
            }
            if ($statusCode -eq 429 -and $attempt -eq 0) {
                $waitMs = Get-RetryAfterMilliseconds -HeaderValue $retryAfter
                Write-ApiWarning ("Роутер ограничил частоту запросов (HTTP 429); пауза {0} мс перед повтором." -f $waitMs)
                Start-Sleep -Milliseconds $waitMs
                continue
            }
            if ($statusCode -gt 0) {
                throw ("HTTP-ошибка UBUS: код {0}." -f $statusCode)
            }
            throw ("Сетевая ошибка UBUS: {0}." -f $_.Exception.Status)
        }
    }
    if ($null -eq $response) {
        throw 'Не получен ответ UBUS.'
    }

    try {
        $responseStream = $response.GetResponseStream()
        $reader = New-Object System.IO.StreamReader($responseStream, [System.Text.Encoding]::UTF8)
        try {
            $text = $reader.ReadToEnd()
        } finally {
            $reader.Dispose()
        }
    } finally {
        $response.Close()
    }

    if ([string]::IsNullOrWhiteSpace($text)) {
        throw 'Пустой ответ UBUS.'
    }
    try {
        $parsed = ConvertFrom-Json -InputObject $text -ErrorAction Stop
    } catch {
        throw 'Некорректный JSON в ответе UBUS.'
    }
    Write-Output -NoEnumerate $parsed
}

function Assert-UbusResponse {
    param(
        [AllowNull()][object]$Response,
        [Parameter(Mandatory = $true)][int]$ExpectedId,
        [Parameter(Mandatory = $true)][string]$Description
    )
    if ($null -eq $Response) {
        throw ("{0}: пустой ответ UBUS." -f $Description)
    }
    $errorProperty = $Response.PSObject.Properties['error']
    if ($null -ne $errorProperty -and $null -ne $errorProperty.Value) {
        $errorText = 'JSON-RPC error'
        $codeProperty = $errorProperty.Value.PSObject.Properties['code']
        if ($null -ne $codeProperty -and $null -ne $codeProperty.Value) {
            $errorText = 'JSON-RPC error {0}' -f $codeProperty.Value
        }
        throw ("{0}: {1}." -f $Description, $errorText)
    }
    $resultProperty = $Response.PSObject.Properties['result']
    if ($null -eq $resultProperty -or $null -eq $resultProperty.Value) {
        throw ("{0}: в ответе UBUS нет поля result." -f $Description)
    }
    $result = @($resultProperty.Value)
    if ($result.Count -lt 1) {
        throw ("{0}: пустой result в ответе UBUS." -f $Description)
    }
    $code = [int]$result[0]
    if ($code -ne 0) {
        throw ("{0}: UBUS вернул код {1}." -f $Description, $code)
    }
    $idProperty = $Response.PSObject.Properties['id']
    if ($null -ne $idProperty -and $null -ne $idProperty.Value) {
        if ([int]$idProperty.Value -ne $ExpectedId) {
            throw ("{0}: несовпадение id ответа UBUS." -f $Description)
        }
    }
}

function Get-UbusPayload {
    param([Parameter(Mandatory = $true)][object]$Response)
    $result = @($Response.result)
    if ($result.Count -gt 1) {
        return $result[1]
    }
    return $null
}

function Test-UbusSessionError {
    param([AllowNull()][object]$Response)
    if ($null -eq $Response) {
        return $false
    }
    $errorProperty = $Response.PSObject.Properties['error']
    if ($null -ne $errorProperty -and $null -ne $errorProperty.Value) {
        $codeProperty = $errorProperty.Value.PSObject.Properties['code']
        if ($null -ne $codeProperty -and $null -ne $codeProperty.Value) {
            $code = [int]$codeProperty.Value
            if ($code -eq -32001 -or $code -eq -32002) {
                return $true
            }
        }
    }
    $resultProperty = $Response.PSObject.Properties['result']
    if ($null -ne $resultProperty -and $null -ne $resultProperty.Value) {
        $result = @($resultProperty.Value)
        if ($result.Count -ge 1) {
            $code = [int]$result[0]
            if ($code -eq -32001 -or $code -eq -32002) {
                return $true
            }
        }
    }
    return $false
}

function Protect-LoginPassword {
    param(
        [Parameter(Mandatory = $true)][string]$Password,
        [Parameter(Mandatory = $true)][string]$RandKey
    )
    if ($RandKey -notmatch '^[0-9a-fA-F]{64}$') {
        throw 'Роутер вернул rand_key неожиданного формата.'
    }
    $key = New-Object byte[] 16
    for ($i = 0; $i -lt 16; $i++) {
        $key[$i] = [Convert]::ToByte($RandKey.Substring(32 + ($i * 2), 2), 16)
    }
    $iv = [System.Text.Encoding]::ASCII.GetBytes($LoginAesIv)
    $plain = $null
    $cipher = $null
    $aes = [System.Security.Cryptography.Aes]::Create()
    try {
        $aes.Mode = [System.Security.Cryptography.CipherMode]::CBC
        $aes.Padding = [System.Security.Cryptography.PaddingMode]::PKCS7
        $aes.Key = $key
        $aes.IV = $iv
        $encryptor = $aes.CreateEncryptor()
        try {
            $plain = [System.Text.Encoding]::UTF8.GetBytes($Password)
            $cipher = $encryptor.TransformFinalBlock($plain, 0, $plain.Length)
        } finally {
            $encryptor.Dispose()
        }
    } finally {
        $aes.Dispose()
        $plain = $null
    }
    $hex = -join ($cipher | ForEach-Object { $_.ToString('x2') })
    return $RandKey.Substring(0, 32) + $hex
}

function Connect-Router {
    param(
        [Parameter(Mandatory = $true)][string]$RouterIp,
        [Parameter(Mandatory = $true)][string]$AdminPassword,
        [Parameter(Mandatory = $true)][int]$TimeoutSec
    )
    $loginName = 'admin'
    try {
        $hintRequest = New-UbusCall -Object 'routerd' -Method 'login_name_get' -Arguments ([ordered]@{})
        $hintResponse = Invoke-UbusRpc -RouterIp $RouterIp -Requests @($hintRequest) -TimeoutSec $TimeoutSec -ContentType 'application/json;charset=UTF-8'
        Assert-UbusResponse -Response $hintResponse -ExpectedId $hintRequest.id -Description 'login_name_get'
        $hintPayload = Get-UbusPayload -Response $hintResponse
        if ($null -ne $hintPayload -and $null -ne $hintPayload.PSObject.Properties['name']) {
            $candidateName = [string]$hintPayload.name
            if (-not [string]::IsNullOrWhiteSpace($candidateName)) {
                $loginName = $candidateName
            }
        }
    } catch {
        Write-ApiWarning 'Не удалось получить login_name_get; используется имя admin.'
    }

    $randRequest = New-UbusCall -Object 'rkey' -Method 'get_rand_key' -Arguments ([ordered]@{})
    $randResponse = Invoke-UbusRpc -RouterIp $RouterIp -Requests @($randRequest) -TimeoutSec $TimeoutSec -ContentType 'application/json;charset=UTF-8'
    Assert-UbusResponse -Response $randResponse -ExpectedId $randRequest.id -Description 'rkey get_rand_key'
    $randPayload = Get-UbusPayload -Response $randResponse
    if ($null -eq $randPayload -or $null -eq $randPayload.PSObject.Properties['rand_key']) {
        throw 'rkey get_rand_key не вернул rand_key.'
    }
    $randKey = [string]$randPayload.rand_key
    $encryptedPassword = Protect-LoginPassword -Password $AdminPassword -RandKey $randKey

    $loginRequest = New-UbusCall -Object 'rkey.session' -Method 'login' -Arguments ([ordered]@{
        username = $loginName
        password = $encryptedPassword
    })
    $encryptedPassword = $null
    $loginResponse = Invoke-UbusRpc -RouterIp $RouterIp -Requests @($loginRequest) -TimeoutSec $TimeoutSec -ContentType 'application/json;charset=UTF-8'

    $errorProperty = $loginResponse.PSObject.Properties['error']
    if ($null -ne $errorProperty -and $null -ne $errorProperty.Value) {
        $codeText = 'unknown'
        $codeProperty = $errorProperty.Value.PSObject.Properties['code']
        if ($null -ne $codeProperty -and $null -ne $codeProperty.Value) {
            $codeText = [string]$codeProperty.Value
        }
        if ($codeText -eq '-32001' -or $codeText -eq '-32002') {
            throw ("Вход отклонён роутером (JSON-RPC error {0})." -f $codeText)
        }
        throw ("Ошибка входа JSON-RPC {0}." -f $codeText)
    }
    Assert-UbusResponse -Response $loginResponse -ExpectedId $loginRequest.id -Description 'rkey.session login'
    $loginPayload = Get-UbusPayload -Response $loginResponse
    if ($null -eq $loginPayload) {
        throw 'Вход не вернул данные сессии.'
    }
    $session = ''
    if ($null -ne $loginPayload.PSObject.Properties['ubus_rpc_session']) {
        $session = [string]$loginPayload.ubus_rpc_session
    }
    if ([string]::IsNullOrEmpty($session)) {
        $errorCode = ''
        $lockTimeout = ''
        if ($null -ne $loginPayload.PSObject.Properties['ErrCode']) {
            $errorCode = [string]$loginPayload.ErrCode
        }
        if ($null -ne $loginPayload.PSObject.Properties['Timeout']) {
            $lockTimeout = [string]$loginPayload.Timeout
        }
        if ($errorCode -eq '-11002') {
            throw ("Вход заблокирован: слишком много неверных попыток (ErrCode=-11002, Timeout={0})." -f $lockTimeout)
        }
        throw ("Вход отклонён роутером (ErrCode={0}, Timeout={1})." -f $errorCode, $lockTimeout)
    }
    $expires = ''
    if ($null -ne $loginPayload.PSObject.Properties['expires']) {
        $expires = [string]$loginPayload.expires
    }
    Write-ApiInfo ("Вход выполнен; срок сессии {0} с." -f $expires)
    return $session
}

function Invoke-AuthenticatedCall {
    param(
        [Parameter(Mandatory = $true)][string]$RouterIp,
        [Parameter(Mandatory = $true)][ref]$SessionToken,
        [Parameter(Mandatory = $true)][string]$AdminPassword,
        [Parameter(Mandatory = $true)][string]$Object,
        [Parameter(Mandatory = $true)][string]$Method,
        [Parameter(Mandatory = $true)][System.Collections.IDictionary]$Arguments,
        [Parameter(Mandatory = $true)][int]$TimeoutSec,
        [Parameter(Mandatory = $true)][string]$Description
    )
    for ($attempt = 0; $attempt -lt 2; $attempt++) {
        if ([string]::IsNullOrEmpty([string]$SessionToken.Value)) {
            $SessionToken.Value = Connect-Router -RouterIp $RouterIp -AdminPassword $AdminPassword -TimeoutSec $TimeoutSec
        }
        $request = New-UbusCall -Object $Object -Method $Method -Arguments $Arguments -SessionToken ([string]$SessionToken.Value)
        $response = Invoke-UbusRpc -RouterIp $RouterIp -Requests @($request) -TimeoutSec $TimeoutSec
        if ((Test-UbusSessionError -Response $response) -and $attempt -eq 0) {
            Write-ApiInfo 'Сессия истекла или отклонена; повторный вход...'
            $SessionToken.Value = $null
            continue
        }
        Assert-UbusResponse -Response $response -ExpectedId $request.id -Description $Description
        return Get-UbusPayload -Response $response
    }
    throw ("{0}: не удалось выполнить вызов с действительной сессией." -f $Description)
}

function Test-TransportFailureMessage {
    param([Parameter(Mandatory = $true)][string]$Message)
    return ($Message -match '^(Сетевая ошибка UBUS|HTTP-ошибка UBUS|Пустой ответ UBUS|Некорректный JSON в ответе UBUS)')
}

$actionName = switch ($Action) {
    'Check'      { 'проверка готовности Reverse API' }
    'QuickSetup' { 'Quick Setup' }
    'SetLan'     { 'смена LAN-подсети' }
}

if ($Action -eq 'Check') {
    $checkCode = 0
    try {
        Test-ApiConfiguration
        Write-Host '[SUCCESS] Reverse API: конфигурация QuickSetup и SetLan корректна.' -ForegroundColor Green
    } catch {
        Write-ApiError ("Reverse API Check: " + $_.Exception.Message)
        $checkCode = 2
    }
    exit $checkCode
}

$adminPassword = $null
$wifiPassword = $null
$sessionToken = $null
$exitCode = 0
try {
    $routerIp = Get-RequiredEnv -Name 'NET_ROUTER_IP'
    $null = ConvertTo-IPv4Number -Address $routerIp
    $secretFile = Get-RequiredEnv -Name 'NETIS_SECRET_FILE'
    $connectTimeout = Get-PositiveIntEnv -Name 'CFG_HTTP_CONNECT_TIMEOUT' -DefaultValue 3
    $applyTimeout = [Math]::Max((Get-PositiveIntEnv -Name 'CFG_ROUTER_READY_TIMEOUT' -DefaultValue 180), 60)

    if ($Action -eq 'QuickSetup') {
        $wifiSsid = Get-RequiredEnv -Name 'CFG_QUICK_WIFI_SSID'
        $wifiSecretFile = Get-RequiredEnv -Name 'NETIS_WIFI_SECRET_FILE'
        $wifiPassword = Read-AdminPassword -SecretFile $wifiSecretFile
        $routerMode = Get-RequiredEnv -Name 'CFG_QUICK_ROUTER_MODE'
        if (-not [string]::Equals($routerMode, 'router', [System.StringComparison]::OrdinalIgnoreCase)) {
            throw ("Режим '{0}' не поддерживается захваченной последовательностью Quick Setup." -f $routerMode)
        }
        $adminPassword = Read-AdminPassword -SecretFile $secretFile

        Write-ApiInfo ("Reverse API: проверка начального состояния роутера {0}..." -f $routerIp)
        $statusRequest = New-UbusCall -Object 'routerd' -Method 'param_status' -Arguments ([ordered]@{ action = 'get' })
        $statusResponse = Invoke-UbusRpc -RouterIp $routerIp -Requests @($statusRequest) -TimeoutSec $connectTimeout
        Assert-UbusResponse -Response $statusResponse -ExpectedId $statusRequest.id -Description 'param_status get'
        $statusPayload = Get-UbusPayload -Response $statusResponse
        if ($null -eq $statusPayload -or $null -eq $statusPayload.PSObject.Properties['initialized']) {
            throw 'param_status get не вернул поле initialized.'
        }
        $initialized = [int]$statusPayload.initialized
        $guidepage = $null
        if ($null -ne $statusPayload.PSObject.Properties['guidepage'] -and $null -ne $statusPayload.guidepage) {
            $guidepage = [int]$statusPayload.guidepage
        }

        do {
            if ($initialized -eq 1 -and $guidepage -eq 1) {
                Write-ApiInfo 'Quick Setup уже выполнен (initialized=1, guidepage=1); пропуск. Выполняется только настройка сети.'
                Write-Host '[SUCCESS] Reverse API: Quick Setup пропущен, роутер уже инициализирован.' -ForegroundColor Green
                $exitCode = 0
                break
            }
            if ($initialized -ne 0) {
                throw ("Неподдерживаемое состояние роутера: initialized={0}, guidepage={1}; Quick Setup не выполнялся." -f $initialized, $guidepage)
            }

        $ssid5g = $wifiSsid + '-5G'

        # Fixed values below reproduce the captured Netis first-setup guide flow.
        # They have no CFG_* counterparts in the root config.bat yet.
        $requests = @(
            New-UbusCall -Object 'uci' -Method 'set' -Arguments ([ordered]@{
                config  = 'wificfg'
                section = '2G'
                values  = [ordered]@{
                    Enable1               = '1'
                    SSID1                 = $wifiSsid
                    DeviceRole            = '1'
                    EncrypType1           = 'AES'
                    AuthMode1             = 'WPAPSKWPA2PSK'
                    Passwd1               = $wifiPassword
                    dual_frequency_switch = '0'
                }
            })
            New-UbusCall -Object 'uci' -Method 'set' -Arguments ([ordered]@{
                config  = 'wificfg'
                section = '5G'
                values  = [ordered]@{
                    Enable1               = '1'
                    SSID1                 = $ssid5g
                    DeviceRole            = '1'
                    EncrypType1           = 'AES'
                    AuthMode1             = 'WPAPSKWPA2PSK'
                    Passwd1               = $wifiPassword
                    Enable3               = '0'
                    Enable4               = '0'
                    SSID3                 = $ssid5g
                    EncrypType3           = 'AES'
                    EncrypType4           = 'AES'
                    AuthMode3             = 'WPAPSKWPA2PSK'
                    AuthMode4             = 'WPAPSKWPA2PSK'
                    Passwd3               = $wifiPassword
                    Passwd4               = $wifiPassword
                    dual_frequency_switch = '0'
                }
            })
            New-UbusCall -Object 'auto_update' -Method 'auto_update_set' -Arguments ([ordered]@{
                allow = '1'
            })
            New-UbusCall -Object 'routerd' -Method 'passwd_set' -Arguments ([ordered]@{
                user = 'admin'
                pwd  = $adminPassword
            })
            New-UbusCall -Object 'uci' -Method 'apply' -Arguments ([ordered]@{
                timeout = '60'
            })
            New-UbusCall -Object 'routerd' -Method 'wan_config_set' -Arguments ([ordered]@{
                wanid  = 1
                enable = 1
                mtu    = 1500
                proto  = 'dhcp'
            })
            New-UbusCall -Object 'routerd' -Method 'wan_ipv6_config_set' -Arguments ([ordered]@{
                wanid     = 1
                enable    = 0
                wanmode   = 'auto'
                ip6addr   = ''
                ip6gw     = ''
                pdmode    = 'auto'
                ip6prefix = ''
                dnsmode   = 'auto'
                dns1      = ''
                dns2      = ''
                mode      = 'route'
                dslite    = $false
                aftr      = ''
            })
            New-UbusCall -Object 'uci' -Method 'set' -Arguments ([ordered]@{
                config = 'system'
                type   = 'system'
                values = [ordered]@{
                    timezone = '-3'
                    zonename = ' Москва'
                }
            })
            New-UbusCall -Object 'uci' -Method 'apply' -Arguments ([ordered]@{
                timeout = '60'
            })
            New-UbusCall -Object 'routerd' -Method 'param_status' -Arguments ([ordered]@{
                action = 'set'
            })
        )
        $descriptions = @(
            'uci set wificfg 2G',
            'uci set wificfg 5G',
            'auto_update_set',
            'passwd_set',
            'uci apply (Wi-Fi)',
            'wan_config_set',
            'wan_ipv6_config_set',
            'uci set system timezone',
            'uci apply (system)',
            'param_status set'
        )

        Write-ApiInfo 'Reverse API: применение параметров Quick Setup...'
        $batchResponse = Invoke-UbusRpc -RouterIp $routerIp -Requests $requests -TimeoutSec $applyTimeout
        $responses = @($batchResponse)
        if ($responses.Count -ne $requests.Count) {
            throw ("Quick Setup: ожидалось {0} ответов UBUS, получено {1}." -f $requests.Count, $responses.Count)
        }
        $responsesById = @{}
        foreach ($responseItem in $responses) {
            if ($null -ne $responseItem -and $null -ne $responseItem.PSObject.Properties['id'] -and $null -ne $responseItem.id) {
                $responsesById[[int]$responseItem.id] = $responseItem
            }
        }
        for ($i = 0; $i -lt $requests.Count; $i++) {
            $requestId = [int]$requests[$i].id
            if (-not $responsesById.ContainsKey($requestId)) {
                throw ("{0}: отсутствует ответ UBUS с id {1}." -f $descriptions[$i], $requestId)
            }
            Assert-UbusResponse -Response $responsesById[$requestId] -ExpectedId $requestId -Description $descriptions[$i]
        }

        Write-Host '[SUCCESS] Reverse API: Quick Setup выполнен. Все запросы UBUS подтверждены кодом 0.' -ForegroundColor Green
        $exitCode = 0
        } while ($false)
    } elseif ($Action -eq 'SetLan') {
        $lanPlan = Get-SetLanSettings
        $adminPassword = Read-AdminPassword -SecretFile $secretFile

        Write-ApiInfo ("Reverse API: вход на роутер {0} и смена LAN на {1}/{2}..." -f $routerIp, $lanPlan.LanIp, $lanPlan.Prefix)
        $setArguments = [ordered]@{
            ipaddr     = $lanPlan.LanIp
            netmask    = $lanPlan.Netmask
            dhcp_en    = [bool]$lanPlan.DhcpEnabled
            dhcp_start = [int]$lanPlan.DhcpStart
            dhcp_limit = [int]$lanPlan.DhcpLimit
            lanid      = 1
        }
        $setPayload = Invoke-AuthenticatedCall -RouterIp $routerIp -SessionToken ([ref]$sessionToken) -AdminPassword $adminPassword `
            -Object 'routerd' -Method 'lan_config_set' -Arguments $setArguments -TimeoutSec $connectTimeout -Description 'lan_config_set'
        Write-ApiInfo 'Reverse API: lan_config_set принят роутером; проверка конфигурации...'

        $readbackVerified = $false
        try {
            $lanPayload = Invoke-AuthenticatedCall -RouterIp $routerIp -SessionToken ([ref]$sessionToken) -AdminPassword $adminPassword `
                -Object 'routerd' -Method 'lan_config_get' -Arguments ([ordered]@{}) -TimeoutSec $connectTimeout -Description 'lan_config_get'
            if ($null -eq $lanPayload -or $null -eq $lanPayload.PSObject.Properties['list']) {
                throw 'lan_config_get не вернул список list.'
            }
            $lanList = @($lanPayload.list)
            if ($lanList.Count -lt 1) {
                throw 'lan_config_get вернул пустой список.'
            }
            $lanEntry = $null
            foreach ($candidate in $lanList) {
                if ($null -ne $candidate.PSObject.Properties['lanid'] -and [int]$candidate.lanid -eq 1) {
                    $lanEntry = $candidate
                    break
                }
            }
            if ($null -eq $lanEntry) {
                $lanEntry = $lanList[0]
            }
            if ([string]$lanEntry.ipaddr -cne $lanPlan.LanIp) {
                throw ("lan_config_get: ipaddr={0}, ожидался {1}." -f $lanEntry.ipaddr, $lanPlan.LanIp)
            }
            if ([string]$lanEntry.netmask -cne $lanPlan.Netmask) {
                throw ("lan_config_get: netmask={0}, ожидался {1}." -f $lanEntry.netmask, $lanPlan.Netmask)
            }
            if ([bool]$lanEntry.dhcp_en -ne [bool]$lanPlan.DhcpEnabled) {
                throw ("lan_config_get: dhcp_en={0}, ожидался {1}." -f $lanEntry.dhcp_en, $lanPlan.DhcpEnabled)
            }
            if ([int]$lanEntry.dhcp_start -ne [int]$lanPlan.DhcpStart) {
                throw ("lan_config_get: dhcp_start={0}, ожидался {1}." -f $lanEntry.dhcp_start, $lanPlan.DhcpStart)
            }
            if ([int]$lanEntry.dhcp_limit -ne [int]$lanPlan.DhcpLimit) {
                throw ("lan_config_get: dhcp_limit={0}, ожидался {1}." -f $lanEntry.dhcp_limit, $lanPlan.DhcpLimit)
            }
            if ($null -ne $lanEntry.PSObject.Properties['dhcp_dns'] -and $null -ne $lanEntry.dhcp_dns) {
                $dnsList = @($lanEntry.dhcp_dns)
                if ($dnsList.Count -gt 0 -and [string]$dnsList[0] -cne $lanPlan.LanIp) {
                    throw ("lan_config_get: dhcp_dns={0}, ожидался {1}." -f $dnsList[0], $lanPlan.LanIp)
                }
            }
            $readbackVerified = $true
            Write-Host ('[SUCCESS] Reverse API: LAN изменена на {0}/{1}; DHCP start={2}, limit={3} подтверждены.' -f `
                $lanPlan.LanIp, $lanPlan.Prefix, $lanPlan.DhcpStart, $lanPlan.DhcpLimit) -ForegroundColor Green
        } catch {
            if (Test-TransportFailureMessage -Message $_.Exception.Message) {
                Write-ApiWarning 'lan_config_set принят, но старый IP уже недоступен для readback. Проверку нового IP/DHCP/SSH выполняет network_reconfigure.bat.'
                $readbackVerified = $false
            } else {
                throw
            }
        }
        if (-not $readbackVerified) {
            Write-Host '[SUCCESS] Reverse API: lan_config_set выполнен (readback по старому IP недоступен).' -ForegroundColor Green
        }
        $sessionToken = $null
        $exitCode = 0
    }
} catch {
    Write-ApiError ("Reverse API {0}: {1}" -f $Action, $_.Exception.Message)
    $exitCode = 2
} finally {
    $adminPassword = $null
    $wifiPassword = $null
    $sessionToken = $null
}

exit $exitCode

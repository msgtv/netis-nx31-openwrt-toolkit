. (Join-Path $PSScriptRoot 'secrets_lib.ps1')

function Get-NxEnv {
    param([Parameter(Mandatory = $true)][string]$Name, [string]$Default = '')
    $value = [Environment]::GetEnvironmentVariable($Name)
    if ($null -eq $value -or $value -eq '') { return $Default }
    return $value
}

function Get-NxIntEnv {
    param([Parameter(Mandatory = $true)][string]$Name, [Parameter(Mandatory = $true)][int]$DefaultValue)
    $raw = [Environment]::GetEnvironmentVariable($Name)
    $parsed = 0
    if ([string]::IsNullOrWhiteSpace($raw)) { return $DefaultValue }
    if (-not [int]::TryParse($raw, [ref]$parsed) -or $parsed -le 0) { return $DefaultValue }
    return $parsed
}

function Write-NxLog {
    param([string]$Level, [string]$Message)
    $log = [Environment]::GetEnvironmentVariable('NX_SESSION_LOG')
    if ([string]::IsNullOrWhiteSpace($log)) { return }
    try {
        $line = ('{0} [{1}] {2}{3}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message, [Environment]::NewLine)
        [System.IO.File]::AppendAllText($log, $line, [System.Text.Encoding]::GetEncoding(866))
    } catch { }
}

function Write-Step {
    param([string]$Message)
    Write-Host ''
    Write-Host ('─' * 64) -ForegroundColor Magenta
    Write-Host ('  ЭТАП   ' + $Message) -ForegroundColor Magenta
    Write-Host ('─' * 64) -ForegroundColor Magenta
    Write-NxLog 'INFO' ('ЭТАП: ' + $Message)
}

function Write-Ok {
    param([string]$Message)
    Write-Host ('  ГОТОВО    ' + $Message) -ForegroundColor Green
    Write-NxLog 'INFO' $Message
}

function Write-Warn {
    param([string]$Message)
    Write-Host ('  ВНИМАНИЕ  ' + $Message) -ForegroundColor Yellow
    Write-NxLog 'WARNING' $Message
}

function Write-Err {
    param([string]$Message)
    Write-Host ('┌─ ОШИБКА ' + ('─' * 53) + '┐') -ForegroundColor Red
    Write-Host ('│ ' + $Message) -ForegroundColor Red
    Write-Host ('└' + ('─' * 62) + '┘') -ForegroundColor Red
    Write-NxLog 'ERROR' $Message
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
    if ($out) {
        Write-Host $out
        Write-NxLog 'DEBUG' $out
    }
    if ($err) {
        Write-Host $err -ForegroundColor DarkYellow
        Write-NxLog 'DEBUG' $err
    }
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

$script:NxRemoteHost = ''
$script:NxRemoteAuthMode = 'open'
$script:NxRemoteSecretFile = ''

function Set-RemoteContext {
    param(
        [Parameter(Mandatory = $true)][string]$HostAddress,
        [Parameter(Mandatory = $true)][ValidateSet('open', 'password')][string]$AuthMode,
        [string]$SecretFile = ''
    )
    if ($AuthMode -eq 'password') {
        if ([string]::IsNullOrWhiteSpace($SecretFile) -or -not (Test-Path -LiteralPath $SecretFile -PathType Leaf)) {
            throw 'Для SSH-входа по паролю не найден защищённый файл пароля root.'
        }
    }
    $script:NxRemoteHost = $HostAddress
    $script:NxRemoteAuthMode = $AuthMode
    $script:NxRemoteSecretFile = $SecretFile
}

function New-NxPasswordFile {
    param([Parameter(Mandatory = $true)][string]$SecretFile)
    $plain = Read-NxDpapiSecret -Path $SecretFile
    $path = Join-Path $env:TEMP ('netis_nx31_pwd_' + [Guid]::NewGuid().ToString('N') + '.tmp')
    $created = $false
    try {
        $utf8 = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($path, '', $utf8)
        $created = $true
        Set-NxPrivateFileAcl -Path $path
        [System.IO.File]::WriteAllText($path, $plain, $utf8)
        return $path
    } catch {
        if ($created -and (Test-Path -LiteralPath $path)) {
            Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
        }
        throw
    } finally {
        $plain = $null
    }
}

function Invoke-OpenSsh {
    param(
        [Parameter(Mandatory = $true)][string]$HostAddress,
        [Parameter(Mandatory = $true)][string]$Command,
        [string]$StdInText = $null,
        [int]$TimeoutSec = 30,
        [string]$AuthMode = '',
        [string]$SecretFile = ''
    )
    if (-not $AuthMode) { $AuthMode = $script:NxRemoteAuthMode }
    if ($AuthMode -eq 'password' -and -not $SecretFile) { $SecretFile = $script:NxRemoteSecretFile }
    $sshExe = Get-NxEnv 'CFG_SSH'
    $sshPassExe = Get-NxEnv 'CFG_SSHPASS'
    $sshPort = Get-NxIntEnv 'CFG_SSH_PORT' 22
    $connectTimeout = Get-NxIntEnv 'CFG_SSH_CONNECT_TIMEOUT' 5
    $sshUser = Get-NxEnv 'CFG_OPENWRT_SSH_USER' 'root'
    $sshOpts = Get-NxEnv 'CFG_SSH_OPTS' '-o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=NUL'
    if (-not (Test-Path -LiteralPath $sshExe -PathType Leaf)) {
        throw ('Не найден ssh.exe: ' + $sshExe)
    }

    $argList = New-Object System.Collections.Generic.List[string]
    foreach ($optToken in ($sshOpts -split '\s+')) {
        if ($optToken) { $argList.Add($optToken) }
    }
    if ($AuthMode -eq 'open') {
        $argList.Add('-o'); $argList.Add('BatchMode=yes')
        $argList.Add('-o'); $argList.Add('PasswordAuthentication=no')
        $argList.Add('-o'); $argList.Add('KbdInteractiveAuthentication=no')
    } else {
        $argList.Add('-o'); $argList.Add('NumberOfPasswordPrompts=1')
    }
    $argList.Add('-o'); $argList.Add(('ConnectTimeout={0}' -f [Math]::Max(1, $connectTimeout)))
    $argList.Add('-p'); $argList.Add([string]$sshPort)
    $argList.Add(('{0}@{1}' -f $sshUser, $HostAddress))
    $argList.Add($Command)
    $sshLine = ($argList | ForEach-Object { Quote-WinArg $_ }) -join ' '

    $passwordFile = ''
    $fileName = $sshExe
    $arguments = $sshLine
    if ($AuthMode -eq 'password') {
        if (-not (Test-Path -LiteralPath $sshPassExe -PathType Leaf)) {
            throw ('Не найден sshpass.exe: ' + $sshPassExe)
        }
        $passwordFile = New-NxPasswordFile -SecretFile $SecretFile
        $fileName = $sshPassExe
        $arguments = '-f ' + (Quote-WinArg $passwordFile) + ' ' + $sshLine
    }

    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $fileName
        $psi.Arguments = $arguments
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
    } finally {
        if ($passwordFile -and (Test-Path -LiteralPath $passwordFile)) {
            Remove-Item -LiteralPath $passwordFile -Force -ErrorAction SilentlyContinue
        }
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

function Wait-RootSsh {
    param(
        [Parameter(Mandatory = $true)][string]$Target,
        [string]$AuthMode = '',
        [string]$SecretFile = '',
        [int]$WaitSeconds = 180
    )
    if (-not $AuthMode) { $AuthMode = $script:NxRemoteAuthMode }
    if ($AuthMode -eq 'password' -and -not $SecretFile) { $SecretFile = $script:NxRemoteSecretFile }
    Set-RemoteContext -HostAddress $Target -AuthMode $AuthMode -SecretFile $SecretFile
    $deadline = (Get-Date).AddSeconds([Math]::Max(10, $WaitSeconds))
    $lastError = ''
    $pollSec = Get-NxIntEnv 'CFG_POLL_INTERVAL' 5
    $sshTimeout = [Math]::Max(8, (Get-NxIntEnv 'CFG_SSH_CONNECT_TIMEOUT' 5) + 5)
    while ((Get-Date) -lt $deadline) {
        $result = Invoke-OpenSsh -HostAddress $Target -Command 'echo nx31-ssh-ok' -TimeoutSec $sshTimeout
        if ($result.ExitCode -eq 0 -and $result.StdOut -match 'nx31-ssh-ok') {
            return
        }
        $lastError = (($result.StdErr + ' ' + $result.StdOut) -replace '\s+', ' ').Trim()
        if ($AuthMode -eq 'password' -and $result.ExitCode -eq 5) {
            throw ('SSH отклонён на {0}: неверный пароль root.' -f $Target)
        }
        if ($lastError -match '(?i)permission denied|host key verification failed|no supported authentication methods') {
            throw ('SSH отклонён на {0}: {1}' -f $Target, $lastError)
        }
        Start-Sleep -Seconds ([Math]::Max(1, $pollSec))
    }
    throw ('SSH {0} не стал доступен за {1} с. Последняя ошибка: {2}' -f $Target, $WaitSeconds, $lastError)
}

function Wait-RouterInternet {
    param(
        [Parameter(Mandatory = $true)][string]$Target,
        [int]$WaitSeconds = 180
    )
    $deadline = (Get-Date).AddSeconds([Math]::Max(15, $WaitSeconds))
    $pollSec = Get-NxIntEnv 'CFG_POLL_INTERVAL' 5
    $checkCommand = 'wget -q -T 8 -O /dev/null https://raw.githubusercontent.com/itdoginfo/podkop/refs/heads/main/install.sh'
    while ((Get-Date) -lt $deadline) {
        $result = Invoke-OpenSsh -HostAddress $Target -Command $checkCommand -TimeoutSec 20
        if ($result.ExitCode -eq 0) {
            return
        }
        Start-Sleep -Seconds ([Math]::Max(1, $pollSec))
    }
    throw ('Интернет на роутере {0} не подтверждён за {1} с. Проверьте подключение WAN-кабеля.' -f $Target, $WaitSeconds)
}

function Invoke-NetChild {
    param([Parameter(Mandatory = $true)][string[]]$Arguments)
    $netScript = Join-Path $PSScriptRoot 'net.ps1'
    if (-not (Test-Path -LiteralPath $netScript -PathType Leaf)) {
        throw ('Не найден net.ps1: ' + $netScript)
    }
    $allArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $netScript) + $Arguments
    & powershell.exe @allArgs
    return $LASTEXITCODE
}

function Read-NetResultFile {
    param([Parameter(Mandatory = $true)][string]$Path)
    $values = @{}
    $enc = [System.Text.Encoding]::GetEncoding(866)
    foreach ($line in [System.IO.File]::ReadAllLines($Path, $enc)) {
        $idx = $line.IndexOf('=')
        if ($idx -gt 0) {
            $values[$line.Substring(0, $idx)] = $line.Substring($idx + 1)
        }
    }
    return $values
}

function Invoke-NetReset {
    param(
        [string]$TargetIp = '',
        [string]$TargetMask = ''
    )
    $interfaceName = Get-NxEnv 'NET_ADAPTER_NAME'
    $interfaceIndex = Get-NxEnv 'NET_IF_INDEX'
    $tempDir = Get-NxEnv 'NX_TEMP_DIR' $env:TEMP
    $pollSec = Get-NxIntEnv 'CFG_POLL_INTERVAL' 5
    $dhcpTimeout = Get-NxIntEnv 'CFG_DHCP_TIMEOUT' 180
    $outFile = Join-Path $tempDir ('netis_nx31_postdhcp_' + [Guid]::NewGuid().ToString('N') + '.txt')
    if (Test-Path -LiteralPath $outFile) { Remove-Item -LiteralPath $outFile -Force -ErrorAction SilentlyContinue }
    try {
        $netArgs = @(
            '-Mode', 'reset-dhcp',
            '-InterfaceName', $interfaceName,
            '-InterfaceIndex', [string]$interfaceIndex,
            '-TimeoutSec', [string]$dhcpTimeout,
            '-PollSec', [string]$pollSec,
            '-OutputFile', $outFile
        )
        if ($TargetIp) {
            $netArgs += @('-TargetIP', $TargetIp, '-TargetMask', $TargetMask)
        }
        $rc = Invoke-NetChild -Arguments $netArgs
        if ($rc -ne 0) {
            throw ('net.ps1 reset-dhcp завершился с кодом {0}.' -f $rc)
        }
        if (-not (Test-Path -LiteralPath $outFile)) {
            throw 'net.ps1 reset-dhcp не создал файл результата DHCP.'
        }
        $values = Read-NetResultFile -Path $outFile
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

function Wait-LocalLink {
    $interfaceName = Get-NxEnv 'NET_ADAPTER_NAME'
    $interfaceIndex = Get-NxEnv 'NET_IF_INDEX'
    $pollSec = Get-NxIntEnv 'CFG_POLL_INTERVAL' 5
    $linkTimeout = Get-NxIntEnv 'CFG_LINK_TIMEOUT' 60
    $rc = Invoke-NetChild -Arguments @(
        '-Mode', 'wait-link',
        '-InterfaceName', $interfaceName,
        '-InterfaceIndex', [string]$interfaceIndex,
        '-TimeoutSec', [string]$linkTimeout,
        '-PollSec', [string]$pollSec
    )
    if ($rc -ne 0) {
        throw ('Ethernet-соединение не восстановилось за {0} с.' -f $linkTimeout)
    }
}

function Set-NetStaticPc {
    param(
        [Parameter(Mandatory = $true)][string]$IP,
        [Parameter(Mandatory = $true)][string]$Mask,
        [Parameter(Mandatory = $true)][int]$Prefix,
        [Parameter(Mandatory = $true)][string]$Gateway,
        [Parameter(Mandatory = $true)][string]$DNS
    )
    $interfaceName = Get-NxEnv 'NET_ADAPTER_NAME'
    $interfaceIndex = Get-NxEnv 'NET_IF_INDEX'
    $readyTimeout = Get-NxIntEnv 'CFG_ROUTER_READY_TIMEOUT' 180
    $pollSec = Get-NxIntEnv 'CFG_POLL_INTERVAL' 5
    Wait-LocalLink
    $commonArgs = @(
        '-InterfaceName', $interfaceName,
        '-InterfaceIndex', [string]$interfaceIndex,
        '-IP', $IP,
        '-Mask', $Mask,
        '-Prefix', [string]$Prefix,
        '-Gateway', $Gateway,
        '-DNS', $DNS,
        '-TimeoutSec', [string]$readyTimeout,
        '-PollSec', [string]$pollSec
    )
    $rc = Invoke-NetChild -Arguments (@('-Mode', 'set-static') + $commonArgs)
    if ($rc -ne 0) {
        throw ('Не удалось назначить статический IP {0}/{1}.' -f $IP, $Prefix)
    }
    $rc = Invoke-NetChild -Arguments (@('-Mode', 'verify-static') + $commonArgs)
    if ($rc -ne 0) {
        throw ('Проверка статического IP {0}/{1} не прошла.' -f $IP, $Prefix)
    }
}

function Initialize-StandaloneRemote {
    $hostAddress = Get-NxEnv 'NX_OPENWRT_SSH_HOST'
    if (-not $hostAddress) {
        throw 'Не определён адрес текущего OpenWrt-роутера.'
    }
    $authMode = Get-NxEnv 'NX_OPENWRT_AUTH_MODE' 'password'
    $secretFile = ''
    if ($authMode -eq 'password') {
        $secretFile = Get-NxEnv 'NETIS_ROOT_SECRET_FILE'
        if (-not $secretFile) {
            throw 'Не запрошен пароль root OpenWrt.'
        }
    }
    Set-RemoteContext -HostAddress $hostAddress -AuthMode $authMode -SecretFile $secretFile
    $check = Invoke-OpenSsh -HostAddress $hostAddress -Command 'echo nx31-ssh-ok' -TimeoutSec ([Math]::Max(8, (Get-NxIntEnv 'CFG_SSH_CONNECT_TIMEOUT' 5) + 5))
    if ($check.ExitCode -ne 0 -or $check.StdOut -notmatch 'nx31-ssh-ok') {
        $detail = (($check.StdErr + ' ' + $check.StdOut) -replace '\s+', ' ').Trim()
        throw ('SSH OpenWrt недоступен на {0}: {1}' -f $hostAddress, $detail)
    }
    Write-Ok ('SSH OpenWrt доступен: root@{0}.' -f $hostAddress)
}

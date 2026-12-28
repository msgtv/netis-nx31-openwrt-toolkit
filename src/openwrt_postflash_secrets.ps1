param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('prompt', 'clear')]
    [string]$Mode,
    [Parameter(Mandatory = $true)]
    [string]$File
)

$ErrorActionPreference = 'Stop'

function Set-PrivateFileAcl {
    param([string]$Path)
    $identity = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
    $acl = New-Object System.Security.AccessControl.FileSecurity
    $acl.SetAccessRuleProtection($true, $false)
    $rule = New-Object System.Security.AccessControl.FileSystemAccessRule(
        $identity,
        [System.Security.AccessControl.FileSystemRights]::FullControl,
        [System.Security.AccessControl.AccessControlType]::Allow
    )
    $acl.AddAccessRule($rule)
    Set-Acl -Path $Path -AclObject $acl
}

function Convert-SecureToPlain {
    param([System.Security.SecureString]$Secure)
    $bstr = [IntPtr]::Zero
    try {
        $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($Secure)
        return [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
    } finally {
        if ($bstr -ne [IntPtr]::Zero) {
            [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
        }
    }
}

function Test-HasNewLine {
    param([string]$Text)
    if ($null -eq $Text) { return $false }
    return ($Text.IndexOfAny([char[]]@(13, 10)) -ge 0)
}

try {
    if ($Mode -eq 'clear') {
        if (Test-Path -LiteralPath $File) {
            Remove-Item -LiteralPath $File -Force -ErrorAction Stop
        }
        exit 0
    }

    $wifiName = ''
    while ($true) {
        $wifiName = [string](Read-Host 'Введите имя Wi-Fi сети (2.4 ГГц; для 5 ГГц будет добавлено -5G)')
        $wifiName = $wifiName.Trim()
        if (-not $wifiName) {
            Write-Host '[ОШИБКА] Имя Wi-Fi не может быть пустым.' -ForegroundColor Red
            continue
        }
        if (Test-HasNewLine $wifiName) {
            Write-Host '[ОШИБКА] Имя Wi-Fi не должно содержать переводы строк.' -ForegroundColor Red
            continue
        }
        if ($wifiName -match '[\x00-\x1f\x7f]') {
            Write-Host '[ОШИБКА] Имя Wi-Fi содержит недопустимые управляющие символы.' -ForegroundColor Red
            continue
        }
        $len5g = [System.Text.Encoding]::UTF8.GetByteCount($wifiName + '-5G')
        if ($len5g -gt 32) {
            Write-Host '[ОШИБКА] Имя Wi-Fi с суффиксом -5G длиннее 32 байт. Введите более короткое имя.' -ForegroundColor Red
            continue
        }
        break
    }

    $wifiPass = ''
    while ($true) {
        $first = Read-Host 'Введите пароль Wi-Fi (8-63 символа)' -AsSecureString
        if ($first.Length -eq 0) {
            Write-Host '[ОШИБКА] Пароль Wi-Fi не может быть пустым.' -ForegroundColor Red
            continue
        }
        $second = Read-Host 'Повторите пароль Wi-Fi' -AsSecureString
        $p1 = Convert-SecureToPlain $first
        $p2 = Convert-SecureToPlain $second
        $first.Dispose()
        $second.Dispose()
        $equal = [string]::Equals($p1, $p2, [System.StringComparison]::Ordinal)
        $p2 = $null
        if (-not $equal) {
            Write-Host '[ОШИБКА] Пароли Wi-Fi не совпадают. Повторите ввод.' -ForegroundColor Yellow
            $p1 = $null
            continue
        }
        if ($p1.Length -lt 8 -or $p1.Length -gt 63) {
            Write-Host '[ОШИБКА] Пароль Wi-Fi должен быть длиной от 8 до 63 символов.' -ForegroundColor Red
            $p1 = $null
            continue
        }
        if (Test-HasNewLine $p1) {
            Write-Host '[ОШИБКА] Пароль Wi-Fi не должен содержать переводы строк.' -ForegroundColor Red
            $p1 = $null
            continue
        }
        $wifiPass = $p1
        $p1 = $null
        break
    }

    $subLink = ''
    while ($true) {
        $linkInput = Read-Host 'Введите ссылку на подписку VLESS ALGA VPN (sub_link; вставка: Ctrl+V или правая кнопка мыши)'
        $l1 = ([string]$linkInput).Trim()
        $linkInput = $null
        if (-not $l1) {
            Write-Host '[ОШИБКА] Ссылка подписки не может быть пустой.' -ForegroundColor Red
            continue
        }
        if (Test-HasNewLine $l1) {
            Write-Host '[ОШИБКА] Ссылка подписки не должна содержать переводы строк.' -ForegroundColor Red
            $l1 = $null
            continue
        }
        if ($l1 -match '\s') {
            Write-Host '[ОШИБКА] Ссылка подписки не должна содержать пробелы.' -ForegroundColor Red
            $l1 = $null
            continue
        }
        if ($l1 -notmatch '^https?://') {
            Write-Host '[ОШИБКА] Ссылка подписки должна начинаться с http:// или https://.' -ForegroundColor Red
            $l1 = $null
            continue
        }
        $subLink = $l1
        $l1 = $null
        break
    }

    $payload = [ordered]@{
        wifi_name = $wifiName
        wifi_pass = $wifiPass
        sub_link = $subLink
    }
    $json = $payload | ConvertTo-Json -Compress
    $plainBytes = [System.Text.Encoding]::UTF8.GetBytes($json)
    $encoded = [Convert]::ToBase64String($plainBytes)
    [Array]::Clear($plainBytes, 0, $plainBytes.Length)
    $securePayload = ConvertTo-SecureString -String $encoded -AsPlainText -Force
    $encrypted = ConvertFrom-SecureString -SecureString $securePayload
    $securePayload.Dispose()
    $json = $null
    $encoded = $null
    $wifiPass = $null
    $subLink = $null

    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $created = $false
    try {
        [System.IO.File]::WriteAllText($File, '', $utf8NoBom)
        $created = $true
        Set-PrivateFileAcl -Path $File
        [System.IO.File]::WriteAllText($File, $encrypted, $utf8NoBom)
    } catch {
        if ($created -and (Test-Path -LiteralPath $File)) {
            Remove-Item -LiteralPath $File -Force -ErrorAction SilentlyContinue
        }
        throw
    }
    $encrypted = $null
    Write-Host '[OK] Параметры Wi-Fi и ссылка подписки сохранены в защищённом виде.' -ForegroundColor Green
    exit 0
} catch {
    Write-Host ('[ОШИБКА] ' + $_.Exception.Message) -ForegroundColor Red
    exit 1
}

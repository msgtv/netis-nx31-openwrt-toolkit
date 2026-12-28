param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('prompt', 'decrypt', 'clear')]
    [string]$Mode,
    [Parameter(Mandatory = $true)]
    [string]$File,
    [string]$OutFile = ''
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

try {
    if ($Mode -eq 'clear') {
        if (Test-Path -LiteralPath $File) {
            Remove-Item -LiteralPath $File -Force -ErrorAction Stop
        }
        exit 0
    }

    if ($Mode -eq 'prompt') {
        $first = $null
        $second = $null
        $equal = $false
        do {
            $first = Read-Host 'Введите пароль администратора роутера' -AsSecureString
            if ($first.Length -eq 0) {
                Write-Host '[ОШИБКА] Пароль не может быть пустым.' -ForegroundColor Red
                continue
            }
            $second = Read-Host 'Повторите пароль администратора' -AsSecureString
            $p1 = Convert-SecureToPlain $first
            $p2 = Convert-SecureToPlain $second
            $equal = [string]::Equals($p1, $p2, [System.StringComparison]::Ordinal)
            $p1 = $null
            $p2 = $null
            if (-not $equal) {
                Write-Host '[ОШИБКА] Пароли не совпадают. Повторите ввод.' -ForegroundColor Yellow
            }
        } while (-not $equal)

        $encrypted = ConvertFrom-SecureString -SecureString $first
        $first.Dispose()
        $second.Dispose()

        $utf8 = New-Object System.Text.UTF8Encoding($false)
        $created = $false
        try {
            [System.IO.File]::WriteAllText($File, '', $utf8)
            $created = $true
            Set-PrivateFileAcl -Path $File
            [System.IO.File]::WriteAllText($File, $encrypted, $utf8)
        } catch {
            if ($created -and (Test-Path -LiteralPath $File)) {
                Remove-Item -LiteralPath $File -Force -ErrorAction SilentlyContinue
            }
            throw
        }
        exit 0
    }

    if ($Mode -eq 'decrypt') {
        if (-not $OutFile) {
            Write-Host '[ОШИБКА] Не указан выходной файл для расшифрованного пароля.' -ForegroundColor Red
            exit 1
        }
        if (-not (Test-Path -LiteralPath $File)) {
            Write-Host '[ОШИБКА] Зашифрованный файл пароля не найден.' -ForegroundColor Red
            exit 1
        }
        $encrypted = [System.IO.File]::ReadAllText($File, [System.Text.Encoding]::UTF8)
        $secure = ConvertTo-SecureString -String $encrypted
        $plain = Convert-SecureToPlain $secure
        $secure.Dispose()

        $utf8 = New-Object System.Text.UTF8Encoding($false)
        $created = $false
        try {
            [System.IO.File]::WriteAllText($OutFile, '', $utf8)
            $created = $true
            Set-PrivateFileAcl -Path $OutFile
            [System.IO.File]::WriteAllText($OutFile, $plain, $utf8)
        } catch {
            if ($created -and (Test-Path -LiteralPath $OutFile)) {
                Remove-Item -LiteralPath $OutFile -Force -ErrorAction SilentlyContinue
            }
            throw
        } finally {
            $plain = $null
        }
        exit 0
    }
} catch {
    Write-Host ('[ОШИБКА] ' + $_.Exception.Message) -ForegroundColor Red
    exit 1
}

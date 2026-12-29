param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('prompt', 'clear', 'decrypt')]
    [string]$Mode,
    [ValidateSet('admin', 'wifi', 'root-new', 'root-login', 'url')]
    [string]$Kind = 'admin',
    [Parameter(Mandatory = $true)]
    [string]$File,
    [string]$OutFile = ''
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'secrets_lib.ps1')

function Test-HasNewLine {
    param([string]$Text)
    if ($null -eq $Text) { return $false }
    return ($Text.IndexOfAny([char[]]@(13, 10)) -ge 0)
}

function Read-HiddenSecret {
    param(
        [Parameter(Mandatory = $true)][string]$Prompt,
        [string]$ConfirmPrompt = '',
        [int]$MinLength = 1,
        [int]$MaxLength = 0,
        [string]$ErrorLabel = 'Пароль'
    )
    while ($true) {
        $first = Read-Host $Prompt -AsSecureString
        if ($first.Length -lt $MinLength -or ($MaxLength -gt 0 -and $first.Length -gt $MaxLength)) {
            $first.Dispose()
            if ($MaxLength -gt 0) {
                Write-Host ("[ОШИБКА] {0} должен быть длиной от {1} до {2} символов." -f $ErrorLabel, $MinLength, $MaxLength) -ForegroundColor Red
            } else {
                Write-Host ("[ОШИБКА] {0} не может быть короче {1} символов." -f $ErrorLabel, $MinLength) -ForegroundColor Red
            }
            continue
        }
        $p1 = Convert-NxSecureToPlain -Secure $first
        $first.Dispose()
        if ((Test-HasNewLine $p1) -or ($p1 -match '[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]')) {
            Write-Host ("[ОШИБКА] {0} содержит недопустимые управляющие символы." -f $ErrorLabel) -ForegroundColor Red
            $p1 = $null
            continue
        }
        if ($ConfirmPrompt) {
            $second = Read-Host $ConfirmPrompt -AsSecureString
            $p2 = Convert-NxSecureToPlain -Secure $second
            $second.Dispose()
            $equal = [string]::Equals($p1, $p2, [System.StringComparison]::Ordinal)
            $p2 = $null
            if (-not $equal) {
                Write-Host ('[ОШИБКА] ' + $ErrorLabel + ' не совпадает. Повторите ввод.') -ForegroundColor Yellow
                $p1 = $null
                continue
            }
        }
        return $p1
    }
}

function Read-VisibleUrl {
    while ($true) {
        $value = [string](Read-Host 'Введите ссылку на подписку VLESS ALGA VPN (вставка: Ctrl+V или правая кнопка мыши)')
        $value = $value.Trim()
        if (-not $value) {
            Write-Host '[ОШИБКА] Ссылка подписки не может быть пустой.' -ForegroundColor Red
            continue
        }
        if ((Test-HasNewLine $value) -or ($value -match '\s')) {
            Write-Host '[ОШИБКА] Ссылка подписки не должна содержать пробелы и переводы строк.' -ForegroundColor Red
            continue
        }
        if ($value -notmatch '^https?://') {
            Write-Host '[ОШИБКА] Ссылка подписки должна начинаться с http:// или https://.' -ForegroundColor Red
            continue
        }
        return $value
    }
}

try {
    if ($Mode -eq 'clear') {
        if (Test-Path -LiteralPath $File) {
            Remove-Item -LiteralPath $File -Force -ErrorAction Stop
        }
        exit 0
    }

    if ($Mode -eq 'decrypt') {
        if (-not $OutFile) {
            throw 'Не указан выходной файл для расшифрованного секрета.'
        }
        $plain = Read-NxDpapiSecret -Path $File
        $created = $false
        try {
            $utf8 = New-Object System.Text.UTF8Encoding($false)
            [System.IO.File]::WriteAllText($OutFile, '', $utf8)
            $created = $true
            Set-NxPrivateFileAcl -Path $OutFile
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

    $secret = $null
    $successText = 'Секрет принят и сохранён в защищённом виде.'
    switch ($Kind) {
        'admin' {
            $secret = Read-HiddenSecret -Prompt 'Введите пароль администратора роутера' -ConfirmPrompt 'Повторите пароль администратора' -MinLength 1 -ErrorLabel 'Пароль администратора'
            $successText = 'Пароль администратора принят и сохранён в защищённом виде.'
        }
        'root-new' {
            $secret = Read-HiddenSecret -Prompt 'Введите новый пароль root для OpenWrt (не менее 8 символов)' -ConfirmPrompt 'Повторите новый пароль root' -MinLength 8 -ErrorLabel 'Пароль root'
            $successText = 'Новый пароль root принят и сохранён в защищённом виде.'
        }
        'root-login' {
            $secret = Read-HiddenSecret -Prompt 'Введите пароль root OpenWrt' -MinLength 1 -ErrorLabel 'Пароль root'
            $successText = 'Пароль root принят и сохранён в защищённом виде.'
        }
        'wifi' {
            $secret = Read-HiddenSecret -Prompt 'Введите пароль Wi-Fi (8-63 символа)' -ConfirmPrompt 'Повторите пароль Wi-Fi' -MinLength 8 -MaxLength 63 -ErrorLabel 'Пароль Wi-Fi'
            $successText = 'Пароль Wi-Fi принят и сохранён в защищённом виде.'
        }
        'url' {
            $secret = Read-VisibleUrl
            $successText = 'Ссылка подписки принята и сохранена в защищённом виде.'
        }
    }
    Write-NxDpapiSecret -Path $File -Plain $secret
    $secret = $null
    Write-Host ('[OK] ' + $successText) -ForegroundColor Green
    exit 0
} catch {
    Write-Host ('[ОШИБКА] ' + $_.Exception.Message) -ForegroundColor Red
    exit 1
}

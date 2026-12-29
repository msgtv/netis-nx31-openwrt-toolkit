function Set-NxPrivateFileAcl {
    param([Parameter(Mandatory = $true)][string]$Path)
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

function Convert-NxSecureToPlain {
    param([Parameter(Mandatory = $true)][System.Security.SecureString]$Secure)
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

function Read-NxDpapiSecret {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw 'Защищённый файл секрета не найден.'
    }
    $encrypted = [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
    if ([string]::IsNullOrWhiteSpace($encrypted)) {
        throw 'Защищённый файл секрета пуст.'
    }
    $secure = $null
    try {
        $secure = ConvertTo-SecureString -String $encrypted -ErrorAction Stop
        $plain = Convert-NxSecureToPlain -Secure $secure
        if ([string]::IsNullOrEmpty($plain)) {
            throw 'Не удалось расшифровать секрет.'
        }
        return $plain
    } finally {
        if ($null -ne $secure) {
            $secure.Dispose()
        }
    }
}

function Write-NxDpapiSecret {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Plain
    )
    $secure = $null
    $encrypted = $null
    $created = $false
    try {
        $secure = ConvertTo-SecureString -String $Plain -AsPlainText -Force
        $encrypted = ConvertFrom-SecureString -SecureString $secure
        $utf8 = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($Path, '', $utf8)
        $created = $true
        Set-NxPrivateFileAcl -Path $Path
        [System.IO.File]::WriteAllText($Path, $encrypted, $utf8)
    } catch {
        if ($created -and (Test-Path -LiteralPath $Path)) {
            Remove-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
        }
        throw
    } finally {
        if ($null -ne $secure) { $secure.Dispose() }
        $encrypted = $null
    }
}

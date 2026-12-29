param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('finalize', 'verify', 'latest', 'verify-file')]
    [string]$Action,
    [string]$Dir = '',
    [string]$File = '',
    [string]$Router = '',
    [string]$SshUser = '',
    [string]$SshMode = ''
)

$ErrorActionPreference = 'Stop'

function Get-ExpectedFiles {
    $names = @()
    foreach ($i in 0..5) {
        $value = [Environment]::GetEnvironmentVariable("CFG_BACKUP_MTD$i")
        if ([string]::IsNullOrWhiteSpace($value)) {
            throw "Не задано имя файла CFG_BACKUP_MTD$i."
        }
        $names += $value
    }
    return $names
}

function Test-GzipFile {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    $fi = Get-Item -LiteralPath $Path
    if ($fi.Length -le 0) { return $false }
    try {
        $fs = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::Read)
        try {
            $gz = New-Object System.IO.Compression.GZipStream($fs, [System.IO.Compression.CompressionMode]::Decompress)
            try {
                $buffer = New-Object byte[] 65536
                while ($true) {
                    $read = $gz.Read($buffer, 0, $buffer.Length)
                    if ($read -le 0) { break }
                }
            } finally {
                $gz.Dispose()
            }
        } finally {
            $fs.Dispose()
        }
        return $true
    } catch {
        return $false
    }
}

function Get-Sha256 {
    param([Parameter(Mandatory = $true)][string]$Path)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $fs = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::Read)
        try {
            $hash = $sha.ComputeHash($fs)
            return ([BitConverter]::ToString($hash) -replace '-', '').ToLowerInvariant()
        } finally {
            $fs.Dispose()
        }
    } finally {
        $sha.Dispose()
    }
}

function Write-TarGz {
    param(
        [Parameter(Mandatory = $true)][string]$ArchivePath,
        [Parameter(Mandatory = $true)][string]$SourceDir,
        [Parameter(Mandatory = $true)][string[]]$Names
    )
    if (Test-Path -LiteralPath $ArchivePath) { Remove-Item -LiteralPath $ArchivePath -Force -ErrorAction Stop }
    $fs = [System.IO.File]::Open($ArchivePath, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
    $gz = $null
    try {
        $gz = New-Object System.IO.Compression.GZipStream($fs, [System.IO.Compression.CompressionLevel]::Optimal, $true)
        $ascii = [System.Text.Encoding]::ASCII
        foreach ($name in $Names) {
            $full = Join-Path $SourceDir $name
            $fi = Get-Item -LiteralPath $full
            if ($fi.Length -le 0) { throw "Пустой файл для архива: $name" }
            $header = New-Object byte[] 512
            $nameBytes = $ascii.GetBytes($name)
            if ($nameBytes.Length -gt 100) { throw "Слишком длинное имя в tar: $name" }
            [Array]::Copy($nameBytes, 0, $header, 0, $nameBytes.Length)
            $mode = '0000644' + [char]0
            [Array]::Copy($ascii.GetBytes($mode), 0, $header, 100, 8)
            $uid = '0000000' + [char]0
            [Array]::Copy($ascii.GetBytes($uid), 0, $header, 108, 8)
            [Array]::Copy($ascii.GetBytes($uid), 0, $header, 116, 8)
            $sizeText = [Convert]::ToString($fi.Length, 8).PadLeft(11, '0') + [char]0
            [Array]::Copy($ascii.GetBytes($sizeText), 0, $header, 124, 12)
            $mtime = [Convert]::ToString([int][DateTimeOffset]::UtcNow.ToUnixTimeSeconds(), 8).PadLeft(11, '0') + [char]0
            [Array]::Copy($ascii.GetBytes($mtime), 0, $header, 136, 12)
            for ($i = 148; $i -lt 156; $i++) { $header[$i] = 32 }
            $header[156] = [byte][char]'0'
            $magic = $ascii.GetBytes("ustar`0" + "00")
            [Array]::Copy($magic, 0, $header, 257, 8)
            $sum = 0
            for ($i = 0; $i -lt 512; $i++) { $sum += [int]$header[$i] }
            $sumText = [Convert]::ToString($sum, 8).PadLeft(6, '0') + [char]0 + ' '
            [Array]::Copy($ascii.GetBytes($sumText), 0, $header, 148, 8)
            $gz.Write($header, 0, 512)
            $in = [System.IO.File]::Open($full, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::Read)
            try {
                $buffer = New-Object byte[] 65536
                $written = [int64]0
                while (($read = $in.Read($buffer, 0, $buffer.Length)) -gt 0) {
                    $gz.Write($buffer, 0, $read)
                    $written += $read
                }
                if ($written -ne $fi.Length) { throw "Файл изменился во время архивирования: $name" }
            } finally {
                $in.Dispose()
            }
            $pad = [int]((512 - ($fi.Length % 512)) % 512)
            if ($pad -gt 0) {
                $zero = New-Object byte[] $pad
                $gz.Write($zero, 0, $pad)
            }
        }
        $end = New-Object byte[] 1024
        $gz.Write($end, 0, 1024)
        $gz.Flush()
    } finally {
        if ($null -ne $gz) { $gz.Dispose() }
        $fs.Dispose()
    }
}

function Get-TarGzNames {
    param([Parameter(Mandatory = $true)][string]$ArchivePath)
    $names = New-Object System.Collections.Generic.List[string]
    $fs = [System.IO.File]::Open($ArchivePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::Read)
    try {
        $gz = New-Object System.IO.Compression.GZipStream($fs, [System.IO.Compression.CompressionMode]::Decompress)
        try {
            $header = New-Object byte[] 512
            while ($true) {
                $offset = 0
                while ($offset -lt 512) {
                    $read = $gz.Read($header, $offset, 512 - $offset)
                    if ($read -le 0) { break }
                    $offset += $read
                }
                if ($offset -eq 0) { break }
                if ($offset -ne 512) { throw 'Повреждённый tar-заголовок.' }
                $allZero = $true
                for ($i = 0; $i -lt 512; $i++) {
                    if ($header[$i] -ne 0) { $allZero = $false; break }
                }
                if ($allZero) { break }
                $nameText = [System.Text.Encoding]::ASCII.GetString($header, 0, 100)
                $zeroPos = $nameText.IndexOf([char]0)
                if ($zeroPos -ge 0) { $nameText = $nameText.Substring(0, $zeroPos) }
                if (-not $nameText) { throw 'Пустое имя в tar-архиве.' }
                $sizeText = [System.Text.Encoding]::ASCII.GetString($header, 124, 11).Trim([char]0, ' ')
                if (-not $sizeText) { $sizeText = '0' }
                $size = [Convert]::ToInt64($sizeText, 8)
                $names.Add($nameText)
                $skip = $size + ((512 - ($size % 512)) % 512)
                $buffer = New-Object byte[] 65536
                while ($skip -gt 0) {
                    $chunk = [int][Math]::Min([int64]$buffer.Length, $skip)
                    $read = $gz.Read($buffer, 0, $chunk)
                    if ($read -le 0) { throw 'Неожиданный конец tar-архива.' }
                    $skip -= $read
                }
            }
        } finally {
            $gz.Dispose()
        }
    } finally {
        $fs.Dispose()
    }
    return $names
}

function Test-BackupDirectory {
    param(
        [Parameter(Mandatory = $true)][string]$Directory,
        [switch]$RequireArchive
    )
    if (-not (Test-Path -LiteralPath $Directory -PathType Container)) { return $false }
    $names = Get-ExpectedFiles
    foreach ($name in $names) {
        $path = Join-Path $Directory $name
        if (-not (Test-GzipFile $path)) { return $false }
    }
    $archive = Join-Path $Directory 'backup.tar.gz'
    if (Test-Path -LiteralPath $archive -PathType Leaf) {
        try {
            if (-not (Test-GzipFile -Path $archive)) { return $false }
            $tarNames = @(Get-TarGzNames -ArchivePath $archive)
            foreach ($name in $names) {
                if ($tarNames -notcontains $name) { return $false }
            }
        } catch {
            return $false
        }
    } elseif ($RequireArchive) {
        return $false
    }
    $infoPath = Join-Path $Directory 'backup_info.txt'
    if ($RequireArchive -and -not (Test-Path -LiteralPath $infoPath -PathType Leaf)) {
        return $false
    }
    if (Test-Path -LiteralPath $infoPath -PathType Leaf) {
        $infoLines = [System.IO.File]::ReadAllLines($infoPath, [System.Text.Encoding]::UTF8)
        foreach ($line in $infoLines) {
            if ($line -match '^(\S+)\s+(\d+)\s+([0-9a-fA-F]{64})$') {
                $name = $Matches[1]
                $size = [int64]$Matches[2]
                $hash = $Matches[3].ToLowerInvariant()
                $path = Join-Path $Directory $name
                if ((Get-Item -LiteralPath $path).Length -ne $size) { return $false }
                if ((Get-Sha256 -Path $path) -ne $hash) { return $false }
            }
        }
    }
    return $true
}

try {
    if ($Action -eq 'verify-file') {
        if (-not $File -or -not (Test-GzipFile -Path $File)) {
            throw 'Файл не найден, пуст или не прошёл проверку gzip.'
        }
        exit 0
    }

    if ($Action -eq 'latest') {
        $root = [Environment]::GetEnvironmentVariable('CFG_BACKUP_DIR')
        $found = ''
        if ($root -and (Test-Path -LiteralPath $root -PathType Container)) {
            $dirs = @(Get-ChildItem -LiteralPath $root -Directory -Filter 'Netis_NX31_*' -ErrorAction SilentlyContinue | Sort-Object Name -Descending)
            foreach ($d in $dirs) {
                if (Test-BackupDirectory -Directory $d.FullName -RequireArchive) {
                    $found = $d.FullName
                    break
                }
            }
        }
        if (-not $found) {
            $legacy = [Environment]::GetEnvironmentVariable('CFG_LEGACY_BACKUP_DIR')
            if ($legacy -and (Test-BackupDirectory -Directory $legacy)) {
                $found = $legacy
            }
        }
        [Console]::Out.WriteLine($found)
        if (-not $found) { exit 1 }
        exit 0
    }

    if (-not $Dir) { throw 'Не указан каталог резервной копии.' }

    if ($Action -eq 'finalize') {
        $names = Get-ExpectedFiles
        if (-not (Test-BackupDirectory -Directory $Dir)) {
            throw 'Файлы резервной копии отсутствуют, пусты или не проходят проверку gzip.'
        }
        $archive = Join-Path $Dir 'backup.tar.gz'
        Write-TarGz -ArchivePath $archive -SourceDir $Dir -Names $names
        $tarNames = @(Get-TarGzNames -ArchivePath $archive)
        foreach ($name in $names) {
            if ($tarNames -notcontains $name) { throw "В tar-архиве нет файла: $name" }
        }
        $info = New-Object System.Collections.Generic.List[string]
        $info.Add('# Netis NX31 backup')
        $info.Add(('Created={0}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')))
        $info.Add(('Router={0}' -f $Router))
        $info.Add(('SSHUser={0}' -f $SshUser))
        $info.Add(('SSHMode={0}' -f $SshMode))
        $info.Add('Format=name size_bytes sha256')
        foreach ($name in $names) {
            $path = Join-Path $Dir $name
            $fi = Get-Item -LiteralPath $path
            $hash = Get-Sha256 -Path $path
            $info.Add(('{0} {1} {2}' -f $name, $fi.Length, $hash))
        }
        $infoPath = Join-Path $Dir 'backup_info.txt'
        [System.IO.File]::WriteAllLines($infoPath, $info, (New-Object System.Text.UTF8Encoding($false)))
        if (-not (Test-BackupDirectory -Directory $Dir -RequireArchive)) {
            throw 'Итоговая проверка резервной копии не пройдена.'
        }
        exit 0
    }

    if ($Action -eq 'verify') {
        $legacyDir = [Environment]::GetEnvironmentVariable('CFG_LEGACY_BACKUP_DIR')
        $requireArchive = $true
        if ($legacyDir) {
            $normalizedDir = $Dir.TrimEnd('\', '/')
            $normalizedLegacy = $legacyDir.TrimEnd('\', '/')
            if ([string]::Equals($normalizedDir, $normalizedLegacy, [System.StringComparison]::OrdinalIgnoreCase)) {
                $requireArchive = $false
            }
        }
        if (Test-BackupDirectory -Directory $Dir -RequireArchive:$requireArchive) {
            Write-Host ('[OK] Резервная копия проверена: {0}' -f $Dir) -ForegroundColor Green
            exit 0
        }
        throw 'Резервная копия не прошла проверку состава, gzip, tar или контрольных сумм.'
    }
} catch {
    Write-Host ('[ОШИБКА] ' + $_.Exception.Message) -ForegroundColor Red
    exit 1
}

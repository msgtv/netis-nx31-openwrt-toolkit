$ErrorActionPreference = 'Stop'
try {
    $source = @'
using System;
using System.Runtime.InteropServices;
public static class NxConsoleMode {
    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    public static extern IntPtr CreateFileW(string lpFileName, uint dwDesiredAccess, uint dwShareMode, IntPtr lpSecurityAttributes, uint dwCreationDisposition, uint dwFlagsAndAttributes, IntPtr hTemplateFile);
    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern IntPtr GetStdHandle(int nStdHandle);
    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool GetConsoleMode(IntPtr hConsoleHandle, out uint lpMode);
    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool SetConsoleMode(IntPtr hConsoleHandle, uint dwMode);
    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool CloseHandle(IntPtr hObject);
}
'@
    Add-Type -TypeDefinition $source -ErrorAction Stop
    $result = '0'

    $conout = [NxConsoleMode]::CreateFileW('CONOUT$', 0xC0000000, 3, [IntPtr]::Zero, 3, 0, [IntPtr]::Zero)
    if ($conout -ne [IntPtr]::Zero -and $conout -ne [IntPtr](-1)) {
        try {
            [uint32]$mode = 0
            if ([NxConsoleMode]::GetConsoleMode($conout, [ref]$mode)) {
                if (($mode -band 0x0004) -ne 0) {
                    $result = '1'
                } elseif ([NxConsoleMode]::SetConsoleMode($conout, ($mode -bor 0x0004))) {
                    $result = '1'
                }
            }
        } finally {
            [void][NxConsoleMode]::CloseHandle($conout)
        }
    }

    if ($result -ne '1') {
        $handle = [NxConsoleMode]::GetStdHandle(-11)
        if ($handle -ne [IntPtr]::Zero -and $handle -ne [IntPtr](-1)) {
            [uint32]$mode = 0
            if ([NxConsoleMode]::GetConsoleMode($handle, [ref]$mode)) {
                if (($mode -band 0x0004) -ne 0) {
                    $result = '1'
                } elseif ([NxConsoleMode]::SetConsoleMode($handle, ($mode -bor 0x0004))) {
                    $result = '1'
                }
            }
        }
    }

    Write-Output $result
} catch {
    Write-Output '0'
}

@echo off
chcp 866 >nul
rem Внутренние технические параметры и производные значения.
rem Не редактируйте этот файл для обычной настройки проекта.

if not defined NX_ROOT_DIR (
    echo [ERROR] NX_ROOT_DIR не задан. Запускайте проект через netis_nx31.bat.
    exit /b 1
)

rem --- Производные параметры LAN OpenWrt ---
set "NX_CFG_TMP=%NX_TEMP_DIR%\config_%RANDOM%_%RANDOM%.tmp"
powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_MODULES_DIR%\common\config_tools.ps1" -Action derive > "%NX_CFG_TMP%" 2> "%NX_CFG_TMP%.err"
if errorlevel 1 (
    if exist "%NX_CFG_TMP%.err" type "%NX_CFG_TMP%.err" >&2
    if exist "%NX_CFG_TMP%" del /f /q "%NX_CFG_TMP%" >nul 2>&1
    if exist "%NX_CFG_TMP%.err" del /f /q "%NX_CFG_TMP%.err" >nul 2>&1
    echo [ERROR] Не удалось рассчитать производные параметры сети из config.bat.
    exit /b 1
)
for /f "usebackq tokens=1,* delims==" %%A in ("%NX_CFG_TMP%") do set "%%A=%%B"
del /f /q "%NX_CFG_TMP%" >nul 2>&1
if exist "%NX_CFG_TMP%.err" del /f /q "%NX_CFG_TMP%.err" >nul 2>&1

rem --- Псевдонимы для совместимости с рабочими модулями ---
set "CFG_ROUTER_IP=%CFG_LAN_IP%"
set "CFG_HTTP_URL=http://%CFG_LAN_IP%"
set "CFG_QUICK_WIFI_SSID=%CFG_WIFI_SSID%"

rem --- Ресурсы и служебные пути ---
set "CFG_RESOURCES_DIR=%NX_RESOURCES_DIR%"
set "CFG_OPENSSH_DIR=%CFG_RESOURCES_DIR%\OpenSSH"
set "CFG_SSH=%CFG_OPENSSH_DIR%\ssh.exe"
set "CFG_SCP=%CFG_OPENSSH_DIR%\scp.exe"
set "CFG_SSHPASS=%CFG_OPENSSH_DIR%\sshpass.exe"
set "CFG_SSH_KEYGEN=%CFG_OPENSSH_DIR%\ssh-keygen.exe"
set "CFG_SSH_KEYSCAN=%CFG_OPENSSH_DIR%\ssh-keyscan.exe"
set "CFG_DATA_DIR=%CFG_RESOURCES_DIR%\Data"
set "CFG_TFTPD_DIR=%CFG_RESOURCES_DIR%\tftpd"
set "CFG_TFTPD_BAT=%CFG_TFTPD_DIR%\tftpd64.bat"
set "CFG_TFTPD_EXE=%CFG_TFTPD_DIR%\tftpd64.exe"
set "CFG_API_MODULE=%CFG_RESOURCES_DIR%\api\router_api.ps1"
set "CFG_BACKUP_DIR=%NX_ROOT_DIR%\backups"
set "CFG_LEGACY_BACKUP_DIR=%NX_ROOT_DIR%\src\Backup"

exit /b 0

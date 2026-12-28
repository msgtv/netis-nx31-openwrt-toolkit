@echo off
setlocal EnableExtensions DisableDelayedExpansion

chcp 866 >nul

set "BASE_DIR=%~dp0"
for %%I in ("%BASE_DIR%..") do set "ROOT_DIR=%%~fI"
if not exist "%ROOT_DIR%\config.bat" (
    echo [ERROR] Не найден config.bat в корне набора.
    set "NX_POST_RC=1"
    goto :finish
)
if not exist "%BASE_DIR%console.bat" (
    echo [ERROR] Не найден console.bat рядом с openwrt_postflash.bat.
    set "NX_POST_RC=1"
    goto :finish
)
call "%BASE_DIR%console.bat"
call "%ROOT_DIR%\config.bat"
if errorlevel 1 (
    set "NX_POST_RC=1"
    goto :finish
)

net session >nul 2>&1
if errorlevel 1 (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Скрипт требует прав администратора."
    set "NX_POST_RC=1"
    goto :finish
)
if not exist "%BASE_DIR%openwrt_postflash.ps1" (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Не найден openwrt_postflash.ps1."
    set "NX_POST_RC=1"
    goto :finish
)
if not exist "%BASE_DIR%net.ps1" (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Не найден net.ps1."
    set "NX_POST_RC=1"
    goto :finish
)
if not exist "%CFG_SSH%" (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Не найден ssh.exe: %CFG_SSH%"
    set "NX_POST_RC=1"
    goto :finish
)

if not defined NETIS_POSTFLASH_SECRET_FILE (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Не запрошены параметры Wi-Fi и ссылка подписки. Запускайте через netis_nx31_full_setup.bat."
    set "NX_POST_RC=1"
    goto :finish
)
if not exist "%NETIS_POSTFLASH_SECRET_FILE%" (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Защищённый файл параметров postflash не найден. Запускайте через netis_nx31_full_setup.bat."
    set "NX_POST_RC=1"
    goto :finish
)
if not defined NET_ADAPTER_NAME (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Не определено имя Ethernet-адаптера. Запускайте через netis_nx31_full_setup.bat."
    set "NX_POST_RC=1"
    goto :finish
)
if not defined NET_IF_INDEX (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Не определён индекс Ethernet-адаптера. Запускайте через netis_nx31_full_setup.bat."
    set "NX_POST_RC=1"
    goto :finish
)

call "%BASE_DIR%console.bat" STEP "[STEP] Автоматическая настройка OpenWrt после прошивки..."
powershell -NoProfile -ExecutionPolicy Bypass -File "%BASE_DIR%openwrt_postflash.ps1" -SecretFile "%NETIS_POSTFLASH_SECRET_FILE%" -NetScript "%BASE_DIR%net.ps1" -SshExe "%CFG_SSH%" -InterfaceName "%NET_ADAPTER_NAME%" -InterfaceIndex %NET_IF_INDEX% -SshPort %CFG_SSH_PORT% -SshConnectTimeout %CFG_SSH_CONNECT_TIMEOUT% -PollSec %CFG_POLL_INTERVAL% -DhcpTimeout %CFG_DHCP_TIMEOUT% -RouterReadyTimeout %CFG_ROUTER_READY_TIMEOUT% -PostLanIp "%CFG_POSTFLASH_LAN_IP%" -PostLanMask "%CFG_POSTFLASH_LAN_MASK%" -PostLanPrefix %CFG_POSTFLASH_LAN_PREFIX%
set "NX_POST_RC=%ERRORLEVEL%"
if not "%NX_POST_RC%"=="0" (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Настройка OpenWrt после прошивки завершилась ошибкой (код %NX_POST_RC%)."
    goto :finish
)
call "%BASE_DIR%console.bat" SUCCESS "[SUCCESS] Настройка OpenWrt после прошивки завершена."

:finish
if defined NETIS_POSTFLASH_SECRET_FILE if exist "%NETIS_POSTFLASH_SECRET_FILE%" del /f /q "%NETIS_POSTFLASH_SECRET_FILE%" >nul 2>&1
chcp 866 >nul
if not defined NX_POST_RC set "NX_POST_RC=1"
endlocal & set "NETIS_POSTFLASH_SECRET_FILE=" & exit /b %NX_POST_RC%

@echo off
rem Выбор способа входа OpenWrt: беспарольный root или пароль root из DPAPI.
chcp 866 >nul

if not defined NX_ROOT_DIR for %%I in ("%~dp0..\..") do set "NX_ROOT_DIR=%%~fI"
call "%NX_ROOT_DIR%\modules\common\init.bat" admin
if errorlevel 1 exit /b 1

set "NX_OPENWRT_SSH_HOST=%~1"
if not defined NX_OPENWRT_SSH_HOST set "NX_OPENWRT_SSH_HOST=%NET_ROUTER_IP%"
if not defined NX_OPENWRT_SSH_HOST set "NX_OPENWRT_SSH_HOST=%CFG_LAN_IP%"
if not defined NX_OPENWRT_SSH_HOST (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Не определён адрес OpenWrt-роутера."
    exit /b 1
)

call "%NX_MODULES_DIR%\common\ssh.bat" wait-open "%NX_OPENWRT_SSH_HOST%" "%CFG_OPENWRT_SSH_USER%" 1 0
if not errorlevel 1 (
    set "NX_OPENWRT_AUTH_MODE=open"
    call "%NX_MODULES_DIR%\common\console.bat" INFO "SSH OpenWrt доступен без пароля: %CFG_OPENWRT_SSH_USER%@%NX_OPENWRT_SSH_HOST%."
    exit /b 0
)

call "%NX_MODULES_DIR%\common\console.bat" INFO "SSH без пароля недоступен. Требуется пароль root OpenWrt."
call "%NX_MODULES_DIR%\common\secrets.bat" ensure root-login
if errorlevel 1 exit /b 1
call "%NX_MODULES_DIR%\common\ssh.bat" wait-auth "%NETIS_ROOT_SECRET_FILE%" "%NX_OPENWRT_SSH_HOST%" "%CFG_OPENWRT_SSH_USER%" 1 0
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\secrets.bat" clear root-login
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Не удалось войти в OpenWrt по SSH с паролем root."
    exit /b 1
)
set "NX_OPENWRT_AUTH_MODE=password"
call "%NX_MODULES_DIR%\common\console.bat" SUCCESS "SSH OpenWrt доступен с паролем root: %CFG_OPENWRT_SSH_USER%@%NX_OPENWRT_SSH_HOST%."
exit /b 0

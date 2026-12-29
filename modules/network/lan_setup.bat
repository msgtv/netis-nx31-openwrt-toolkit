@echo off
rem Настройка LAN OpenWrt на 192.168.112.1 и переподключение ПК.
chcp 866 >nul

if not defined NX_ROOT_DIR for %%I in ("%~dp0..\..") do set "NX_ROOT_DIR=%%~fI"
call "%NX_ROOT_DIR%\modules\common\init.bat" admin
if errorlevel 1 exit /b 1

call "%NX_MODULES_DIR%\common\console.bat" STEP "Определение текущего подключения к OpenWrt..."
call "%NX_MODULES_DIR%\common\network_detection.bat"
if errorlevel 1 goto :fail
call "%NX_MODULES_DIR%\common\openwrt_auth.bat" "%NET_ROUTER_IP%"
if errorlevel 1 goto :fail

powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_MODULES_DIR%\system\openwrt_actions.ps1" -Action lan
set "NX_LAN_RC=%ERRORLEVEL%"
chcp 866 >nul
if not "%NX_LAN_RC%"=="0" (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Настройка LAN OpenWrt завершилась ошибкой (код %NX_LAN_RC%)."
    goto :fail
)

call "%NX_MODULES_DIR%\common\console.bat" STEP "Проверка HTTP/LuCI на %CFG_LAN_IP%..."
powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_MODULES_DIR%\common\net.ps1" -Mode test-web -TargetIP "%CFG_LAN_IP%" -TimeoutSec "%CFG_ROUTER_READY_TIMEOUT%" -PollSec "%CFG_POLL_INTERVAL%"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "HTTP/LuCI недоступен на %CFG_LAN_IP% после смены LAN."
    goto :fail
)
chcp 866 >nul

set "NET_ROUTER_IP=%CFG_LAN_IP%"
set "NET_GATEWAY=%CFG_LAN_IP%"
if "%CFG_LAN_DHCP_ENABLED%"=="1" set "NET_DHCP=1"
call "%NX_MODULES_DIR%\common\console.bat" SUCCESS "LAN OpenWrt настроен: %CFG_LAN_IP%/%CFG_LAN_PREFIX%, SSH и HTTP/LuCI доступны."
exit /b 0

:fail
set "NX_LAN_RC=1"
call "%NX_MODULES_DIR%\common\logging.bat" write ERROR "lan_setup завершён с ошибкой."
exit /b 1

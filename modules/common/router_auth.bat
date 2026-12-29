@echo off
rem Выбор и проверка SSH-доступа к текущему роутеру.
rem Использование: router_auth.bat [prompt|stock|openwrt] [host]
chcp 866 >nul

if not defined NX_ROOT_DIR for %%I in ("%~dp0..\..") do set "NX_ROOT_DIR=%%~fI"
call "%NX_ROOT_DIR%\modules\common\init.bat" admin
if errorlevel 1 exit /b 1

set "RA_PROFILE=%~1"
if not defined RA_PROFILE set "RA_PROFILE=prompt"
set "RA_HOST=%~2"
if not defined RA_HOST set "RA_HOST=%NET_ROUTER_IP%"
if not defined RA_HOST set "RA_HOST=%CFG_ROUTER_IP%"
if not defined RA_HOST (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Не определён адрес роутера для SSH-подключения."
    exit /b 1
)

if /i "%RA_PROFILE%"=="prompt" goto :choose
if /i "%RA_PROFILE%"=="stock" goto :stock
if /i "%RA_PROFILE%"=="openwrt" goto :openwrt
call "%NX_MODULES_DIR%\common\console.bat" ERROR "router_auth.bat: неизвестный профиль %RA_PROFILE%."
exit /b 1

:choose
set "RA_CHOICE="
set /p "RA_CHOICE=Текущая прошивка роутера: [1] Stock Netis (SSH admin), [2] OpenWrt (SSH root): "
for /f "tokens=1" %%A in ("%RA_CHOICE%") do set "RA_CHOICE=%%A"
if "%RA_CHOICE%"=="1" goto :stock
if "%RA_CHOICE%"=="2" goto :openwrt
call "%NX_MODULES_DIR%\common\console.bat" WARNING "Введите 1 или 2."
goto :choose

:stock
call "%NX_MODULES_DIR%\common\secrets.bat" ensure admin
if errorlevel 1 exit /b 1
call "%NX_MODULES_DIR%\common\ssh.bat" wait-auth "%NETIS_SECRET_FILE%" "%RA_HOST%" "%CFG_STOCK_SSH_USER%" "%CFG_MAX_RETRIES%" 0
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\secrets.bat" clear admin
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Не удалось войти в stock-роутер по SSH: %CFG_STOCK_SSH_USER%@%RA_HOST%."
    exit /b 1
)
set "NX_AUTH_HOST=%RA_HOST%"
set "NX_AUTH_USER=%CFG_STOCK_SSH_USER%"
set "NX_AUTH_MODE=password"
set "NX_AUTH_SECRET_FILE=%NETIS_SECRET_FILE%"
call "%NX_MODULES_DIR%\common\console.bat" SUCCESS "SSH-доступ подтверждён: %NX_AUTH_USER%@%NX_AUTH_HOST%."
exit /b 0

:openwrt
call "%NX_MODULES_DIR%\common\openwrt_auth.bat" "%RA_HOST%"
if errorlevel 1 exit /b 1
set "NX_AUTH_HOST=%RA_HOST%"
set "NX_AUTH_USER=%CFG_OPENWRT_SSH_USER%"
set "NX_AUTH_MODE=%NX_OPENWRT_AUTH_MODE%"
if /i "%NX_AUTH_MODE%"=="open" set "NX_AUTH_SECRET_FILE="
if /i "%NX_AUTH_MODE%"=="password" set "NX_AUTH_SECRET_FILE=%NETIS_ROOT_SECRET_FILE%"
exit /b 0

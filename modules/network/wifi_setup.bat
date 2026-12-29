@echo off
rem Настройка Wi-Fi OpenWrt 2.4 и 5 ГГц через UCI.
chcp 866 >nul

if not defined NX_ROOT_DIR for %%I in ("%~dp0..\..") do set "NX_ROOT_DIR=%%~fI"
call "%NX_ROOT_DIR%\modules\common\init.bat" admin
if errorlevel 1 exit /b 1

if /i not "%CFG_WIFI_2G_ENABLED%"=="1" if /i not "%CFG_WIFI_5G_ENABLED%"=="1" (
    call "%NX_MODULES_DIR%\common\console.bat" WARNING "Wi-Fi отключён для обоих диапазонов в config.bat. Настройки не изменяются."
    exit /b 0
)

call "%NX_MODULES_DIR%\common\console.bat" STEP "Определение текущего подключения к OpenWrt..."
call "%NX_MODULES_DIR%\common\network_detection.bat"
if errorlevel 1 goto :fail
call "%NX_MODULES_DIR%\common\openwrt_auth.bat" "%NET_ROUTER_IP%"
if errorlevel 1 goto :fail

call "%NX_MODULES_DIR%\common\secrets.bat" ensure wifi
if errorlevel 1 goto :fail

powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_MODULES_DIR%\system\openwrt_actions.ps1" -Action wifi
set "NX_WIFI_RC=%ERRORLEVEL%"
chcp 866 >nul
if not "%NX_WIFI_RC%"=="0" (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Настройка Wi-Fi завершилась ошибкой (код %NX_WIFI_RC%)."
    goto :fail
)
call "%NX_MODULES_DIR%\common\console.bat" SUCCESS "Wi-Fi OpenWrt настроен согласно config.bat."
exit /b 0

:fail
call "%NX_MODULES_DIR%\common\logging.bat" write ERROR "wifi_setup завершён с ошибкой."
exit /b 1

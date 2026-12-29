@echo off
rem Автоматическая настройка OpenWrt после sysupgrade.
chcp 866 >nul

if not defined NX_ROOT_DIR for %%I in ("%~dp0..\..") do set "NX_ROOT_DIR=%%~fI"
call "%NX_ROOT_DIR%\modules\common\init.bat" admin
if errorlevel 1 exit /b 1

if not defined NET_ADAPTER_NAME (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Не определён Ethernet-адаптер. Сначала выполните настройку сети."
    exit /b 1
)
if not defined NET_IF_INDEX (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Не определён индекс Ethernet-адаптера. Сначала выполните настройку сети."
    exit /b 1
)

if /i "%CFG_WIFI_2G_ENABLED%"=="1" goto :need_wifi
if /i "%CFG_WIFI_5G_ENABLED%"=="1" goto :need_wifi
goto :wifi_done
:need_wifi
call "%NX_MODULES_DIR%\common\secrets.bat" ensure wifi
if errorlevel 1 goto :fail
:wifi_done

call "%NX_MODULES_DIR%\common\secrets.bat" ensure root-new
if errorlevel 1 goto :fail

if /i "%CFG_INSTALL_PODKOP%"=="1" (
    call "%NX_MODULES_DIR%\common\secrets.bat" ensure url
    if errorlevel 1 goto :fail
)

powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_MODULES_DIR%\system\openwrt_actions.ps1" -Action postflash
set "NX_POST_RC=%ERRORLEVEL%"
chcp 866 >nul
if not "%NX_POST_RC%"=="0" (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Настройка OpenWrt после прошивки завершилась ошибкой (код %NX_POST_RC%)."
    goto :fail
)

call "%NX_MODULES_DIR%\common\console.bat" SUCCESS "Настройка OpenWrt после прошивки завершена."
call "%NX_MODULES_DIR%\common\secrets.bat" clear-all
exit /b 0

:fail
call "%NX_MODULES_DIR%\common\secrets.bat" clear-all
call "%NX_MODULES_DIR%\common\logging.bat" write ERROR "postflash_setup завершён с ошибкой."
exit /b 1

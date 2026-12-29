@echo off
rem Полный автоматизированный сценарий: сеть -> backup -> прошивка -> postflash -> HTTP.
chcp 866 >nul

if not defined NX_ROOT_DIR for %%I in ("%~dp0..\..") do set "NX_ROOT_DIR=%%~fI"
call "%NX_ROOT_DIR%\modules\common\init.bat" admin
if errorlevel 1 exit /b 1

call "%NX_MODULES_DIR%\common\console.bat" SECTION "Полный комплекс" "Netis NX31 -> OpenWrt 25.12.5"

call "%NX_MODULES_DIR%\common\logging.bat" write INFO "Сценарий: Полный комплекс."
call "%NX_MODULES_DIR%\common\secrets.bat" clear-all >nul 2>&1

call "%NX_ROOT_DIR%\modules\network\network_setup.bat"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Этап настройки сети не завершён. Полный комплекс остановлен до прошивки."
    goto :fail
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

set "NX_BACKUP_PROFILE=stock"
call "%NX_ROOT_DIR%\modules\backup\backup.bat" create
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Резервное копирование не завершено. Полный комплекс остановлен."
    goto :fail
)

call "%NX_ROOT_DIR%\modules\firmware\firmware_menu.bat" chain
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Этап прошивки не завершён. Полный комплекс остановлен."
    goto :fail
)

call "%NX_ROOT_DIR%\modules\system\postflash_setup.bat"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Настройка OpenWrt после прошивки не завершена."
    goto :fail
)

call "%NX_ROOT_DIR%\modules\diagnostics\test_http.bat" "%CFG_HTTP_URL%"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Итоговая проверка HTTP/LuCI не пройдена."
    goto :fail
)

call "%NX_MODULES_DIR%\common\console.bat" SUCCESS "Полный комплекс выполнен успешно."
call "%NX_MODULES_DIR%\common\logging.bat" write INFO "Полный комплекс завершён успешно."
exit /b 0

:fail
call "%NX_MODULES_DIR%\common\console.bat" WARNING "Полный комплекс остановлен из-за ошибки."
call "%NX_MODULES_DIR%\common\logging.bat" write ERROR "Полный комплекс остановлен."
exit /b 1

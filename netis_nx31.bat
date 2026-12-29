@echo off
chcp 866 >nul
setlocal EnableExtensions DisableDelayedExpansion

set "NX_ROOT_DIR="
for %%I in ("%~dp0.") do set "NX_ROOT_DIR=%%~fI"

net session >nul 2>&1
if errorlevel 1 (
    echo Требуются права администратора. Запуск с повышением прав...
    if /i "%~1"=="full" (
        powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%NX_ROOT_DIR%\netis_nx31.bat' -ArgumentList 'full' -Verb RunAs"
    ) else (
        powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%NX_ROOT_DIR%\netis_nx31.bat' -Verb RunAs"
    )
    exit /b
)

set "NX_START_FULL=0"
if /i "%~1"=="full" set "NX_START_FULL=1"

call "%NX_ROOT_DIR%\modules\common\init.bat" admin
if errorlevel 1 (
    pause
    exit /b 1
)

if "%NX_START_FULL%"=="1" goto :run_full_from_start

:menu
call :reset_runtime
call "%NX_MODULES_DIR%\common\console.bat"
echo.
echo %Cyan%====================================================%Reset%
echo %Cyan%          NETIS NX31 - OPENWRT TOOLKIT%Reset%
echo %Cyan%====================================================%Reset%
echo.
echo  [1] Полный комплекс
echo  [2] Quick Setup + настройка сети
echo  [3] Резервное копирование
echo  [4] Прошивка роутера
echo  [5] Настройка сети на 112
echo  [6] Настройка Wi-Fi
echo  [7] Русификация OpenWrt
echo  [8] Установка и настройка Podkop
echo.
echo  [9] Диагностика и проверка подключения
echo  [0] Выход
echo.
echo %Cyan%====================================================%Reset%
set "MENU_CHOICE="
set /p "MENU_CHOICE= Выберите действие: "
if defined MENU_CHOICE for /f "tokens=1" %%A in ("%MENU_CHOICE%") do set "MENU_CHOICE=%%A"
if "%MENU_CHOICE%"=="0" goto :exit
if "%MENU_CHOICE%"=="1" goto :menu_full
if "%MENU_CHOICE%"=="2" goto :menu_network
if "%MENU_CHOICE%"=="3" goto :menu_backup
if "%MENU_CHOICE%"=="4" goto :menu_firmware
if "%MENU_CHOICE%"=="5" goto :menu_lan
if "%MENU_CHOICE%"=="6" goto :menu_wifi
if "%MENU_CHOICE%"=="7" goto :menu_russian
if "%MENU_CHOICE%"=="8" goto :menu_podkop
if "%MENU_CHOICE%"=="9" goto :menu_diagnostics
call "%NX_MODULES_DIR%\common\console.bat" WARNING "Некорректный ввод. Введите номер от 0 до 9."
goto :menu

:run_full_from_start
set "NX_START_FULL=0"
goto :menu_full

:menu_full
set "NX_SCENARIO_NAME=Полный комплекс"
set "NX_SCENARIO_START=%time%"
call "%NX_ROOT_DIR%\modules\system\full_setup.bat"
set "NX_SCENARIO_RC=%ERRORLEVEL%"
goto :after_scenario

:menu_network
set "NX_SCENARIO_NAME=Quick Setup + настройка сети"
set "NX_SCENARIO_START=%time%"
call "%NX_ROOT_DIR%\modules\network\network_setup.bat"
set "NX_SCENARIO_RC=%ERRORLEVEL%"
goto :after_scenario

:menu_backup
set "NX_SCENARIO_NAME=Резервное копирование"
set "NX_SCENARIO_START=%time%"
call "%NX_ROOT_DIR%\modules\backup\backup.bat" menu
set "NX_SCENARIO_RC=%ERRORLEVEL%"
goto :after_scenario

:menu_firmware
set "NX_SCENARIO_NAME=Прошивка роутера"
set "NX_SCENARIO_START=%time%"
call "%NX_ROOT_DIR%\modules\firmware\firmware_menu.bat"
set "NX_SCENARIO_RC=%ERRORLEVEL%"
goto :after_scenario

:menu_lan
set "NX_SCENARIO_NAME=Настройка сети на 112"
set "NX_SCENARIO_START=%time%"
call "%NX_ROOT_DIR%\modules\network\lan_setup.bat"
set "NX_SCENARIO_RC=%ERRORLEVEL%"
goto :after_scenario

:menu_wifi
set "NX_SCENARIO_NAME=Настройка Wi-Fi"
set "NX_SCENARIO_START=%time%"
call "%NX_ROOT_DIR%\modules\network\wifi_setup.bat"
set "NX_SCENARIO_RC=%ERRORLEVEL%"
goto :after_scenario

:menu_russian
set "NX_SCENARIO_NAME=Русификация OpenWrt"
set "NX_SCENARIO_START=%time%"
call "%NX_ROOT_DIR%\modules\system\russian_language.bat"
set "NX_SCENARIO_RC=%ERRORLEVEL%"
goto :after_scenario

:menu_podkop
set "NX_SCENARIO_NAME=Установка и настройка Podkop"
set "NX_SCENARIO_START=%time%"
call "%NX_ROOT_DIR%\modules\system\podkop.bat"
set "NX_SCENARIO_RC=%ERRORLEVEL%"
goto :after_scenario

:menu_diagnostics
set "NX_SCENARIO_NAME=Диагностика и проверка подключения"
set "NX_SCENARIO_START=%time%"
call "%NX_ROOT_DIR%\modules\diagnostics\diagnostics.bat"
set "NX_SCENARIO_RC=%ERRORLEVEL%"
goto :after_scenario

:after_scenario
call "%NX_MODULES_DIR%\common\errors.bat" cleanup
call :reset_runtime_keep_result
if "%NX_SCENARIO_RC%"=="0" (
    call "%NX_MODULES_DIR%\common\console.bat" RESULT OK "%NX_SCENARIO_NAME%" 0 "%NX_SCENARIO_START%" "%time%"
) else (
    call "%NX_MODULES_DIR%\common\console.bat" RESULT ABORT "%NX_SCENARIO_NAME% (код %NX_SCENARIO_RC%)" "%NX_SCENARIO_RC%" "%NX_SCENARIO_START%" "%time%"
)
call "%NX_MODULES_DIR%\common\logging.bat" write INFO "Сценарий %NX_SCENARIO_NAME% завершён с кодом %NX_SCENARIO_RC%."
echo.
call "%NX_MODULES_DIR%\common\console.bat" INFO "Нажмите любую клавишу для возврата в главное меню..."
pause >nul
goto :menu

:reset_runtime
set "NET_ADAPTER_NAME="
set "NET_IF_INDEX="
set "NET_IPV4="
set "NET_MASK="
set "NET_PREFIX="
set "NET_GATEWAY="
set "NET_ROUTER_IP="
set "NET_DHCP="
set "NX_AUTH_HOST="
set "NX_AUTH_USER="
set "NX_AUTH_MODE="
set "NX_AUTH_SECRET_FILE="
set "NX_OPENWRT_SSH_HOST="
set "NX_OPENWRT_AUTH_MODE="
set "NX_VERIFIED_BACKUP_DIR="
set "NX_LAST_BACKUP_DIR="
set "NX_BACKUP_PROFILE="
set "NX_TFTPD_STARTED="
set "NX_SCENARIO_NAME="
set "NX_SCENARIO_RC="
set "NX_SCENARIO_START="
set "NX_LAST_ERROR="
exit /b 0

:reset_runtime_keep_result
set "NET_ADAPTER_NAME="
set "NET_IF_INDEX="
set "NET_IPV4="
set "NET_MASK="
set "NET_PREFIX="
set "NET_GATEWAY="
set "NET_ROUTER_IP="
set "NET_DHCP="
set "NX_AUTH_HOST="
set "NX_AUTH_USER="
set "NX_AUTH_MODE="
set "NX_AUTH_SECRET_FILE="
set "NX_OPENWRT_SSH_HOST="
set "NX_OPENWRT_AUTH_MODE="
set "NX_VERIFIED_BACKUP_DIR="
set "NX_LAST_BACKUP_DIR="
set "NX_BACKUP_PROFILE="
set "NX_TFTPD_STARTED="
exit /b 0

:exit
call "%NX_MODULES_DIR%\common\errors.bat" cleanup
call "%NX_MODULES_DIR%\common\console.bat" SUCCESS "Выход из toolkit."
endlocal
exit /b 0

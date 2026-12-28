@echo off
setlocal EnableExtensions DisableDelayedExpansion

chcp 866 >nul

set "BASE_DIR=%~dp0"
for %%I in ("%BASE_DIR%..") do set "ROOT_DIR=%%~fI"
if not exist "%ROOT_DIR%\config.bat" (
    echo [ERROR] Не найден config.bat в корне набора.
    set "NX_REC_RC=1"
    goto :finish
)
if not exist "%BASE_DIR%console.bat" (
    echo [ERROR] Не найден console.bat рядом с network_reconfigure.bat.
    set "NX_REC_RC=1"
    goto :finish
)
call "%BASE_DIR%console.bat"
call "%ROOT_DIR%\config.bat"
if errorlevel 1 (
    set "NX_REC_RC=1"
    goto :finish
)

if not "%NX_INITIAL_SETUP_DONE%"=="1" (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Смена LAN разрешена только после успешного Quick Setup через Reverse API."
    set "NX_REC_RC=1"
    goto :finish
)
if not defined NET_ROUTER_IP (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Не определён текущий IP роутера."
    set "NX_REC_RC=1"
    goto :finish
)
if not defined NET_IF_INDEX (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Не определён индекс выбранного Ethernet-адаптера."
    set "NX_REC_RC=1"
    goto :finish
)
if not defined NET_ADAPTER_NAME (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Не определено имя выбранного Ethernet-адаптера."
    set "NX_REC_RC=1"
    goto :finish
)
if not defined NETIS_SECRET_FILE (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Пароль администратора не запрошен."
    set "NX_REC_RC=1"
    goto :finish
)
if not exist "%NETIS_SECRET_FILE%" (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Защищённый файл пароля не найден."
    set "NX_REC_RC=1"
    goto :finish
)

if /i not "%CFG_API_READY%"=="1" goto :api_not_ready
set "NX_API_SCRIPT=%BASE_DIR%%CFG_API_MODULE%"
if not exist "%NX_API_SCRIPT%" goto :api_not_ready

call "%BASE_DIR%console.bat" STEP "[STEP] Повторная проверка готовности Reverse API..."
powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_API_SCRIPT%" -Action Check
set "NX_API_CHECK_RC=%ERRORLEVEL%"
if "%NX_API_CHECK_RC%"=="3" goto :api_not_ready
if not "%NX_API_CHECK_RC%"=="0" goto :api_check_error

call "%BASE_DIR%console.bat" STEP "[STEP] Смена LAN на %CFG_LAN_IP%/%CFG_LAN_PREFIX% и включение DHCP через Reverse API..."
powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_API_SCRIPT%" -Action SetLan
set "NX_API_RC=%ERRORLEVEL%"
if "%NX_API_RC%"=="3" goto :api_not_ready
if not "%NX_API_RC%"=="0" goto :api_setlan_error

call "%BASE_DIR%console.bat" STEP "[STEP] Ожидание применения LAN-настроек и восстановления Ethernet..."
powershell -NoProfile -ExecutionPolicy Bypass -File "%BASE_DIR%net.ps1" -Mode wait-link -InterfaceName "%NET_ADAPTER_NAME%" -InterfaceIndex "%NET_IF_INDEX%" -TimeoutSec "%CFG_LINK_TIMEOUT%" -PollSec "%CFG_POLL_INTERVAL%"
if errorlevel 1 (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Ethernet-соединение не восстановилось за %CFG_LINK_TIMEOUT% с."
    set "NX_REC_RC=1"
    goto :finish
)

set "NET_RESULT=%TEMP%\netis_nx31_dhcp_%RANDOM%_%RANDOM%.txt"
if exist "%NET_RESULT%" del /f /q "%NET_RESULT%" >nul 2>&1
call "%BASE_DIR%console.bat" STEP "[STEP] Обновление DHCP-аренды, ожидание адреса из %CFG_LAN_NETWORK%/%CFG_LAN_PREFIX% и проверка %CFG_LAN_IP%..."
powershell -NoProfile -ExecutionPolicy Bypass -File "%BASE_DIR%net.ps1" -Mode renew-dhcp -InterfaceName "%NET_ADAPTER_NAME%" -InterfaceIndex "%NET_IF_INDEX%" -TargetIP "%CFG_LAN_IP%" -TargetMask "%CFG_LAN_MASK%" -TimeoutSec "%CFG_DHCP_TIMEOUT%" -PollSec "%CFG_POLL_INTERVAL%" -OutputFile "%NET_RESULT%"
if errorlevel 1 (
    if exist "%NET_RESULT%" del /f /q "%NET_RESULT%" >nul 2>&1
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Не удалось получить DHCP-адрес из %CFG_LAN_NETWORK%/%CFG_LAN_PREFIX% и проверить доступность %CFG_LAN_IP% за %CFG_DHCP_TIMEOUT% с."
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Проверьте кабель, DHCP на роутере и доступность %CFG_LAN_IP%."
    set "NX_REC_RC=1"
    goto :finish
)
if not exist "%NET_RESULT%" (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Не найден результат DHCP-проверки."
    set "NX_REC_RC=1"
    goto :finish
)
for /f "usebackq tokens=1,* delims==" %%A in ("%NET_RESULT%") do set "NET_%%A=%%B"
del /f /q "%NET_RESULT%" >nul 2>&1
set "NET_RESULT="

if not defined NET_IPV4 (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Не получен новый IPv4-адрес компьютера."
    set "NX_REC_RC=1"
    goto :finish
)
call "%BASE_DIR%console.bat" SUCCESS "[SUCCESS] Получен IPv4 %NET_IPV4%/%NET_PREFIX%, шлюз и роутер %CFG_LAN_IP% доступны."

call "%BASE_DIR%console.bat" STEP "[STEP] Контрольная проверка доступности роутера %CFG_LAN_IP%..."
powershell -NoProfile -ExecutionPolicy Bypass -File "%BASE_DIR%net.ps1" -Mode test-router -TargetIP "%CFG_LAN_IP%"
if errorlevel 1 (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Роутер %CFG_LAN_IP% недоступен после смены LAN. Цепочка остановлена до прошивки."
    set "NX_REC_RC=1"
    goto :finish
)

call "%BASE_DIR%console.bat" STEP "[STEP] Проверка SSH-аутентификации с введённым паролем после смены LAN..."
call "%BASE_DIR%ssh_check.bat" "%CFG_LAN_IP%" wait
if errorlevel 1 (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] SSH-аутентификация после смены LAN не подтверждена. Цепочка остановлена до прошивки."
    set "NX_REC_RC=1"
    goto :finish
)

call "%BASE_DIR%console.bat" SUCCESS "[SUCCESS] LAN-параметры применены, DHCP работает, SSH-аутентификация подтверждена."
set "NX_REC_RC=0"
goto :finish

:api_not_ready
call "%BASE_DIR%console.bat" WARNING "[WARNING] Автоматическая настройка роутера недоступна: Reverse API не реализован или не настроен."
call "%BASE_DIR%console.bat" INFO "[INFO] Смена LAN не выполнялась. Цепочка остановлена до операций прошивки."
set "NX_REC_RC=3"
goto :finish

:api_check_error
call "%BASE_DIR%console.bat" ERROR "[ERROR] Проверка готовности Reverse API завершилась ошибкой (код %NX_API_CHECK_RC%)."
call "%BASE_DIR%console.bat" ERROR "[ERROR] Смена LAN не выполнена. Диагностика модуля выведена выше без паролей и токенов. Цепочка остановлена до прошивки."
set "NX_REC_RC=%NX_API_CHECK_RC%"
goto :finish

:api_setlan_error
call "%BASE_DIR%console.bat" ERROR "[ERROR] Reverse API: действие SetLan завершилось ошибкой (код %NX_API_RC%)."
call "%BASE_DIR%console.bat" ERROR "[ERROR] Смена LAN не завершена. Диагностика модуля выведена выше без паролей и токенов. Цепочка остановлена до прошивки."
set "NX_REC_RC=%NX_API_RC%"
goto :finish

:finish
if defined NET_RESULT if exist "%NET_RESULT%" del /f /q "%NET_RESULT%" >nul 2>&1
chcp 866 >nul
endlocal & set "NET_ADAPTER_NAME=%NET_ADAPTER_NAME%" & set "NET_IF_INDEX=%NET_IF_INDEX%" & set "NET_IPV4=%NET_IPV4%" & set "NET_MASK=%NET_MASK%" & set "NET_PREFIX=%NET_PREFIX%" & set "NET_GATEWAY=%NET_GATEWAY%" & set "NET_ROUTER_IP=%NET_ROUTER_IP%" & set "NET_DHCP=%NET_DHCP%" & set "NETIS_SECRET_FILE=%NETIS_SECRET_FILE%" & exit /b %NX_REC_RC%

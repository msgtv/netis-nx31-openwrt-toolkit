@echo off
setlocal EnableExtensions DisableDelayedExpansion

chcp 866 >nul

set "BASE_DIR=%~dp0"
for %%I in ("%BASE_DIR%..") do set "ROOT_DIR=%%~fI"
if not exist "%ROOT_DIR%\config.bat" (
    echo [ERROR] Не найден config.bat в корне набора.
    set "NX_INIT_RC=1"
    goto :finish
)
if not exist "%BASE_DIR%console.bat" (
    echo [ERROR] Не найден console.bat рядом с initial_setup.bat.
    set "NX_INIT_RC=1"
    goto :finish
)
call "%BASE_DIR%console.bat"
call "%ROOT_DIR%\config.bat"
if errorlevel 1 (
    set "NX_INIT_RC=1"
    goto :finish
)

if not "%NX_AUTO_SETUP%"=="1" (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Автоматическая первоначальная настройка не разрешена пользователем."
    set "NX_INIT_RC=1"
    goto :finish
)
if not defined NET_ROUTER_IP (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Не определён текущий IP роутера. Сначала выполните обнаружение сети."
    set "NX_INIT_RC=1"
    goto :finish
)
if not defined NETIS_SECRET_FILE (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Пароль администратора не запрошен."
    set "NX_INIT_RC=1"
    goto :finish
)
if not exist "%NETIS_SECRET_FILE%" (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Защищённый файл пароля не найден."
    set "NX_INIT_RC=1"
    goto :finish
)

if /i not "%CFG_API_READY%"=="1" goto :api_not_ready
set "NX_API_SCRIPT=%BASE_DIR%%CFG_API_MODULE%"
if not exist "%NX_API_SCRIPT%" goto :api_not_ready

call "%BASE_DIR%console.bat" STEP "[STEP] Проверка готовности модуля Reverse API..."
powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_API_SCRIPT%" -Action Check
set "NX_API_CHECK_RC=%ERRORLEVEL%"
if "%NX_API_CHECK_RC%"=="3" goto :api_not_ready
if not "%NX_API_CHECK_RC%"=="0" goto :api_check_error

call "%BASE_DIR%console.bat" STEP "[STEP] Ожидание доступности веб-интерфейса роутера %NET_ROUTER_IP%..."
powershell -NoProfile -ExecutionPolicy Bypass -File "%BASE_DIR%net.ps1" -Mode test-web -TargetIP "%NET_ROUTER_IP%" -TimeoutSec "%CFG_ROUTER_READY_TIMEOUT%" -PollSec "%CFG_POLL_INTERVAL%"
if errorlevel 1 (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Веб-интерфейс роутера недоступен по адресу %NET_ROUTER_IP% (порты 80/443) за %CFG_ROUTER_READY_TIMEOUT% с."
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Reverse API не смог начать Quick Setup. Цепочка остановлена до прошивки."
    set "NX_INIT_RC=4"
    goto :finish
)

call "%BASE_DIR%console.bat" STEP "[STEP] Выполнение Quick Setup через Reverse API с установкой пароля администратора..."
powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_API_SCRIPT%" -Action QuickSetup
set "NX_API_RC=%ERRORLEVEL%"
if "%NX_API_RC%"=="3" goto :api_not_ready
if not "%NX_API_RC%"=="0" goto :api_action_error

call "%BASE_DIR%console.bat" SUCCESS "[SUCCESS] Quick Setup выполнен, пароль администратора применён."
set "NX_INIT_RC=0"
goto :finish

:api_not_ready
call "%BASE_DIR%console.bat" WARNING "[WARNING] Автоматическая настройка роутера недоступна: Reverse API не реализован или не настроен."
call "%BASE_DIR%console.bat" INFO "[INFO] Quick Setup и смена LAN не выполнялись. Цепочка остановлена до операций прошивки."
set "NX_INIT_RC=3"
goto :finish

:api_check_error
call "%BASE_DIR%console.bat" ERROR "[ERROR] Проверка готовности Reverse API завершилась ошибкой (код %NX_API_CHECK_RC%)."
call "%BASE_DIR%console.bat" ERROR "[ERROR] Настройка не выполнена. Диагностика модуля выведена выше без паролей и токенов. Цепочка остановлена до прошивки."
set "NX_INIT_RC=%NX_API_CHECK_RC%"
goto :finish

:api_action_error
call "%BASE_DIR%console.bat" ERROR "[ERROR] Reverse API: действие QuickSetup завершилось ошибкой (код %NX_API_RC%)."
call "%BASE_DIR%console.bat" ERROR "[ERROR] Настройка не завершена. Диагностика модуля выведена выше без паролей и токенов. Цепочка остановлена до смены LAN и прошивки."
set "NX_INIT_RC=%NX_API_RC%"
goto :finish

:finish
chcp 866 >nul
endlocal & set "NETIS_SECRET_FILE=%NETIS_SECRET_FILE%" & exit /b %NX_INIT_RC%

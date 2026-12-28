@echo off
chcp 866 >nul
setlocal EnableExtensions DisableDelayedExpansion

rem Temporary standalone runner:
rem   network detect -> API Check -> QuickSetup (skipped if initialized=1/guidepage=1)
rem   -> SetLan -> wait link/DHCP/target/SSH -> PC static IP.
rem Directly calls router_api.ps1; ignores CFG_API_READY (root config stays 0).
rem Does not flash anything and does not modify config.bat or other scripts.

net session >nul 2>&1
if %errorlevel% neq 0 (
    echo [INFO] Требуются права администратора. Перезапуск...
    powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process '%~f0' -Verb RunAs"
    exit /b
)

cd /d "%~dp0"
set "BASE_DIR=%~dp0"
for %%I in ("%BASE_DIR%..") do set "ROOT_DIR=%%~fI"
set "NX_TMP_RC=1"

if not exist "%ROOT_DIR%\config.bat" (
    echo [ERROR] Не найден config.bat в корне.
    pause
    exit /b 1
)
if not exist "%BASE_DIR%console.bat" (
    echo [ERROR] Не найден console.bat в папке workflow.
    pause
    exit /b 1
)

call "%BASE_DIR%console.bat"
call "%ROOT_DIR%\config.bat"
if errorlevel 1 (
    echo [ERROR] Ошибка загрузки config.bat.
    pause
    exit /b 1
)

set "NX_API_SCRIPT=%BASE_DIR%%CFG_API_MODULE%"
for %%F in ("%NX_API_SCRIPT%" "%BASE_DIR%\network_detect.bat" "%BASE_DIR%\net.ps1" "%BASE_DIR%\ssh_check.bat" "%BASE_DIR%\secret.bat") do (
    if not exist "%%~F" (
        echo [ERROR] Не найден обязательный файл: %%~F
        pause
        exit /b 1
    )
)

call "%BASE_DIR%console.bat" INFO "[INFO] Временный запуск: Quick Setup (при необходимости) + настройка LAN/DHCP."
call "%BASE_DIR%console.bat" INFO "[INFO] Целевая LAN: %CFG_LAN_IP%/%CFG_LAN_PREFIX%, DHCP %CFG_QUICK_DHCP_START% - %CFG_QUICK_DHCP_END%."

call "%BASE_DIR%console.bat" STEP "[STEP] Получение пароля администратора (DPAPI)..."
call "%BASE_DIR%\secret.bat" ensure
if errorlevel 1 (
    set "NX_TMP_RC=%ERRORLEVEL%"
    goto :abort
)

call "%BASE_DIR%console.bat" STEP "[STEP] Определение Ethernet-адаптера и текущего IP роутера..."
call "%BASE_DIR%\network_detect.bat"
if errorlevel 1 (
    set "NX_TMP_RC=%ERRORLEVEL%"
    goto :abort
)
if not defined NET_ROUTER_IP (
    call "%BASE_DIR%\console.bat" ERROR "[ERROR] Не определён IP роутера."
    set "NX_TMP_RC=1"
    goto :abort
)
call "%BASE_DIR%console.bat" INFO "[INFO] Адаптер: %NET_ADAPTER_NAME%, текущий роутер: %NET_ROUTER_IP%, PC: %NET_IPV4%/%NET_PREFIX%."

call "%BASE_DIR%console.bat" STEP "[STEP] Проверка конфигурации Reverse API..."
powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_API_SCRIPT%" -Action Check
if errorlevel 1 (
    set "NX_TMP_RC=%ERRORLEVEL%"
    goto :abort
)

call "%BASE_DIR%console.bat" STEP "[STEP] Проверка веб-интерфейса %NET_ROUTER_IP%..."
powershell -NoProfile -ExecutionPolicy Bypass -File "%BASE_DIR%\net.ps1" -Mode test-web -TargetIP "%NET_ROUTER_IP%" -TimeoutSec "%CFG_ROUTER_READY_TIMEOUT%" -PollSec "%CFG_POLL_INTERVAL%"
if errorlevel 1 (
    set "NX_TMP_RC=%ERRORLEVEL%"
    goto :abort
)

call "%BASE_DIR%console.bat" STEP "[STEP] Quick Setup: проверка initialized/guidepage и выполнение при необходимости..."
powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_API_SCRIPT%" -Action QuickSetup
if errorlevel 1 (
    set "NX_TMP_RC=%ERRORLEVEL%"
    goto :abort
)

call "%BASE_DIR%console.bat" STEP "[STEP] Настройка сети (SetLan): %CFG_LAN_IP%/%CFG_LAN_PREFIX%, DHCP..."
powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_API_SCRIPT%" -Action SetLan
if errorlevel 1 (
    set "NX_TMP_RC=%ERRORLEVEL%"
    goto :abort
)

call "%BASE_DIR%console.bat" STEP "[STEP] Ожидание Ethernet-соединения..."
powershell -NoProfile -ExecutionPolicy Bypass -File "%BASE_DIR%\net.ps1" -Mode wait-link -InterfaceName "%NET_ADAPTER_NAME%" -InterfaceIndex "%NET_IF_INDEX%" -TimeoutSec "%CFG_LINK_TIMEOUT%" -PollSec "%CFG_POLL_INTERVAL%"
if errorlevel 1 (
    set "NX_TMP_RC=%ERRORLEVEL%"
    goto :abort
)

set "NET_RESULT=%TEMP%\netis_nx31_dhcp_%RANDOM%_%RANDOM%.txt"
if exist "%NET_RESULT%" del /f /q "%NET_RESULT%" >nul 2>&1
call "%BASE_DIR%console.bat" STEP "[STEP] Обновление DHCP-аренды и проверка подсети %CFG_LAN_NETWORK%/%CFG_LAN_PREFIX%..."
powershell -NoProfile -ExecutionPolicy Bypass -File "%BASE_DIR%\net.ps1" -Mode renew-dhcp -InterfaceName "%NET_ADAPTER_NAME%" -InterfaceIndex "%NET_IF_INDEX%" -TargetIP "%CFG_LAN_IP%" -TargetMask "%CFG_LAN_MASK%" -TimeoutSec "%CFG_DHCP_TIMEOUT%" -PollSec "%CFG_POLL_INTERVAL%" -OutputFile "%NET_RESULT%"
if errorlevel 1 (
    set "NX_TMP_RC=%ERRORLEVEL%"
    goto :abort
)
if not exist "%NET_RESULT%" (
    call "%BASE_DIR%\console.bat" ERROR "[ERROR] Нет результата DHCP-проверки."
    set "NX_TMP_RC=1"
    goto :abort
)
for /f "usebackq tokens=1,* delims==" %%A in ("%NET_RESULT%") do set "NET_%%A=%%B"
del /f /q "%NET_RESULT%" >nul 2>&1
set "NET_RESULT="

if not defined NET_IPV4 (
    call "%BASE_DIR%\console.bat" ERROR "[ERROR] Не получен IPv4-адрес после DHCP."
    set "NX_TMP_RC=1"
    goto :abort
)
call "%BASE_DIR%\console.bat" SUCCESS "[SUCCESS] Получен IPv4 %NET_IPV4%/%NET_PREFIX%, роутер %CFG_LAN_IP% доступен."

call "%BASE_DIR%console.bat" STEP "[STEP] Проверка доступности роутера %CFG_LAN_IP%..."
powershell -NoProfile -ExecutionPolicy Bypass -File "%BASE_DIR%\net.ps1" -Mode test-router -TargetIP "%CFG_LAN_IP%"
if errorlevel 1 (
    set "NX_TMP_RC=%ERRORLEVEL%"
    goto :abort
)

call "%BASE_DIR%console.bat" STEP "[STEP] Проверка SSH-аутентификации на %CFG_LAN_IP%..."
call "%BASE_DIR%\ssh_check.bat" "%CFG_LAN_IP%" wait
if errorlevel 1 (
    set "NX_TMP_RC=%ERRORLEVEL%"
    goto :abort
)

call "%BASE_DIR%console.bat" STEP "[STEP] Настройка статического IP PC %CFG_PC_STATIC_IP%/%CFG_PC_STATIC_PREFIX%..."
powershell -NoProfile -ExecutionPolicy Bypass -File "%BASE_DIR%\net.ps1" -Mode set-static -InterfaceName "%NET_ADAPTER_NAME%" -InterfaceIndex "%NET_IF_INDEX%" -IP "%CFG_PC_STATIC_IP%" -Mask "%CFG_PC_STATIC_MASK%" -Prefix "%CFG_PC_STATIC_PREFIX%" -Gateway "%CFG_PC_STATIC_GATEWAY%" -DNS "%CFG_PC_STATIC_DNS%"
if errorlevel 1 (
    set "NX_TMP_RC=%ERRORLEVEL%"
    goto :abort
)

powershell -NoProfile -ExecutionPolicy Bypass -File "%BASE_DIR%\net.ps1" -Mode verify-static -InterfaceName "%NET_ADAPTER_NAME%" -InterfaceIndex "%NET_IF_INDEX%" -IP "%CFG_PC_STATIC_IP%" -Mask "%CFG_PC_STATIC_MASK%" -Prefix "%CFG_PC_STATIC_PREFIX%" -Gateway "%CFG_PC_STATIC_GATEWAY%" -DNS "%CFG_PC_STATIC_DNS%"
if errorlevel 1 (
    set "NX_TMP_RC=%ERRORLEVEL%"
    goto :abort
)

powershell -NoProfile -ExecutionPolicy Bypass -File "%BASE_DIR%\net.ps1" -Mode test-router -TargetIP "%CFG_ROUTER_IP%"
if errorlevel 1 (
    set "NX_TMP_RC=%ERRORLEVEL%"
    goto :abort
)

call "%BASE_DIR%\console.bat" STEP "[STEP] Финальная проверка SSH на %CFG_ROUTER_IP%..."
call "%BASE_DIR%\ssh_check.bat" "%CFG_ROUTER_IP%" quick
if errorlevel 1 (
    set "NX_TMP_RC=%ERRORLEVEL%"
    goto :abort
)

call "%BASE_DIR%\console.bat" SUCCESS "[SUCCESS] Готово: Quick Setup/SetLan и проверки сети выполнены. Роутер: %CFG_LAN_IP%."
call "%BASE_DIR%\secret.bat" clear
pause
endlocal & exit /b 0

:abort
call "%BASE_DIR%\console.bat" ERROR "[ERROR] Временный запуск завершён с ошибкой (код %NX_TMP_RC%)."
if defined NET_RESULT if exist "%NET_RESULT%" del /f /q "%NET_RESULT%" >nul 2>&1
call "%BASE_DIR%\secret.bat" clear
pause
endlocal & exit /b %NX_TMP_RC%

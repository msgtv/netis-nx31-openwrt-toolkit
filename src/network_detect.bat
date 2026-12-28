@echo off
setlocal EnableExtensions DisableDelayedExpansion

chcp 866 >nul

set "BASE_DIR=%~dp0"
for %%I in ("%BASE_DIR%..") do set "ROOT_DIR=%%~fI"
if not exist "%ROOT_DIR%\config.bat" (
    echo [ERROR] Не найден config.bat в корне набора.
    set "NX_NET_RC=1"
    goto :finish
)
if not exist "%BASE_DIR%console.bat" (
    echo [ERROR] Не найден console.bat рядом с network_detect.bat.
    set "NX_NET_RC=1"
    goto :finish
)
call "%BASE_DIR%console.bat"
call "%ROOT_DIR%\config.bat"
if errorlevel 1 (
    set "NX_NET_RC=1"
    goto :finish
)

net session >nul 2>&1
if errorlevel 1 (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Для определения сети и изменения IP нужны права администратора."
    set "NX_NET_RC=1"
    goto :finish
)

call "%BASE_DIR%console.bat" STEP "[STEP] Определение Ethernet-адаптера и параметров сети..."
set "NET_RESULT=%TEMP%\netis_nx31_net_%RANDOM%_%RANDOM%.txt"
if exist "%NET_RESULT%" del /f /q "%NET_RESULT%" >nul 2>&1

powershell -NoProfile -ExecutionPolicy Bypass -File "%BASE_DIR%net.ps1" -Mode detect -OutputFile "%NET_RESULT%"
if errorlevel 1 (
    if exist "%NET_RESULT%" del /f /q "%NET_RESULT%" >nul 2>&1
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Не удалось определить Ethernet-адаптер, подсеть или доступность роутера."
    set "NX_NET_RC=1"
    goto :finish
)

if not exist "%NET_RESULT%" (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Модуль обнаружения сети не создал файл результата."
    set "NX_NET_RC=1"
    goto :finish
)

for /f "usebackq tokens=1,* delims==" %%A in ("%NET_RESULT%") do set "NET_%%A=%%B"
del /f /q "%NET_RESULT%" >nul 2>&1
set "NET_RESULT="

if not defined NET_ADAPTER_NAME (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Не определено имя Ethernet-адаптера."
    set "NX_NET_RC=1"
    goto :finish
)
if not defined NET_IF_INDEX (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Не определен индекс Ethernet-адаптера."
    set "NX_NET_RC=1"
    goto :finish
)
if not defined NET_ROUTER_IP (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Не определен IP-адрес роутера (шлюза)."
    set "NX_NET_RC=1"
    goto :finish
)

call "%BASE_DIR%console.bat" SUCCESS "[SUCCESS] Ethernet-адаптер определён: %NET_ADAPTER_NAME% (индекс %NET_IF_INDEX%)"
call "%BASE_DIR%console.bat" KV "ПАРАМЕТРЫ СЕТИ" "Адаптер" "%NET_ADAPTER_NAME%" "Индекс" "%NET_IF_INDEX%" "IPv4" "%NET_IPV4%/%NET_PREFIX%" "Маска" "%NET_MASK%" "DHCP" "%NET_DHCP%" "Роутер" "%NET_ROUTER_IP%"
set "NX_NET_RC=0"
goto :finish

:finish
chcp 866 >nul
endlocal & set "NET_ADAPTER_NAME=%NET_ADAPTER_NAME%" & set "NET_IF_INDEX=%NET_IF_INDEX%" & set "NET_IPV4=%NET_IPV4%" & set "NET_MASK=%NET_MASK%" & set "NET_PREFIX=%NET_PREFIX%" & set "NET_GATEWAY=%NET_GATEWAY%" & set "NET_ROUTER_IP=%NET_ROUTER_IP%" & set "NET_DHCP=%NET_DHCP%" & exit /b %NX_NET_RC%

@echo off
rem Обнаружение Ethernet-адаптера, IPv4, шлюза и доступности роутера.
chcp 866 >nul

if not defined NX_ROOT_DIR for %%I in ("%~dp0..\..") do set "NX_ROOT_DIR=%%~fI"
call "%NX_ROOT_DIR%\modules\common\init.bat" admin
if errorlevel 1 exit /b 1

set "NET_ADAPTER_NAME="
set "NET_IF_INDEX="
set "NET_IPV4="
set "NET_MASK="
set "NET_PREFIX="
set "NET_GATEWAY="
set "NET_ROUTER_IP="
set "NET_DHCP="

call "%NX_MODULES_DIR%\common\console.bat" STEP "Определение Ethernet-адаптера и параметров сети..."
set "NET_RESULT=%NX_TEMP_DIR%\net_%RANDOM%_%RANDOM%.txt"
if exist "%NET_RESULT%" del /f /q "%NET_RESULT%" >nul 2>&1
call "%NX_MODULES_DIR%\common\errors.bat" add-temp "%NET_RESULT%"

powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_MODULES_DIR%\common\net.ps1" -Mode detect -OutputFile "%NET_RESULT%"
if errorlevel 1 (
    set "DET_RC=%ERRORLEVEL%"
    if exist "%NET_RESULT%" del /f /q "%NET_RESULT%" >nul 2>&1
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Не удалось определить Ethernet-адаптер, подсеть или доступность роутера."
    exit /b %DET_RC%
)
chcp 866 >nul
if not exist "%NET_RESULT%" (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Модуль обнаружения сети не создал файл результата."
    exit /b 1
)
for /f "usebackq tokens=1,* delims==" %%A in ("%NET_RESULT%") do set "NET_%%A=%%B"
del /f /q "%NET_RESULT%" >nul 2>&1
set "NET_RESULT="

if not defined NET_ADAPTER_NAME (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Не определено имя Ethernet-адаптера."
    exit /b 1
)
if not defined NET_IF_INDEX (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Не определён индекс Ethernet-адаптера."
    exit /b 1
)
if not defined NET_ROUTER_IP (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Не определён IP-адрес роутера (шлюза)."
    exit /b 1
)

call "%NX_MODULES_DIR%\common\console.bat" SUCCESS "Ethernet-адаптер определён: %NET_ADAPTER_NAME% (индекс %NET_IF_INDEX%)"
call "%NX_MODULES_DIR%\common\console.bat" KV "ПАРАМЕТРЫ СЕТИ" "Адаптер" "%NET_ADAPTER_NAME%" "Индекс" "%NET_IF_INDEX%" "IPv4" "%NET_IPV4%/%NET_PREFIX%" "Маска" "%NET_MASK%" "DHCP" "%NET_DHCP%" "Роутер" "%NET_ROUTER_IP%"
exit /b 0

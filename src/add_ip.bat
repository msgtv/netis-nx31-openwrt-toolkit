@echo off
setlocal EnableExtensions DisableDelayedExpansion

chcp 866 >nul

set "BASE_DIR=%~dp0"
for %%I in ("%BASE_DIR%..") do set "ROOT_DIR=%%~fI"
if not exist "%ROOT_DIR%\config.bat" (
    echo [ERROR] Не найден config.bat в корне набора.
    set "NX_ADD_RC=1"
    goto :finish
)
if not exist "%BASE_DIR%console.bat" (
    echo [ERROR] Не найден console.bat рядом с add_ip.bat.
    set "NX_ADD_RC=1"
    goto :finish
)
call "%BASE_DIR%console.bat"
call "%ROOT_DIR%\config.bat"
if errorlevel 1 (
    set "NX_ADD_RC=1"
    goto :finish
)

net session >nul 2>&1
if errorlevel 1 (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Скрипт требует прав администратора."
    set "NX_ADD_RC=1"
    goto :finish
)

if not defined NX_AUTO_SETUP set "NX_AUTO_SETUP=0"
if not defined NETIS_SECRET_FILE (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Пароль администратора не запрошен. Запускайте через netis_nx31_full_setup.bat."
    set "NX_ADD_RC=1"
    goto :finish
)
if not exist "%NETIS_SECRET_FILE%" (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Защищённый файл пароля не найден. Запускайте через netis_nx31_full_setup.bat."
    set "NX_ADD_RC=1"
    goto :finish
)

call "%BASE_DIR%console.bat" STEP "[STEP] Обнаружение Ethernet-адаптера и текущей сети роутера..."
call "%BASE_DIR%network_detect.bat"
if errorlevel 1 (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Обнаружение Ethernet-адаптера и сети завершилось ошибкой."
    set "NX_ADD_RC=1"
    goto :finish
)

call "%BASE_DIR%console.bat" STEP "[STEP] Проверка LAN IP и подсети роутера..."
powershell -NoProfile -ExecutionPolicy Bypass -File "%BASE_DIR%net.ps1" -Mode is-target-subnet -IP "%NET_ROUTER_IP%" -Mask "%NET_MASK%" -TargetIP "%CFG_LAN_IP%" -TargetMask "%CFG_LAN_MASK%"
set "NX_LAN_RC=%ERRORLEVEL%"
if not "%NX_LAN_RC%"=="0" goto :not_configured

call "%BASE_DIR%console.bat" INFO "[INFO] Роутер находится в целевой подсети %CFG_LAN_NETWORK%/%CFG_LAN_PREFIX%, LAN IP %NET_ROUTER_IP%."
call "%BASE_DIR%console.bat" STEP "[STEP] Проверка SSH-аутентификации с введённым паролем..."
call "%BASE_DIR%ssh_check.bat" "%NET_ROUTER_IP%" quick
if errorlevel 1 goto :configured_ssh_failed

call "%BASE_DIR%console.bat" SUCCESS "[SUCCESS] Обнаружен уже настроенный роутер: LAN IP %NET_ROUTER_IP%, SSH-аутентификация успешна."
call "%BASE_DIR%console.bat" INFO "[INFO] Quick Setup и смена LAN-параметров пропускаются."
goto :set_pc_ip

:configured_ssh_failed
call "%BASE_DIR%console.bat" WARNING "[WARNING] Роутер находится в целевой подсети, но SSH-аутентификация не выполнена. Роутер не считается настроенным."
goto :not_configured

:not_configured
call "%BASE_DIR%console.bat" WARNING "[WARNING] Роутер не прошёл проверку существующей конфигурации: нужны LAN %CFG_LAN_IP% в сети %CFG_LAN_NETWORK%/%CFG_LAN_PREFIX% и успешный SSH-вход."
if not "%NX_AUTO_SETUP%"=="1" goto :refused

call "%BASE_DIR%console.bat" STEP "[STEP] Автоматическая первоначальная настройка роутера..."
call "%BASE_DIR%initial_setup.bat"
set "NX_STAGE_RC=%ERRORLEVEL%"
if not "%NX_STAGE_RC%"=="0" (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Этап первоначальной настройки не завершён (код %NX_STAGE_RC%). Дальнейшие действия остановлены."
    set "NX_ADD_RC=%NX_STAGE_RC%"
    goto :finish
)

set "NX_INITIAL_SETUP_DONE=1"
call "%BASE_DIR%network_reconfigure.bat"
set "NX_STAGE_RC=%ERRORLEVEL%"
if not "%NX_STAGE_RC%"=="0" (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Этап смены LAN-подсети не завершён (код %NX_STAGE_RC%). Дальнейшие действия остановлены."
    set "NX_ADD_RC=%NX_STAGE_RC%"
    goto :finish
)
goto :set_pc_ip

:refused
call "%BASE_DIR%console.bat" ERROR "[ERROR] Автоматическая первоначальная настройка отклонена пользователем (N)."
call "%BASE_DIR%console.bat" ERROR "[ERROR] Роутер не настроен. Параметры LAN и пароль роутера не изменялись. Цепочка остановлена до прошивки."
set "NX_ADD_RC=2"
goto :finish

:set_pc_ip
call "%BASE_DIR%console.bat" STEP "[STEP] Назначение статического IP %CFG_PC_STATIC_IP% адаптеру %NET_ADAPTER_NAME%..."
powershell -NoProfile -ExecutionPolicy Bypass -File "%BASE_DIR%net.ps1" -Mode set-static -InterfaceName "%NET_ADAPTER_NAME%" -InterfaceIndex "%NET_IF_INDEX%" -IP "%CFG_PC_STATIC_IP%" -Mask "%CFG_PC_STATIC_MASK%" -Prefix "%CFG_PC_STATIC_PREFIX%" -Gateway "%CFG_PC_STATIC_GATEWAY%" -DNS "%CFG_PC_STATIC_DNS%"
if errorlevel 1 (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Не удалось назначить статический IP."
    set "NX_ADD_RC=1"
    goto :finish
)

powershell -NoProfile -ExecutionPolicy Bypass -File "%BASE_DIR%net.ps1" -Mode verify-static -InterfaceName "%NET_ADAPTER_NAME%" -InterfaceIndex "%NET_IF_INDEX%" -IP "%CFG_PC_STATIC_IP%" -Mask "%CFG_PC_STATIC_MASK%" -Prefix "%CFG_PC_STATIC_PREFIX%" -Gateway "%CFG_PC_STATIC_GATEWAY%" -DNS "%CFG_PC_STATIC_DNS%"
if errorlevel 1 (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Проверка статических настроек не прошла."
    set "NX_ADD_RC=1"
    goto :finish
)

powershell -NoProfile -ExecutionPolicy Bypass -File "%BASE_DIR%net.ps1" -Mode test-router -TargetIP "%CFG_ROUTER_IP%"
if errorlevel 1 (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Роутер %CFG_ROUTER_IP% недоступен после настройки сети."
    set "NX_ADD_RC=1"
    goto :finish
)

call "%BASE_DIR%console.bat" STEP "[STEP] Контрольная проверка SSH-аутентификации после настройки статического IP..."
call "%BASE_DIR%ssh_check.bat" "%CFG_ROUTER_IP%" quick
if errorlevel 1 (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] SSH-аутентификация не подтверждена после настройки статического IP. Прошивка не запускается."
    set "NX_ADD_RC=1"
    goto :finish
)

set "NET_IPV4=%CFG_PC_STATIC_IP%"
set "NET_MASK=%CFG_PC_STATIC_MASK%"
set "NET_PREFIX=%CFG_PC_STATIC_PREFIX%"
set "NET_GATEWAY=%CFG_PC_STATIC_GATEWAY%"
set "NET_ROUTER_IP=%CFG_ROUTER_IP%"
set "NET_DHCP=0"

call "%BASE_DIR%console.bat" KV "ПАРАМЕТРЫ СЕТИ" "Адаптер" "%NET_ADAPTER_NAME%" "IPv4" "%CFG_PC_STATIC_IP%/%CFG_PC_STATIC_PREFIX%" "Шлюз" "%CFG_PC_STATIC_GATEWAY%"
call "%BASE_DIR%console.bat" SUCCESS "[SUCCESS] Сеть настроена. Роутер %CFG_ROUTER_IP% доступен по SSH. Можно переходить к резервному копированию."
set "NX_ADD_RC=0"
goto :finish

:finish
chcp 866 >nul
endlocal & set "NET_ADAPTER_NAME=%NET_ADAPTER_NAME%" & set "NET_IF_INDEX=%NET_IF_INDEX%" & set "NET_IPV4=%NET_IPV4%" & set "NET_MASK=%NET_MASK%" & set "NET_PREFIX=%NET_PREFIX%" & set "NET_GATEWAY=%NET_GATEWAY%" & set "NET_ROUTER_IP=%NET_ROUTER_IP%" & set "NET_DHCP=%NET_DHCP%" & set "NETIS_SECRET_FILE=%NETIS_SECRET_FILE%" & exit /b %NX_ADD_RC%

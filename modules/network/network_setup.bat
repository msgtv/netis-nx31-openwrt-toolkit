@echo off
rem Quick Setup stock-роутера через Reverse API и подготовка сети 192.168.1.1.
chcp 866 >nul

if not defined NX_ROOT_DIR for %%I in ("%~dp0..\..") do set "NX_ROOT_DIR=%%~fI"
call "%NX_ROOT_DIR%\modules\common\init.bat" admin
if errorlevel 1 exit /b 1

set "NX_NETWORK_SETUP_RC=1"
call "%NX_MODULES_DIR%\common\console.bat" STEP "Проверка подключения к stock-роутеру..."
call "%NX_MODULES_DIR%\common\secrets.bat" ensure admin
if errorlevel 1 goto :fail

call "%NX_MODULES_DIR%\common\network_detection.bat"
if errorlevel 1 goto :fail

call "%NX_MODULES_DIR%\common\console.bat" STEP "Проверка целевой LAN-подсети stock-роутера..."
powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_MODULES_DIR%\common\net.ps1" -Mode is-target-subnet -IP "%NET_ROUTER_IP%" -Mask "%NET_MASK%" -TargetIP "%CFG_PREFLASH_LAN_IP%" -TargetMask "%CFG_PREFLASH_LAN_MASK%"
set "NX_TARGET_RC=%ERRORLEVEL%"
chcp 866 >nul
if not "%NX_TARGET_RC%"=="0" goto :not_configured

call "%NX_MODULES_DIR%\common\console.bat" INFO "Роутер уже в целевой подсети %CFG_PREFLASH_LAN_IP%. Проверка SSH-аутентификации..."
call "%NX_MODULES_DIR%\common\ssh.bat" wait-auth "%NETIS_SECRET_FILE%" "%NET_ROUTER_IP%" "%CFG_STOCK_SSH_USER%" "%CFG_MAX_RETRIES%" 0
if errorlevel 1 goto :not_configured

call "%NX_MODULES_DIR%\common\console.bat" SUCCESS "Роутер уже настроен: LAN %NET_ROUTER_IP%, SSH-аутентификация успешна."
call "%NX_MODULES_DIR%\common\console.bat" INFO "Quick Setup и смена LAN пропускаются."
goto :set_pc_ip

:not_configured
call "%NX_MODULES_DIR%\common\console.bat" WARNING "Роутер не прошёл проверку существующей конфигурации: нужны LAN %CFG_PREFLASH_LAN_IP%/%CFG_PREFLASH_LAN_PREFIX% и успешный SSH-вход."
call "%NX_MODULES_DIR%\common\prompt.bat" yesno "Выполнить автоматическую первоначальную настройку роутера? [Y/N]"
if errorlevel 1 goto :refused

call "%NX_MODULES_DIR%\common\secrets.bat" ensure wifi
if errorlevel 1 goto :fail
call "%NX_MODULES_DIR%\system\api.bat" check
set "NX_API_RC=%ERRORLEVEL%"
if "%NX_API_RC%"=="3" goto :api_unavailable
if not "%NX_API_RC%"=="0" (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Проверка готовности Reverse API завершилась ошибкой (код %NX_API_RC%)."
    goto :fail
)

call "%NX_MODULES_DIR%\common\console.bat" STEP "Ожидание веб-интерфейса роутера %NET_ROUTER_IP%..."
powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_MODULES_DIR%\common\net.ps1" -Mode test-web -TargetIP "%NET_ROUTER_IP%" -TimeoutSec "%CFG_ROUTER_READY_TIMEOUT%" -PollSec "%CFG_POLL_INTERVAL%"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Веб-интерфейс роутера недоступен по адресу %NET_ROUTER_IP% за %CFG_ROUTER_READY_TIMEOUT% с."
    goto :fail
)
chcp 866 >nul

call "%NX_MODULES_DIR%\common\console.bat" STEP "Выполнение Quick Setup через Reverse API..."
call "%NX_MODULES_DIR%\system\api.bat" quick-setup
set "NX_API_RC=%ERRORLEVEL%"
if "%NX_API_RC%"=="3" goto :api_unavailable
if not "%NX_API_RC%"=="0" (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Reverse API QuickSetup завершился ошибкой (код %NX_API_RC%)."
    goto :fail
)
call "%NX_MODULES_DIR%\common\console.bat" SUCCESS "Quick Setup выполнен, пароль администратора применён."

call "%NX_MODULES_DIR%\system\api.bat" check
set "NX_API_RC=%ERRORLEVEL%"
if "%NX_API_RC%"=="3" goto :api_unavailable
if not "%NX_API_RC%"=="0" (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Повторная проверка Reverse API завершилась ошибкой (код %NX_API_RC%)."
    goto :fail
)

call "%NX_MODULES_DIR%\common\console.bat" STEP "Смена LAN на %CFG_PREFLASH_LAN_IP%/%CFG_PREFLASH_LAN_PREFIX% через Reverse API..."
call "%NX_MODULES_DIR%\system\api.bat" set-lan
set "NX_API_RC=%ERRORLEVEL%"
if "%NX_API_RC%"=="3" goto :api_unavailable
if not "%NX_API_RC%"=="0" (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Reverse API SetLan завершился ошибкой (код %NX_API_RC%)."
    goto :fail
)

call "%NX_MODULES_DIR%\common\console.bat" STEP "Ожидание применения LAN и восстановления Ethernet..."
powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_MODULES_DIR%\common\net.ps1" -Mode wait-link -InterfaceName "%NET_ADAPTER_NAME%" -InterfaceIndex "%NET_IF_INDEX%" -TimeoutSec "%CFG_LINK_TIMEOUT%" -PollSec "%CFG_POLL_INTERVAL%"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Ethernet-соединение не восстановилось за %CFG_LINK_TIMEOUT% с."
    goto :fail
)
chcp 866 >nul

set "NET_RESULT=%NX_TEMP_DIR%\dhcp_%RANDOM%_%RANDOM%.txt"
if exist "%NET_RESULT%" del /f /q "%NET_RESULT%" >nul 2>&1
call "%NX_MODULES_DIR%\common\errors.bat" add-temp "%NET_RESULT%"
call "%NX_MODULES_DIR%\common\console.bat" STEP "Обновление DHCP и проверка %CFG_PREFLASH_LAN_IP%..."
powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_MODULES_DIR%\common\net.ps1" -Mode renew-dhcp -InterfaceName "%NET_ADAPTER_NAME%" -InterfaceIndex "%NET_IF_INDEX%" -TargetIP "%CFG_PREFLASH_LAN_IP%" -TargetMask "%CFG_PREFLASH_LAN_MASK%" -TimeoutSec "%CFG_DHCP_TIMEOUT%" -PollSec "%CFG_POLL_INTERVAL%" -OutputFile "%NET_RESULT%"
if errorlevel 1 (
    if exist "%NET_RESULT%" del /f /q "%NET_RESULT%" >nul 2>&1
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Не удалось получить DHCP-адрес и проверить %CFG_PREFLASH_LAN_IP% за %CFG_DHCP_TIMEOUT% с."
    goto :fail
)
chcp 866 >nul
if not exist "%NET_RESULT%" (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Не найден результат DHCP-проверки."
    goto :fail
)
for /f "usebackq tokens=1,* delims==" %%A in ("%NET_RESULT%") do set "NET_%%A=%%B"
del /f /q "%NET_RESULT%" >nul 2>&1
set "NET_RESULT="

call "%NX_MODULES_DIR%\common\console.bat" STEP "Проверка доступности роутера и SSH после смены LAN..."
powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_MODULES_DIR%\common\net.ps1" -Mode test-router -TargetIP "%CFG_PREFLASH_LAN_IP%"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Роутер %CFG_PREFLASH_LAN_IP% недоступен после смены LAN."
    goto :fail
)
chcp 866 >nul
call "%NX_MODULES_DIR%\common\ssh.bat" wait-auth "%NETIS_SECRET_FILE%" "%CFG_PREFLASH_LAN_IP%" "%CFG_STOCK_SSH_USER%" "%CFG_SSH_WAIT_RETRIES%" "%CFG_POLL_INTERVAL%"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "SSH-аутентификация после смены LAN не подтверждена."
    goto :fail
)

:set_pc_ip
call "%NX_MODULES_DIR%\common\console.bat" STEP "Назначение статического IP %CFG_PREFLASH_PC_IP% адаптеру %NET_ADAPTER_NAME%..."
powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_MODULES_DIR%\common\net.ps1" -Mode set-static -InterfaceName "%NET_ADAPTER_NAME%" -InterfaceIndex "%NET_IF_INDEX%" -IP "%CFG_PREFLASH_PC_IP%" -Mask "%CFG_PREFLASH_PC_MASK%" -Prefix "%CFG_PREFLASH_PC_PREFIX%" -Gateway "%CFG_PREFLASH_PC_GATEWAY%" -DNS "%CFG_PREFLASH_PC_DNS%"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Не удалось назначить статический IP компьютеру."
    goto :fail
)
chcp 866 >nul
powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_MODULES_DIR%\common\net.ps1" -Mode verify-static -InterfaceName "%NET_ADAPTER_NAME%" -InterfaceIndex "%NET_IF_INDEX%" -IP "%CFG_PREFLASH_PC_IP%" -Mask "%CFG_PREFLASH_PC_MASK%" -Prefix "%CFG_PREFLASH_PC_PREFIX%" -Gateway "%CFG_PREFLASH_PC_GATEWAY%" -DNS "%CFG_PREFLASH_PC_DNS%"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Проверка статических настроек компьютера не прошла."
    goto :fail
)
chcp 866 >nul

call "%NX_MODULES_DIR%\common\console.bat" STEP "Финальная проверка роутера, SSH и HTTP/LuCI..."
powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_MODULES_DIR%\common\net.ps1" -Mode test-router -TargetIP "%CFG_PREFLASH_LAN_IP%" -TimeoutSec "%CFG_ROUTER_READY_TIMEOUT%" -PollSec "%CFG_POLL_INTERVAL%"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Роутер %CFG_PREFLASH_LAN_IP% недоступен после настройки сети."
    goto :fail
)
chcp 866 >nul
call "%NX_MODULES_DIR%\common\ssh.bat" wait-auth "%NETIS_SECRET_FILE%" "%CFG_PREFLASH_LAN_IP%" "%CFG_STOCK_SSH_USER%" "%CFG_SSH_WAIT_RETRIES%" "%CFG_POLL_INTERVAL%"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "SSH-аутентификация не подтверждена после настройки сети."
    goto :fail
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_MODULES_DIR%\common\net.ps1" -Mode test-web -TargetIP "%CFG_PREFLASH_LAN_IP%" -TimeoutSec "%CFG_ROUTER_READY_TIMEOUT%" -PollSec "%CFG_POLL_INTERVAL%"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Веб-интерфейс/LuCI недоступен на %CFG_PREFLASH_LAN_IP%."
    goto :fail
)
chcp 866 >nul

set "NET_ROUTER_IP=%CFG_PREFLASH_LAN_IP%"
set "NET_IPV4=%CFG_PREFLASH_PC_IP%"
set "NET_MASK=%CFG_PREFLASH_PC_MASK%"
set "NET_PREFIX=%CFG_PREFLASH_PC_PREFIX%"
set "NET_GATEWAY=%CFG_PREFLASH_PC_GATEWAY%"
set "NET_DHCP=0"
call "%NX_MODULES_DIR%\common\console.bat" SUCCESS "Сеть подготовлена: роутер %CFG_PREFLASH_LAN_IP%, SSH и HTTP/LuCI доступны."
set "NX_NETWORK_SETUP_RC=0"
exit /b 0

:refused
call "%NX_MODULES_DIR%\common\console.bat" ERROR "Автоматическая первоначальная настройка отклонена пользователем (N). Роутер не изменялся."
set "NX_NETWORK_SETUP_RC=2"
exit /b 2

:api_unavailable
call "%NX_MODULES_DIR%\common\console.bat" WARNING "Автоматическая настройка роутера недоступна: Reverse API отключён или модуль не настроен."
call "%NX_MODULES_DIR%\common\console.bat" INFO "Quick Setup и смена LAN не выполнялись. Цепочка остановлена до прошивки."
set "NX_NETWORK_SETUP_RC=3"
exit /b 3

:fail
if defined NET_RESULT if exist "%NET_RESULT%" del /f /q "%NET_RESULT%" >nul 2>&1
if not defined NX_NETWORK_SETUP_RC set "NX_NETWORK_SETUP_RC=1"
if "%NX_NETWORK_SETUP_RC%"=="0" set "NX_NETWORK_SETUP_RC=1"
call "%NX_MODULES_DIR%\common\logging.bat" write ERROR "network_setup завершён с кодом %NX_NETWORK_SETUP_RC%."
exit /b %NX_NETWORK_SETUP_RC%

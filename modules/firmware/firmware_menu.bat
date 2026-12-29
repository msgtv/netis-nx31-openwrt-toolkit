@echo off
rem Сценарий прошивки Netis NX31: проверки, загрузчик, UBI, TFTP, sysupgrade.
rem Режим chain используется полным комплексом: пароль root устанавливает postflash.
chcp 866 >nul

if not defined NX_ROOT_DIR for %%I in ("%~dp0..\..") do set "NX_ROOT_DIR=%%~fI"
call "%NX_ROOT_DIR%\modules\common\init.bat" admin
if errorlevel 1 exit /b 1

set "FW_MODE=%~1"
if not defined FW_MODE set "FW_MODE=standalone"
set "NX_FW_RC=1"

if /i not "%FW_MODE%"=="chain" (
    call "%NX_MODULES_DIR%\common\secrets.bat" ensure root-new
    if errorlevel 1 goto :fail
)

call "%NX_MODULES_DIR%\common\console.bat" STEP "Проверка подключения к stock-роутеру..."
call "%NX_MODULES_DIR%\common\network_detection.bat"
if errorlevel 1 goto :fail
if /i not "%NET_ROUTER_IP%"=="%CFG_PREFLASH_LAN_IP%" (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Роутер не находится на целевом LAN %CFG_PREFLASH_LAN_IP%. Сначала выполните пункт 2."
    goto :fail
)

if "%NET_DHCP%"=="0" if /i "%NET_IPV4%"=="%CFG_PREFLASH_PC_IP%" goto :static_ok
call "%NX_MODULES_DIR%\common\console.bat" STEP "Подготовка статического IP ПК %CFG_PREFLASH_PC_IP% для прошивки..."
powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_MODULES_DIR%\common\net.ps1" -Mode set-static -InterfaceName "%NET_ADAPTER_NAME%" -InterfaceIndex "%NET_IF_INDEX%" -IP "%CFG_PREFLASH_PC_IP%" -Mask "%CFG_PREFLASH_PC_MASK%" -Prefix "%CFG_PREFLASH_PC_PREFIX%" -Gateway "%CFG_PREFLASH_PC_GATEWAY%" -DNS "%CFG_PREFLASH_PC_DNS%"
if errorlevel 1 goto :fail
chcp 866 >nul
powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_MODULES_DIR%\common\net.ps1" -Mode verify-static -InterfaceName "%NET_ADAPTER_NAME%" -InterfaceIndex "%NET_IF_INDEX%" -IP "%CFG_PREFLASH_PC_IP%" -Mask "%CFG_PREFLASH_PC_MASK%" -Prefix "%CFG_PREFLASH_PC_PREFIX%" -Gateway "%CFG_PREFLASH_PC_GATEWAY%" -DNS "%CFG_PREFLASH_PC_DNS%"
if errorlevel 1 goto :fail
chcp 866 >nul
set "NET_DHCP=0"
set "NET_IPV4=%CFG_PREFLASH_PC_IP%"
:static_ok

call "%NX_MODULES_DIR%\common\console.bat" STEP "Проверка SSH и модели/разделов роутера..."
call "%NX_MODULES_DIR%\common\router_auth.bat" stock "%NET_ROUTER_IP%"
if errorlevel 1 goto :fail
call "%NX_MODULES_DIR%\common\remote_ops.bat" ssh-exec "grep -q FIP /proc/mtd && grep -q spi0.0 /proc/mtd && grep -q ubi /proc/mtd"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Таблица разделов /proc/mtd не соответствует Netis NX31 (FIP/spi0.0/ubi). Прошивка остановлена."
    goto :fail
)
call "%NX_MODULES_DIR%\common\console.bat" SUCCESS "Роутер и таблица разделов совместимы."

call "%NX_MODULES_DIR%\common\validation.bat" require-nonempty "%CFG_DATA_DIR%\%CFG_FILE_FIP%" "fip.bin"
if errorlevel 1 goto :fail
call "%NX_MODULES_DIR%\common\validation.bat" require-nonempty "%CFG_DATA_DIR%\%CFG_FILE_BL2%" "bl2.bin"
if errorlevel 1 goto :fail
call "%NX_MODULES_DIR%\common\validation.bat" require-nonempty "%CFG_DATA_DIR%\%CFG_SYSUPGRADE_FILE%" "sysupgrade"
if errorlevel 1 goto :fail
call "%NX_MODULES_DIR%\common\validation.bat" require-nonempty "%CFG_DATA_DIR%\%CFG_INITRAMFS_FILE%" "initramfs recovery"
if errorlevel 1 goto :fail
set "SYSUP_NAME_CHECK=%CFG_SYSUPGRADE_FILE:netis_nx31=%"
if /i "%SYSUP_NAME_CHECK%"=="%CFG_SYSUPGRADE_FILE%" (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Имя sysupgrade-образа не содержит netis_nx31. Прошивка остановлена."
    goto :fail
)
set "INITRAMFS_NAME_CHECK=%CFG_INITRAMFS_FILE:netis_nx31=%"
if /i "%INITRAMFS_NAME_CHECK%"=="%CFG_INITRAMFS_FILE%" (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Имя initramfs-образа не содержит netis_nx31. Прошивка остановлена."
    goto :fail
)
call "%NX_MODULES_DIR%\common\console.bat" SUCCESS "Все файлы прошивки найдены, не пусты и соответствуют Netis NX31."

call "%NX_ROOT_DIR%\modules\backup\verify_backup.bat" latest
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Проверенная резервная копия не найдена. Прошивка запрещена. Сначала выполните резервное копирование."
    goto :fail
)

call "%NX_ROOT_DIR%\modules\firmware\flash_fip_bl2.bat"
if errorlevel 1 goto :fail
call "%NX_ROOT_DIR%\modules\firmware\erase_ubi.bat"
if errorlevel 1 goto :fail
call "%NX_ROOT_DIR%\modules\firmware\tftp_recovery.bat"
if errorlevel 1 goto :fail
call "%NX_ROOT_DIR%\modules\firmware\sysupgrade.bat"
if errorlevel 1 goto :fail

call "%NX_MODULES_DIR%\common\console.bat" STEP "Ожидание загрузки OpenWrt после sysupgrade..."
set "BOOT_RESULT=%NX_TEMP_DIR%\boot_dhcp_%RANDOM%_%RANDOM%.txt"
if exist "%BOOT_RESULT%" del /f /q "%BOOT_RESULT%" >nul 2>&1
call "%NX_MODULES_DIR%\common\errors.bat" add-temp "%BOOT_RESULT%"
powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_MODULES_DIR%\common\net.ps1" -Mode reset-dhcp -InterfaceName "%NET_ADAPTER_NAME%" -InterfaceIndex "%NET_IF_INDEX%" -TimeoutSec "%CFG_DHCP_TIMEOUT%" -PollSec "%CFG_POLL_INTERVAL%" -OutputFile "%BOOT_RESULT%"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "ПК не получил DHCP-адрес и шлюз после загрузки OpenWrt."
    goto :fail
)
chcp 866 >nul
if not exist "%BOOT_RESULT%" (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Не найден результат DHCP после загрузки OpenWrt."
    goto :fail
)
for /f "usebackq tokens=1,* delims==" %%A in ("%BOOT_RESULT%") do set "NET_%%A=%%B"
del /f /q "%BOOT_RESULT%" >nul 2>&1
set "BOOT_RESULT="
if not defined NET_ROUTER_IP (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Не определён адрес OpenWrt после загрузки."
    goto :fail
)
set "BOOT_GATEWAY=%NET_ROUTER_IP%"
call "%NX_MODULES_DIR%\common\console.bat" INFO "ПК получил DHCP %NET_IPV4%/%NET_PREFIX%, OpenWrt доступен на %BOOT_GATEWAY%."

set /a BOOT_ATTEMPTS=%CFG_ROUTER_READY_TIMEOUT%/%CFG_POLL_INTERVAL%
if %BOOT_ATTEMPTS% LSS 1 set "BOOT_ATTEMPTS=1"
call "%NX_MODULES_DIR%\common\ssh.bat" wait-open "%BOOT_GATEWAY%" "%CFG_OPENWRT_SSH_USER%" "%BOOT_ATTEMPTS%" "%CFG_POLL_INTERVAL%"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "SSH OpenWrt не стал доступен на %BOOT_GATEWAY%."
    goto :fail
)
call "%NX_MODULES_DIR%\common\console.bat" SUCCESS "SSH OpenWrt доступен на %BOOT_GATEWAY%."

powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_MODULES_DIR%\common\net.ps1" -Mode test-web -TargetIP "%BOOT_GATEWAY%" -TimeoutSec "%CFG_ROUTER_READY_TIMEOUT%" -PollSec "%CFG_POLL_INTERVAL%"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Веб-интерфейс OpenWrt недоступен на %BOOT_GATEWAY%."
    goto :fail
)
chcp 866 >nul

if /i "%FW_MODE%"=="chain" (
    call "%NX_MODULES_DIR%\common\console.bat" SUCCESS "Прошивка выполнена, OpenWrt загружен и доступен по SSH/HTTP на %BOOT_GATEWAY%."
    set "NX_FW_RC=0"
    exit /b 0
)

call "%NX_MODULES_DIR%\common\console.bat" STEP "Установка индивидуального пароля root..."
call "%NX_MODULES_DIR%\common\secrets.bat" ensure root-new
if errorlevel 1 goto :fail
set "NX_OPENWRT_SSH_HOST=%BOOT_GATEWAY%"
powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_MODULES_DIR%\system\openwrt_actions.ps1" -Action set-root
set "ROOT_RC=%ERRORLEVEL%"
chcp 866 >nul
if not "%ROOT_RC%"=="0" (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Не удалось установить пароль root (код %ROOT_RC%)."
    goto :fail
)
call "%NX_MODULES_DIR%\common\console.bat" SUCCESS "Прошивка завершена. OpenWrt доступен на %BOOT_GATEWAY%, пароль root установлен."
call "%NX_MODULES_DIR%\common\secrets.bat" clear-all
exit /b 0

:fail
if defined BOOT_RESULT if exist "%BOOT_RESULT%" del /f /q "%BOOT_RESULT%" >nul 2>&1
call "%NX_MODULES_DIR%\common\logging.bat" write ERROR "firmware_menu завершён с ошибкой."
exit /b 1

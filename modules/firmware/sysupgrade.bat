@echo off
rem Загрузка sysupgrade-образа в recovery initramfs и запуск sysupgrade.
chcp 866 >nul

if not defined NX_ROOT_DIR for %%I in ("%~dp0..\..") do set "NX_ROOT_DIR=%%~fI"
call "%NX_ROOT_DIR%\modules\common\init.bat" admin
if errorlevel 1 exit /b 1

set "SYSUP_HOST=%CFG_PREFLASH_LAN_IP%"
set "FW_LOCAL=%CFG_DATA_DIR%\%CFG_SYSUPGRADE_FILE%"
set "FW_REMOTE=%CFG_REMOTE_TMP%/%CFG_SYSUPGRADE_FILE%"
call "%NX_MODULES_DIR%\common\validation.bat" require-nonempty "%FW_LOCAL%" "sysupgrade"
if errorlevel 1 exit /b 1
call "%NX_MODULES_DIR%\common\validation.bat" require-nonempty "%CFG_SSH%" "ssh.exe"
if errorlevel 1 exit /b 1

if exist "%CFG_SSH_KEYGEN%" "%CFG_SSH_KEYGEN%" -R %SYSUP_HOST% >nul 2>&1
chcp 866 >nul

set /a RECOVERY_ATTEMPTS=%CFG_ROUTER_READY_TIMEOUT%/%CFG_POLL_INTERVAL%
if %RECOVERY_ATTEMPTS% LSS 1 set "RECOVERY_ATTEMPTS=1"
call "%NX_MODULES_DIR%\common\console.bat" STEP "Ожидание SSH recovery initramfs на %SYSUP_HOST%..."
call "%NX_MODULES_DIR%\common\ssh.bat" wait-open "%SYSUP_HOST%" "%CFG_OPENWRT_SSH_USER%" "%RECOVERY_ATTEMPTS%" "%CFG_POLL_INTERVAL%"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "SSH recovery initramfs на %SYSUP_HOST% не стал доступен."
    goto :fail
)
call "%NX_MODULES_DIR%\common\console.bat" SUCCESS "SSH recovery initramfs доступен."

call "%NX_MODULES_DIR%\common\console.bat" STEP "Копирование sysupgrade-образа на роутер..."
call "%NX_MODULES_DIR%\common\scp.bat" put-open "%SYSUP_HOST%" "%CFG_OPENWRT_SSH_USER%" "%FW_LOCAL%" "%FW_REMOTE%"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Не удалось скопировать sysupgrade-образ на роутер."
    goto :fail
)
call "%NX_MODULES_DIR%\common\ssh.bat" run-open "%SYSUP_HOST%" "%CFG_OPENWRT_SSH_USER%" "test -s %FW_REMOTE%"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Файл sysupgrade-образа не подтверждён на роутере."
    goto :fail
)

call "%NX_MODULES_DIR%\common\console.bat" ALERT "ВНИМАНИЕ: запуск sysupgrade" "Устройство начнёт прошивку OpenWrt и перезагрузится." "Не выключайте питание и не прерывайте процесс."
call "%NX_MODULES_DIR%\common\prompt.bat" yesno "Запустить sysupgrade? [Y/N]"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" WARNING "sysupgrade отменён пользователем."
    goto :fail
)

call "%NX_MODULES_DIR%\common\console.bat" STEP "Запуск sysupgrade (интерактивная login-оболочка)..."
"%CFG_SSH%" %CFG_SSH_OPTS% -p %CFG_SSH_PORT% -o ConnectTimeout=%CFG_SSH_CONNECT_TIMEOUT% -o BatchMode=yes -o PasswordAuthentication=no -o KbdInteractiveAuthentication=no -tt "%CFG_OPENWRT_SSH_USER%@%SYSUP_HOST%" "ash -l -c 'sysupgrade %CFG_SYSUPGRADE_FLAGS% %FW_REMOTE%'"
set "SU_RC=%ERRORLEVEL%"
chcp 866 >nul
if not "%SU_RC%"=="0" call "%NX_MODULES_DIR%\common\console.bat" WARNING "SSH-сессия sysupgrade завершилась с кодом %SU_RC%. Успех будет проверен ожиданием загрузки OpenWrt."

taskkill /f /im tftpd64.exe >nul 2>&1
taskkill /f /im tftpd32.exe >nul 2>&1
set "NX_TFTPD_STARTED="
call "%NX_MODULES_DIR%\common\console.bat" SUCCESS "Команда sysupgrade выполнена. Роутер должен перезагрузиться."
exit /b 0

:fail
call "%NX_MODULES_DIR%\common\logging.bat" write ERROR "sysupgrade завершён с ошибкой."
exit /b 1

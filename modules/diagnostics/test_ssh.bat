@echo off
rem Проверка доступности SSH-сервера на роутере.
chcp 866 >nul

if not defined NX_ROOT_DIR for %%I in ("%~dp0..\..") do set "NX_ROOT_DIR=%%~fI"
call "%NX_ROOT_DIR%\modules\common\init.bat" admin
if errorlevel 1 exit /b 1

if not defined NET_ROUTER_IP (
    call "%NX_MODULES_DIR%\common\network_detection.bat"
    if errorlevel 1 (
        call "%NX_MODULES_DIR%\common\console.bat" WARNING "Не удалось определить текущий IP роутера; используется %CFG_ROUTER_IP%."
    )
)
set "SSH_HOST=%~1"
if not defined SSH_HOST set "SSH_HOST=%NET_ROUTER_IP%"
if not defined SSH_HOST set "SSH_HOST=%CFG_ROUTER_IP%"
if not defined SSH_HOST (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Не задан адрес роутера для проверки SSH."
    exit /b 1
)
if not exist "%CFG_SSH_KEYSCAN%" (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Не найден %CFG_SSH_KEYSCAN%."
    exit /b 1
)

call "%NX_MODULES_DIR%\common\console.bat" STEP "Проверка SSH-сервера %SSH_HOST%:%CFG_SSH_PORT%..."
set /a SSH_ATTEMPT=0
:ssh_loop
set /a SSH_ATTEMPT+=1
"%CFG_SSH_KEYSCAN%" -T %CFG_SSH_CONNECT_TIMEOUT% -p %CFG_SSH_PORT% "%SSH_HOST%" >nul 2>&1
if not errorlevel 1 goto :ssh_ok
if %SSH_ATTEMPT% GEQ %CFG_MAX_RETRIES% goto :ssh_fail
timeout /t %CFG_POLL_INTERVAL% /nobreak >nul
goto :ssh_loop

:ssh_ok
chcp 866 >nul
call "%NX_MODULES_DIR%\common\console.bat" SUCCESS "SSH-сервер %SSH_HOST%:%CFG_SSH_PORT% доступен."
exit /b 0

:ssh_fail
chcp 866 >nul
call "%NX_MODULES_DIR%\common\console.bat" ERROR "SSH-сервер %SSH_HOST%:%CFG_SSH_PORT% недоступен за %CFG_MAX_RETRIES% попыток."
exit /b 1

@echo off
chcp 866 >nul
setlocal EnableExtensions DisableDelayedExpansion

set "BASE_DIR=%~dp0"
for %%I in ("%BASE_DIR%..") do set "ROOT_DIR=%%~fI"
if not exist "%ROOT_DIR%\config.bat" (
    echo [ERROR] Не найден config.bat в корне набора.
    exit /b 1
)
if not exist "%BASE_DIR%console.bat" (
    echo [ERROR] Не найден console.bat рядом с test_ssh.bat.
    exit /b 1
)
call "%BASE_DIR%console.bat"
call "%ROOT_DIR%\config.bat"
if errorlevel 1 exit /b 1

set "HOST=%CFG_ROUTER_IP%"
if defined NET_ROUTER_IP set "HOST=%NET_ROUTER_IP%"
set "PORT=%CFG_SSH_PORT%"
set "SSH_KEYSCAN=%CFG_SSH_KEYSCAN%"

if not exist "%SSH_KEYSCAN%" (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Не найден %SSH_KEYSCAN%"
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Убедитесь, что папка OpenSSH находится в той же директории, что и скрипт."
    exit /b 1
)

call "%BASE_DIR%console.bat" STEP "[STEP] Ожидание доступности SSH сервера %HOST%:%PORT%..."
set /a WAIT_COUNT=0

:loop
"%SSH_KEYSCAN%" -T %CFG_SSH_CONNECT_TIMEOUT% -p %PORT% %HOST% >nul 2>&1
if not errorlevel 1 goto :available
set /a WAIT_COUNT+=1
if %WAIT_COUNT% GEQ %CFG_SSH_WAIT_RETRIES% goto :timeout
timeout /t %CFG_POLL_INTERVAL% /nobreak >nul
goto :loop

:available
call "%BASE_DIR%console.bat" SUCCESS "[SUCCESS] SSH сервер %HOST%:%PORT% стал доступен!"
endlocal
pause
exit /b 0

:timeout
call "%BASE_DIR%console.bat" ERROR "[ERROR] SSH сервер %HOST%:%PORT% не стал доступен за отведённое число попыток."
endlocal
pause
exit /b 1

@echo off
rem Проверка реальной SSH-аутентификации с паролем из защищённого файла.
rem Использование: ssh_check.bat [host] [quick|wait]
setlocal EnableExtensions DisableDelayedExpansion

chcp 866 >nul

set "BASE_DIR=%~dp0"
for %%I in ("%BASE_DIR%..") do set "ROOT_DIR=%%~fI"
if not exist "%ROOT_DIR%\config.bat" goto :no_config
if not exist "%BASE_DIR%console.bat" goto :no_console
call "%BASE_DIR%console.bat"
call "%ROOT_DIR%\config.bat"
if errorlevel 1 goto :fail

set "SSH_HOST=%~1"
if not defined SSH_HOST set "SSH_HOST=%NET_ROUTER_IP%"
if not defined SSH_HOST set "SSH_HOST=%CFG_ROUTER_IP%"
set "SSH_MODE=%~2"
if /i "%SSH_MODE%"=="wait" goto :setup_wait
set "SSH_MAX_ATTEMPTS=%CFG_MAX_RETRIES%"
set "SSH_RETRY_DELAY=0"
goto :validate
:setup_wait
set "SSH_MAX_ATTEMPTS=%CFG_SSH_WAIT_RETRIES%"
set "SSH_RETRY_DELAY=%CFG_POLL_INTERVAL%"

:validate
if not defined SSH_HOST (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] ssh_check.bat: не указан адрес роутера."
    goto :fail
)
if not exist "%CFG_SSH%" (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Не найден ssh.exe: %CFG_SSH%"
    goto :fail
)
if not exist "%CFG_SSHPASS%" (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Не найден sshpass.exe: %CFG_SSHPASS%"
    goto :fail
)
if not defined NETIS_SECRET_FILE (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Пароль администратора ещё не запрошен."
    goto :fail
)
if not exist "%NETIS_SECRET_FILE%" (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Защищённый файл пароля не найден."
    goto :fail
)

set /a SSH_ATTEMPT=0
:attempt
set /a SSH_ATTEMPT+=1
call "%BASE_DIR%sshpass.bat" "%CFG_SSH%" %CFG_SSH_OPTS% -p %CFG_SSH_PORT% -o ConnectTimeout=%CFG_SSH_CONNECT_TIMEOUT% -o NumberOfPasswordPrompts=1 "%CFG_SSH_USER%@%SSH_HOST%" "exit 0" >nul 2>&1
if not errorlevel 1 goto :auth_ok
if %SSH_ATTEMPT% GEQ %SSH_MAX_ATTEMPTS% goto :auth_failed
if %SSH_RETRY_DELAY% GTR 0 timeout /t %SSH_RETRY_DELAY% /nobreak >nul
goto :attempt

:auth_ok
call "%BASE_DIR%console.bat" SUCCESS "[SUCCESS] SSH-аутентификация выполнена: %CFG_SSH_USER%@%SSH_HOST%:%CFG_SSH_PORT%."
set "NX_SSHCHK_RC=0"
goto :done

:auth_failed
call "%BASE_DIR%console.bat" ERROR "[ERROR] SSH-аутентификация не выполнена: %CFG_SSH_USER%@%SSH_HOST%:%CFG_SSH_PORT% (попыток: %SSH_ATTEMPT%)."
set "NX_SSHCHK_RC=1"
goto :done

:no_config
echo [ERROR] Не найден config.bat в корне набора.
set "NX_SSHCHK_RC=1"
goto :done

:no_console
echo [ERROR] Не найден console.bat рядом с ssh_check.bat.
set "NX_SSHCHK_RC=1"
goto :done

:fail
set "NX_SSHCHK_RC=1"

:done
chcp 866 >nul
exit /b %NX_SSHCHK_RC%

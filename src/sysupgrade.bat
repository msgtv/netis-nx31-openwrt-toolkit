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
    echo [ERROR] Не найден console.bat рядом с sysupgrade.bat.
    exit /b 1
)
call "%BASE_DIR%console.bat"
call "%ROOT_DIR%\config.bat"
if errorlevel 1 exit /b 1

set "HOST=%CFG_ROUTER_IP%"
if defined NET_ROUTER_IP set "HOST=%NET_ROUTER_IP%"
set "LOCAL_DATA_DIR=%CFG_DATA_DIR%"
set "FW_FILE=%CFG_SYSUPGRADE_FILE%"
set "REMOTE_TMP=%CFG_REMOTE_TMP%"
set "SSH=%CFG_SSH%"
set "SCP=%CFG_SCP%"
set "SSH_OPTS=%CFG_SSH_OPTS%"
set "USER=%CFG_SYSUPGRADE_USER%"

if not exist "%SSH%" (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] ssh.exe не найден в папке %CFG_OPENSSH_DIR%"
    exit /b 1
)

if exist "%CFG_SSH_KEYGEN%" "%CFG_SSH_KEYGEN%" -R %HOST% >nul 2>&1
chcp 866 >nul

call "%BASE_DIR%console.bat" STEP "[STEP] Ожидание доступности SSH на %HOST%..."
set /a WAIT_COUNT=0
:wait_ssh

"%SSH%" %SSH_OPTS% -p %CFG_SSH_PORT% -o ConnectTimeout=%CFG_SSH_CONNECT_TIMEOUT% %USER%@%HOST% "exit" >nul 2>&1
if not errorlevel 1 goto ssh_ready
set /a WAIT_COUNT+=1
if %WAIT_COUNT% GEQ %CFG_SSH_WAIT_RETRIES% goto ssh_timeout
timeout /t %CFG_POLL_INTERVAL% /nobreak >nul
goto wait_ssh

:ssh_timeout
chcp 866 >nul
call "%BASE_DIR%console.bat" ERROR "[ERROR] SSH %HOST% не стал доступен за отведённое число попыток."
goto error

:ssh_ready
chcp 866 >nul
call "%BASE_DIR%console.bat" SUCCESS "[SUCCESS] Доступен."

if not exist "%LOCAL_DATA_DIR%\%FW_FILE%" (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Файл прошивки %FW_FILE% не найден в папке %LOCAL_DATA_DIR%."
    goto error
)

call "%BASE_DIR%console.bat" STEP "[STEP] Копирование файла прошивки на устройство..."
pushd "%LOCAL_DATA_DIR%"
if errorlevel 1 goto error
"%SCP%" %SSH_OPTS% -P %CFG_SSH_PORT% "%FW_FILE%" %USER%@%HOST%:%REMOTE_TMP%/
set "SCP_RC=%ERRORLEVEL%"
popd
if not "%SCP_RC%"=="0" goto error

chcp 866 >nul
call "%BASE_DIR%console.bat" INFO "[INFO] Проверка наличия файла на устройстве..."
"%SSH%" %SSH_OPTS% -p %CFG_SSH_PORT% %USER%@%HOST% "test -f %REMOTE_TMP%/%FW_FILE%" || goto error
chcp 866 >nul

echo.
call "%BASE_DIR%console.bat" WARNING "ВНИМАНИЕ! Сейчас будет запущена команда sysupgrade."
call "%BASE_DIR%console.bat" WARNING "Устройство начнёт процесс прошивки и перезагрузится."
call "%BASE_DIR%console.bat" WARNING "ВАЖНО: Не выключайте питание и не прерывайте процесс!"
echo.
pause

call "%BASE_DIR%console.bat" STEP "[STEP] Запуск sysupgrade (интерактивная login-оболочка)..."
"%SSH%" %SSH_OPTS% -p %CFG_SSH_PORT% -tt %USER%@%HOST% "ash -l -c 'sysupgrade %CFG_SYSUPGRADE_FLAGS% %REMOTE_TMP%/%FW_FILE%'"
chcp 866 >nul

call "%BASE_DIR%console.bat" SUCCESS "[SUCCESS] sysupgrade выполнен, устройство должно перезагрузиться."
taskkill /f /t /im tftpd* >nul 2>&1
endlocal
pause
exit /b 0

:error
chcp 866 >nul
call "%BASE_DIR%console.bat" ERROR "[ERROR] Ошибка при выполнении sysupgrade."
endlocal
pause
exit /b 1

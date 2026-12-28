@echo off
chcp 866 >nul
setlocal EnableExtensions DisableDelayedExpansion

set "BASE_DIR=%~dp0"
for %%I in ("%BASE_DIR%..") do set "ROOT_DIR=%%~fI"
if not exist "%ROOT_DIR%\config.bat" (
    echo [ERROR] Не найден config.bat в корне набора.
    exit /b 1
)
if not exist "%BASE_DIR%\console.bat" (
    echo [ERROR] Не найден console.bat рядом с backup.bat.
    exit /b 1
)
call "%BASE_DIR%\console.bat"
call "%ROOT_DIR%\config.bat"
if errorlevel 1 exit /b 1

set "HOST=%CFG_ROUTER_IP%"
if defined NET_ROUTER_IP set "HOST=%NET_ROUTER_IP%"
set "LOCAL_BACKUP_DIR=%CFG_BACKUP_DIR%"
set "SSH=%CFG_SSH%"
set "SCP=%CFG_SCP%"
set "SSH_OPTS=%CFG_SSH_OPTS% -o ServerAliveInterval=15 -o ServerAliveCountMax=4"

if not defined HOST (
    call "%BASE_DIR%\console.bat" ERROR "[ERROR] Не задан IP-адрес роутера для резервного копирования."
    exit /b 1
)
if not exist "%CFG_SSH%" (
    call "%BASE_DIR%\console.bat" ERROR "[ERROR] Не найден ssh.exe: %CFG_SSH%"
    exit /b 1
)
if not exist "%CFG_SCP%" (
    call "%BASE_DIR%\console.bat" ERROR "[ERROR] Не найден scp.exe: %CFG_SCP%"
    exit /b 1
)
if not exist "%CFG_SSHPASS%" (
    call "%BASE_DIR%\console.bat" ERROR "[ERROR] Не найден sshpass.exe в папке %CFG_OPENSSH_DIR%"
    exit /b 1
)

call "%BASE_DIR%\secret.bat" ensure
set "SECRET_RC=%ERRORLEVEL%"
chcp 866 >nul
if not "%SECRET_RC%"=="0" (
    call "%BASE_DIR%\console.bat" ERROR "[ERROR] Не удалось получить пароль администратора."
    exit /b 1
)

if exist "%CFG_SSH_KEYGEN%" "%CFG_SSH_KEYGEN%" -R %HOST% >nul 2>&1
chcp 866 >nul
call "%BASE_DIR%\console.bat" STEP "[STEP] Ожидание доступности SSH на %HOST%..."
set /a WAIT_COUNT=0
:wait_ssh

call "%BASE_DIR%\sshpass.bat" "%SSH%" %SSH_OPTS% -p %CFG_SSH_PORT% -o ConnectTimeout=%CFG_SSH_CONNECT_TIMEOUT% %CFG_SSH_USER%@%HOST% "exit" >nul 2>&1
if not errorlevel 1 goto ssh_ready
set /a WAIT_COUNT+=1
if %WAIT_COUNT% GEQ %CFG_SSH_WAIT_RETRIES% goto ssh_timeout
call "%BASE_DIR%\console.bat" DEBUG "[DEBUG] %HOST% ещё недоступен, повторная проверка через %CFG_POLL_INTERVAL% секунд..."
timeout /t %CFG_POLL_INTERVAL% /nobreak >nul
goto wait_ssh

:ssh_timeout
call "%BASE_DIR%\console.bat" ERROR "[ERROR] SSH %HOST% не стал доступен за отведённое число попыток."
goto error

:ssh_ready
call "%BASE_DIR%\console.bat" SUCCESS "[SUCCESS] Доступен по SSH. Продолжаем..."
if not exist "%LOCAL_BACKUP_DIR%" mkdir "%LOCAL_BACKUP_DIR%"
call "%BASE_DIR%\console.bat" STEP "[STEP] Создание резервных копий разделов mtd0..mtd5 в %CFG_REMOTE_TMP% роутера и скачивание через SCP..."

call :backup_partition 0 "%CFG_BACKUP_MTD0%"
if errorlevel 1 goto error
call :backup_partition 1 "%CFG_BACKUP_MTD1%"
if errorlevel 1 goto error
call :backup_partition 2 "%CFG_BACKUP_MTD2%"
if errorlevel 1 goto error
call :backup_partition 3 "%CFG_BACKUP_MTD3%"
if errorlevel 1 goto error
call :backup_partition 4 "%CFG_BACKUP_MTD4%"
if errorlevel 1 goto error
call :backup_partition 5 "%CFG_BACKUP_MTD5%"
if errorlevel 1 goto error

call "%BASE_DIR%\console.bat" SUCCESS "[SUCCESS] Все backup-разделы сохранены."
endlocal
exit /b 0

:backup_partition
set "PART_ID=%~1"
set "BACKUP_NAME=%~2"
set "LOCAL_FILE=%LOCAL_BACKUP_DIR%\%BACKUP_NAME%"
set "REMOTE_FILE=%CFG_REMOTE_TMP%/%BACKUP_NAME%"
call "%BASE_DIR%\console.bat" INFO "[INFO] mtd%PART_ID% -> %LOCAL_BACKUP_DIR%\%BACKUP_NAME%..."
if exist "%LOCAL_FILE%" del /f /q "%LOCAL_FILE%" >nul 2>&1
call "%BASE_DIR%\sshpass.bat" "%SSH%" -T %SSH_OPTS% -p %CFG_SSH_PORT% %CFG_SSH_USER%@%HOST% "cat /dev/mtd%PART_ID% | gzip -1 -c > %REMOTE_FILE%"
if errorlevel 1 (
    call :cleanup_remote
    call "%BASE_DIR%\console.bat" ERROR "[ERROR] Ошибка SSH при создании архива mtd%PART_ID%."
    exit /b 1
)
call "%BASE_DIR%\sshpass.bat" "%SSH%" -T %SSH_OPTS% -p %CFG_SSH_PORT% %CFG_SSH_USER%@%HOST% "test -s %REMOTE_FILE%" <nul >nul 2>&1
if errorlevel 1 (
    call :cleanup_remote
    call "%BASE_DIR%\console.bat" ERROR "[ERROR] Архив mtd%PART_ID% не создан на роутере."
    exit /b 1
)
pushd "%LOCAL_BACKUP_DIR%"
if errorlevel 1 (
    call :cleanup_remote
    call "%BASE_DIR%\console.bat" ERROR "[ERROR] Не удалось перейти в каталог резервных копий: %LOCAL_BACKUP_DIR%."
    exit /b 1
)
call "%BASE_DIR%\sshpass.bat" "%SCP%" %SSH_OPTS% -P %CFG_SSH_PORT% %CFG_SSH_USER%@%HOST%:%REMOTE_FILE% "%BACKUP_NAME%"
set "SCP_RC=%ERRORLEVEL%"
popd
if not "%SCP_RC%"=="0" (
    if exist "%LOCAL_FILE%" del /f /q "%LOCAL_FILE%" >nul 2>&1
    call :cleanup_remote
    call "%BASE_DIR%\console.bat" ERROR "[ERROR] Ошибка SCP при скачивании mtd%PART_ID%."
    exit /b 1
)
if not exist "%LOCAL_FILE%" (
    call :cleanup_remote
    call "%BASE_DIR%\console.bat" ERROR "[ERROR] Не создан локальный файл mtd%PART_ID%."
    exit /b 1
)
for %%S in ("%LOCAL_FILE%") do if %%~zS LEQ 0 (
    del /f /q "%LOCAL_FILE%" >nul 2>&1
    call :cleanup_remote
    call "%BASE_DIR%\console.bat" ERROR "[ERROR] Объём резервной копии mtd%PART_ID% пуст."
    exit /b 1
)
call :cleanup_remote
call "%BASE_DIR%\console.bat" SUCCESS "[SUCCESS] mtd%PART_ID% сохранён: %BACKUP_NAME%"
exit /b 0

:cleanup_remote
call "%BASE_DIR%\sshpass.bat" "%SSH%" -T %SSH_OPTS% -p %CFG_SSH_PORT% %CFG_SSH_USER%@%HOST% "rm -f %REMOTE_FILE%" <nul >nul 2>&1
exit /b 0

:error
call "%BASE_DIR%\console.bat" ERROR "[ERROR] Ошибка при подключении или выполнении команды резервного копирования."
endlocal
exit /b 1

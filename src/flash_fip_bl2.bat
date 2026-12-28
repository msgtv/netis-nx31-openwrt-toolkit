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
    echo [ERROR] Не найден console.bat рядом с flash_fip_bl2.bat.
    exit /b 1
)
call "%BASE_DIR%console.bat"
call "%ROOT_DIR%\config.bat"
if errorlevel 1 exit /b 1

set "HOST=%CFG_ROUTER_IP%"
if defined NET_ROUTER_IP set "HOST=%NET_ROUTER_IP%"
set "LOCAL_DATA_DIR=%CFG_DATA_DIR%"
set "LOCAL_BACKUP_DIR=%CFG_BACKUP_DIR%"
set "REMOTE_TMP=%CFG_REMOTE_TMP%"
set "FILE1=%CFG_FILE_FIP%"
set "FILE2=%CFG_FILE_BL2%"
set "BACKUP_FILES=%CFG_BACKUP_FILES%"
set "SSH=%CFG_SSH%"
set "SCP=%CFG_SCP%"
set "SSH_OPTS=%CFG_SSH_OPTS%"

if not exist "%CFG_SSHPASS%" (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] sshpass.exe не найден в папке %CFG_OPENSSH_DIR%"
    exit /b 1
)

call "%BASE_DIR%secret.bat" ensure
set "SECRET_RC=%ERRORLEVEL%"
chcp 866 >nul
if not "%SECRET_RC%"=="0" (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Не удалось получить пароль администратора."
    exit /b 1
)

call "%BASE_DIR%console.bat" STEP "[STEP] Ожидание доступности SSH на %HOST%..."
set /a WAIT_COUNT=0
:wait_ssh

call "%BASE_DIR%sshpass.bat" "%SSH%" %SSH_OPTS% -p %CFG_SSH_PORT% -o ConnectTimeout=%CFG_SSH_CONNECT_TIMEOUT% %CFG_SSH_USER%@%HOST% "exit" >nul 2>&1
if not errorlevel 1 goto ssh_ready
set /a WAIT_COUNT+=1
if %WAIT_COUNT% GEQ %CFG_SSH_WAIT_RETRIES% goto ssh_timeout
call "%BASE_DIR%console.bat" DEBUG "[DEBUG] %HOST% ещё недоступен, повторная проверка через %CFG_POLL_INTERVAL% секунд..."
timeout /t %CFG_POLL_INTERVAL% /nobreak >nul
goto wait_ssh

:ssh_timeout
call "%BASE_DIR%console.bat" ERROR "[ERROR] SSH %HOST% не стал доступен за отведённое число попыток."
goto error

:ssh_ready
call "%BASE_DIR%console.bat" SUCCESS "[SUCCESS] Доступен по SSH. Продолжаем..."

call "%BASE_DIR%console.bat" INFO "[INFO] Проверяем наличие backup-файлов в папке %LOCAL_BACKUP_DIR%..."
for %%f in (%BACKUP_FILES%) do (
    if not exist "%LOCAL_BACKUP_DIR%\%%f" (
        call "%BASE_DIR%console.bat" ALERT "ОТСУТСТВУЕТ BACKUP-ФАЙЛ: %%f" "ДАЛЬНЕЙШИЕ ДЕЙСТВИЯ НА СВОЙ СТРАХ И РИСК!"
        pause
    )
)

call "%BASE_DIR%console.bat" STEP "[STEP] Копируем файлы на роутер..."
pushd "%LOCAL_DATA_DIR%"
if errorlevel 1 goto error
set "SCP_RC1=0"
set "SCP_RC2=0"
call "%BASE_DIR%sshpass.bat" "%SCP%" %SSH_OPTS% -P %CFG_SSH_PORT% "%FILE1%" %CFG_SSH_USER%@%HOST%:%REMOTE_TMP%/
set "SCP_RC1=%ERRORLEVEL%"
if "%SCP_RC1%"=="0" call "%BASE_DIR%sshpass.bat" "%SCP%" %SSH_OPTS% -P %CFG_SSH_PORT% "%FILE2%" %CFG_SSH_USER%@%HOST%:%REMOTE_TMP%/
if "%SCP_RC1%"=="0" set "SCP_RC2=%ERRORLEVEL%"
popd
if not "%SCP_RC1%"=="0" goto error
if not "%SCP_RC2%"=="0" goto error

call "%BASE_DIR%console.bat" INFO "[INFO] Проверяем наличие файлов %FILE1% и %FILE2% в %REMOTE_TMP%..."
call "%BASE_DIR%sshpass.bat" "%SSH%" %SSH_OPTS% -p %CFG_SSH_PORT% %CFG_SSH_USER%@%HOST% "test -f %REMOTE_TMP%/%FILE1% && test -f %REMOTE_TMP%/%FILE2%" || goto error

call "%BASE_DIR%console.bat" STEP "[STEP] Файлы присутствуют. Выполняем команды на роутере..."
call "%BASE_DIR%sshpass.bat" "%SSH%" %SSH_OPTS% -p %CFG_SSH_PORT% %CFG_SSH_USER%@%HOST% "mtd write %REMOTE_TMP%/%FILE1% %CFG_MTD_FIP% >/dev/null 2>&1" || goto error
call "%BASE_DIR%sshpass.bat" "%SSH%" %SSH_OPTS% -p %CFG_SSH_PORT% %CFG_SSH_USER%@%HOST% "mtd write %REMOTE_TMP%/%FILE2% %CFG_MTD_BL2% >/dev/null 2>&1" || goto error
call "%BASE_DIR%sshpass.bat" "%SSH%" %SSH_OPTS% -p %CFG_SSH_PORT% %CFG_SSH_USER%@%HOST% "sync >/dev/null 2>&1" || goto error
call "%BASE_DIR%console.bat" SUCCESS "[SUCCESS] Все команды успешно выполнены."
endlocal
exit /b 0

:error
call "%BASE_DIR%console.bat" ERROR "[ERROR] Ошибка при выполнении записи загрузчика."
endlocal
exit /b 1

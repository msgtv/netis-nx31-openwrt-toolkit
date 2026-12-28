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
    echo [ERROR] Не найден console.bat рядом с erase_ubi_reboot.bat.
    exit /b 1
)
call "%BASE_DIR%console.bat"
call "%ROOT_DIR%\config.bat"
if errorlevel 1 exit /b 1

set "HOST=%CFG_ROUTER_IP%"
if defined NET_ROUTER_IP set "HOST=%NET_ROUTER_IP%"
set "SSH=%CFG_SSH%"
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
exit /b 1

:ssh_ready
call "%BASE_DIR%console.bat" SUCCESS "[SUCCESS] Доступен по SSH. Продолжаем..."

call "%BASE_DIR%console.bat" STEP "[STEP] Копирование busybox в /tmp..."
call "%BASE_DIR%sshpass.bat" "%SSH%" %SSH_OPTS% -p %CFG_SSH_PORT% %CFG_SSH_USER%@%HOST% "cp $(which busybox) /tmp/busybox && chmod +x /tmp/busybox"
if errorlevel 1 (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] КРИТИЧЕСКАЯ ОШИБКА: Не удалось скопировать busybox. Перезагрузка невозможна."
    exit /b 1
)

call "%BASE_DIR%console.bat" ALERT "ВНИМАНИЕ! ОПАСНОСТЬ!" "БУДЕТ УДАЛЁН ОСНОВНОЙ РАЗДЕЛ С ПРОШИВКОЙ UBI!"
echo.
pause

call "%BASE_DIR%console.bat" STEP "[STEP] Стирание раздела ubi..."
call "%BASE_DIR%sshpass.bat" "%SSH%" %SSH_OPTS% -p %CFG_SSH_PORT% %CFG_SSH_USER%@%HOST% "mtd erase ubi >/dev/null 2>&1"
if errorlevel 1 (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Не удалось выполнить команду 'mtd erase ubi'"
    pause
    exit /b 1
)
call "%BASE_DIR%console.bat" SUCCESS "[SUCCESS] Стирание выполнено."

call "%BASE_DIR%console.bat" STEP "[STEP] Синхронизация файловой системы и перезагрузка..."
call "%BASE_DIR%sshpass.bat" "%SSH%" %SSH_OPTS% -p %CFG_SSH_PORT% %CFG_SSH_USER%@%HOST% "sh -c 'sleep 1 && /tmp/busybox sync && /tmp/busybox reboot -f &'" >nul 2>&1

call "%BASE_DIR%console.bat" SUCCESS "[SUCCESS] Команда перезагрузки отправлена. Устройство перезагружается..."
pause
endlocal
exit /b 0

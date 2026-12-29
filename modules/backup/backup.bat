@echo off
rem Резервное копирование шести разделов MTD stock-роутера или OpenWrt.
chcp 866 >nul

if not defined NX_ROOT_DIR for %%I in ("%~dp0..\..") do set "NX_ROOT_DIR=%%~fI"
if not defined NX_MODULES_DIR call "%NX_ROOT_DIR%\modules\common\init.bat"
if errorlevel 1 exit /b 1

if /i "%~1"=="menu" goto :menu
if /i "%~1"=="create" goto :create
if /i "%~1"=="verify" goto :verify
if "%~1"=="" goto :create
echo [ERROR] backup.bat: неизвестное действие "%~1".
exit /b 1

:menu
call "%NX_MODULES_DIR%\common\init.bat" admin
if errorlevel 1 exit /b 1
call "%NX_MODULES_DIR%\common\secrets.bat" clear-all >nul 2>&1
call "%NX_MODULES_DIR%\common\console.bat" SECTION "Резервное копирование" "6 разделов MTD"
:menu_loop
echo.
echo   [1] Создать резервную копию
echo   [2] Проверить последнюю копию
echo   [3] Восстановить раздел из копии
echo   [0] Назад
echo.
set "BM_CHOICE="
set /p "BM_CHOICE=Выберите действие: "
if defined BM_CHOICE for /f "tokens=1" %%A in ("%BM_CHOICE%") do set "BM_CHOICE=%%A"
if "%BM_CHOICE%"=="1" goto :menu_create
if "%BM_CHOICE%"=="2" goto :menu_verify
if "%BM_CHOICE%"=="3" goto :menu_restore
if "%BM_CHOICE%"=="0" exit /b 0
call "%NX_MODULES_DIR%\common\console.bat" WARNING "Введите 0, 1, 2 или 3."
goto :menu_loop

:menu_create
call "%~f0" create
set "BM_RC=%ERRORLEVEL%"
call "%NX_MODULES_DIR%\common\secrets.bat" clear-all >nul 2>&1
if not "%BM_RC%"=="0" call "%NX_MODULES_DIR%\common\console.bat" ERROR "Резервное копирование завершилось с кодом %BM_RC%."
pause
goto :menu_loop

:menu_verify
call "%~f0" verify
set "BM_RC=%ERRORLEVEL%"
call "%NX_MODULES_DIR%\common\secrets.bat" clear-all >nul 2>&1
if not "%BM_RC%"=="0" call "%NX_MODULES_DIR%\common\console.bat" ERROR "Проверка завершилась с кодом %BM_RC%."
pause
goto :menu_loop

:menu_restore
call "%NX_ROOT_DIR%\modules\backup\restore.bat"
set "BM_RC=%ERRORLEVEL%"
call "%NX_MODULES_DIR%\common\secrets.bat" clear-all >nul 2>&1
if not "%BM_RC%"=="0" call "%NX_MODULES_DIR%\common\console.bat" ERROR "Восстановление завершилось с кодом %BM_RC%."
pause
goto :menu_loop

:verify
call "%NX_MODULES_DIR%\common\init.bat"
if errorlevel 1 exit /b 1
if "%~2"=="" (
    call "%NX_ROOT_DIR%\modules\backup\verify_backup.bat" latest
) else (
    call "%NX_ROOT_DIR%\modules\backup\verify_backup.bat" "%~2"
)
exit /b %ERRORLEVEL%

:create
call "%NX_MODULES_DIR%\common\init.bat" admin
if errorlevel 1 exit /b 1
call "%NX_MODULES_DIR%\common\console.bat" STEP "Определение подключения к роутеру..."
call "%NX_MODULES_DIR%\common\network_detection.bat"
if errorlevel 1 goto :create_fail

if defined NX_BACKUP_PROFILE (
    call "%NX_MODULES_DIR%\common\router_auth.bat" "%NX_BACKUP_PROFILE%" "%NET_ROUTER_IP%"
) else (
    call "%NX_MODULES_DIR%\common\router_auth.bat" prompt "%NET_ROUTER_IP%"
)
if errorlevel 1 goto :create_fail

set "NX_AUTH_HOST_BAK=%NX_AUTH_HOST%"
set "NX_AUTH_USER_BAK=%NX_AUTH_USER%"
set "NX_AUTH_MODE_BAK=%NX_AUTH_MODE%"
set "NX_AUTH_SECRET_BAK=%NX_AUTH_SECRET_FILE%"

call "%NX_MODULES_DIR%\common\console.bat" STEP "Проверка свободного места на роутере..."
call :ssh_exec "FREE=$(df -k /tmp | awk 'NR==2 {print $4}'); echo Free_tmp_KB=$FREE; [ $FREE -ge 1024 ]"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Недостаточно свободного места в /tmp роутера или проверка не выполнена."
    goto :create_fail
)

set "BAK_TS_DATE="
set "BAK_TS_TIME="
for /f "tokens=1,2" %%A in ('powershell -NoProfile -ExecutionPolicy Bypass -Command "$d=Get-Date; [Console]::Out.WriteLine($d.ToString('yyyy-MM-dd')+' '+$d.ToString('HH-mm-ss'))" 2^>nul') do (
    set "BAK_TS_DATE=%%A"
    set "BAK_TS_TIME=%%B"
)
if not defined BAK_TS_DATE set "BAK_TS_DATE=%NX_RUN_DATE%"
if not defined BAK_TS_TIME set "BAK_TS_TIME=%NX_RUN_FILE_TIME%"
set "BAK_SESSION_NAME=Netis_NX31_%BAK_TS_DATE%_%BAK_TS_TIME%"
set "BAK_SESSION_DIR=%CFG_BACKUP_DIR%\%BAK_SESSION_NAME%"
if exist "%BAK_SESSION_DIR%" set "BAK_SESSION_DIR=%CFG_BACKUP_DIR%\%BAK_SESSION_NAME%_%RANDOM%"
if not exist "%CFG_BACKUP_DIR%" mkdir "%CFG_BACKUP_DIR%" >nul 2>&1
mkdir "%BAK_SESSION_DIR%" >nul 2>&1
if not exist "%BAK_SESSION_DIR%" (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Не удалось создать каталог резервной копии: %BAK_SESSION_DIR%"
    goto :create_fail
)
call "%NX_MODULES_DIR%\common\console.bat" STEP "Создание резервной копии разделов mtd0..mtd5..."
call :backup_partition 0 "%CFG_BACKUP_MTD0%"
if errorlevel 1 goto :create_fail_session
call :backup_partition 1 "%CFG_BACKUP_MTD1%"
if errorlevel 1 goto :create_fail_session
call :backup_partition 2 "%CFG_BACKUP_MTD2%"
if errorlevel 1 goto :create_fail_session
call :backup_partition 3 "%CFG_BACKUP_MTD3%"
if errorlevel 1 goto :create_fail_session
call :backup_partition 4 "%CFG_BACKUP_MTD4%"
if errorlevel 1 goto :create_fail_session
call :backup_partition 5 "%CFG_BACKUP_MTD5%"
if errorlevel 1 goto :create_fail_session

call "%NX_MODULES_DIR%\common\console.bat" STEP "Проверка gzip, создание backup.tar.gz и backup_info.txt..."
powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_ROOT_DIR%\modules\backup\backup_archive.ps1" -Action finalize -Dir "%BAK_SESSION_DIR%" -Router "%NX_AUTH_HOST_BAK%" -SshUser "%NX_AUTH_USER_BAK%" -SshMode "%NX_AUTH_MODE_BAK%"
set "BAK_FINAL_RC=%ERRORLEVEL%"
chcp 866 >nul
if not "%BAK_FINAL_RC%"=="0" (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Итоговая проверка резервной копии не пройдена."
    goto :create_fail_session
)

set "NX_LAST_BACKUP_DIR=%BAK_SESSION_DIR%"
call "%NX_MODULES_DIR%\common\console.bat" SUCCESS "Резервная копия создана и проверена: %BAK_SESSION_DIR%"
call "%NX_MODULES_DIR%\common\console.bat" INFO "Архив: %BAK_SESSION_DIR%\backup.tar.gz"
call "%NX_MODULES_DIR%\common\console.bat" INFO "Отчёт: %BAK_SESSION_DIR%\backup_info.txt"
exit /b 0

:create_fail_session
call "%NX_MODULES_DIR%\common\console.bat" WARNING "Неполная резервная копия будет удалена: %BAK_SESSION_DIR%"
if exist "%BAK_SESSION_DIR%" rmdir /s /q "%BAK_SESSION_DIR%" >nul 2>&1
:create_fail
call "%NX_MODULES_DIR%\common\logging.bat" write ERROR "backup завершён с ошибкой."
exit /b 1

:backup_partition
set "BP_ID=%~1"
set "BP_NAME=%~2"
set "BP_LOCAL=%BAK_SESSION_DIR%\%BP_NAME%"
set "BP_REMOTE=%CFG_REMOTE_TMP%/%BP_NAME%"
call "%NX_MODULES_DIR%\common\console.bat" INFO "mtd%BP_ID% -> %BP_NAME%"
if exist "%BP_LOCAL%" del /f /q "%BP_LOCAL%" >nul 2>&1
call :ssh_exec "cat /dev/mtd%BP_ID% | gzip -1 -c > %BP_REMOTE%"
if errorlevel 1 goto :bp_fail
call :ssh_exec "test -s %BP_REMOTE%"
if errorlevel 1 goto :bp_fail
call :scp_get "%BP_REMOTE%" "%BP_LOCAL%"
if errorlevel 1 goto :bp_fail
if not exist "%BP_LOCAL%" goto :bp_fail
for %%F in ("%BP_LOCAL%") do if %%~zF LEQ 0 goto :bp_fail
call :remote_cleanup "%BP_REMOTE%"
call "%NX_MODULES_DIR%\common\console.bat" SUCCESS "mtd%BP_ID% сохранён: %BP_NAME%"
exit /b 0

:bp_fail
if exist "%BP_LOCAL%" del /f /q "%BP_LOCAL%" >nul 2>&1
call :remote_cleanup "%BP_REMOTE%"
call "%NX_MODULES_DIR%\common\console.bat" ERROR "Ошибка резервного копирования mtd%BP_ID%."
exit /b 1

:ssh_exec
if /i "%NX_AUTH_MODE_BAK%"=="open" call "%NX_MODULES_DIR%\common\ssh.bat" run-open "%NX_AUTH_HOST_BAK%" "%NX_AUTH_USER_BAK%" "%~1"
if /i "%NX_AUTH_MODE_BAK%"=="password" call "%NX_MODULES_DIR%\common\ssh.bat" run-auth "%NX_AUTH_SECRET_BAK%" "%NX_AUTH_HOST_BAK%" "%NX_AUTH_USER_BAK%" "%~1"
exit /b %ERRORLEVEL%

:scp_get
if /i "%NX_AUTH_MODE_BAK%"=="open" call "%NX_MODULES_DIR%\common\scp.bat" get-open "%NX_AUTH_HOST_BAK%" "%NX_AUTH_USER_BAK%" "%~1" "%~2"
if /i "%NX_AUTH_MODE_BAK%"=="password" call "%NX_MODULES_DIR%\common\scp.bat" get-auth "%NX_AUTH_SECRET_BAK%" "%NX_AUTH_HOST_BAK%" "%NX_AUTH_USER_BAK%" "%~1" "%~2"
exit /b %ERRORLEVEL%

:remote_cleanup
call :ssh_exec "rm -f %~1" >nul 2>&1
exit /b 0

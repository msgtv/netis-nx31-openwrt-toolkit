@echo off
rem Ручное восстановление выбранного раздела из проверенной резервной копии.
chcp 866 >nul

if not defined NX_ROOT_DIR for %%I in ("%~dp0..\..") do set "NX_ROOT_DIR=%%~fI"
call "%NX_ROOT_DIR%\modules\common\init.bat" admin
if errorlevel 1 exit /b 1

call "%NX_MODULES_DIR%\common\console.bat" STEP "Определение подключения к роутеру..."
call "%NX_MODULES_DIR%\common\network_detection.bat"
if errorlevel 1 goto :fail

if defined NX_BACKUP_PROFILE (
    call "%NX_MODULES_DIR%\common\router_auth.bat" "%NX_BACKUP_PROFILE%" "%NET_ROUTER_IP%"
) else (
    call "%NX_MODULES_DIR%\common\router_auth.bat" prompt "%NET_ROUTER_IP%"
)
if errorlevel 1 goto :fail
set "NX_AUTH_HOST_BAK=%NX_AUTH_HOST%"
set "NX_AUTH_USER_BAK=%NX_AUTH_USER%"
set "NX_AUTH_MODE_BAK=%NX_AUTH_MODE%"
set "NX_AUTH_SECRET_BAK=%NX_AUTH_SECRET_FILE%"

call "%NX_ROOT_DIR%\modules\backup\verify_backup.bat" latest
if errorlevel 1 goto :fail
set "RESTORE_DIR=%NX_VERIFIED_BACKUP_DIR%"
if not defined RESTORE_DIR goto :fail

:choose_partition
echo.
call "%NX_MODULES_DIR%\common\console.bat" INFO "Резервная копия: %RESTORE_DIR%"
echo   [0] mtd0  %CFG_MTD_PART0%
echo   [1] mtd1  %CFG_MTD_PART1%
echo   [2] mtd2  %CFG_MTD_PART2%
echo   [3] mtd3  %CFG_MTD_PART3%
echo   [4] mtd4  %CFG_MTD_PART4%
echo   [5] mtd5  %CFG_MTD_PART5%  (восстановление из работающей системы запрещено)
echo.
set "RESTORE_ID="
set "RESTORE_CHOICE="
set /p "RESTORE_CHOICE=Выберите номер раздела для восстановления: "
if defined RESTORE_CHOICE for /f "tokens=1" %%A in ("%RESTORE_CHOICE%") do set "RESTORE_CHOICE=%%A"
if "%RESTORE_CHOICE%"=="0" set "RESTORE_ID=0"
if "%RESTORE_CHOICE%"=="1" set "RESTORE_ID=1"
if "%RESTORE_CHOICE%"=="2" set "RESTORE_ID=2"
if "%RESTORE_CHOICE%"=="3" set "RESTORE_ID=3"
if "%RESTORE_CHOICE%"=="4" set "RESTORE_ID=4"
if "%RESTORE_CHOICE%"=="5" set "RESTORE_ID=5"
if not defined RESTORE_ID (
    call "%NX_MODULES_DIR%\common\console.bat" WARNING "Введите номер раздела от 0 до 5."
    goto :choose_partition
)
if "%RESTORE_ID%"=="5" (
    call "%NX_MODULES_DIR%\common\console.bat" WARNING "Восстановление ubi из работающей системы небезопасно. Используйте recovery/sysupgrade."
    goto :fail
)

set "RESTORE_FILE="
set "RESTORE_PART="
if "%RESTORE_ID%"=="0" set "RESTORE_FILE=%CFG_BACKUP_MTD0%"
if "%RESTORE_ID%"=="0" set "RESTORE_PART=%CFG_MTD_PART0%"
if "%RESTORE_ID%"=="1" set "RESTORE_FILE=%CFG_BACKUP_MTD1%"
if "%RESTORE_ID%"=="1" set "RESTORE_PART=%CFG_MTD_PART1%"
if "%RESTORE_ID%"=="2" set "RESTORE_FILE=%CFG_BACKUP_MTD2%"
if "%RESTORE_ID%"=="2" set "RESTORE_PART=%CFG_MTD_PART2%"
if "%RESTORE_ID%"=="3" set "RESTORE_FILE=%CFG_BACKUP_MTD3%"
if "%RESTORE_ID%"=="3" set "RESTORE_PART=%CFG_MTD_PART3%"
if "%RESTORE_ID%"=="4" set "RESTORE_FILE=%CFG_BACKUP_MTD4%"
if "%RESTORE_ID%"=="4" set "RESTORE_PART=%CFG_MTD_PART4%"
set "RESTORE_LOCAL=%RESTORE_DIR%\%RESTORE_FILE%"
if not exist "%RESTORE_LOCAL%" (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Файл резервной копии не найден: %RESTORE_LOCAL%"
    goto :fail
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_ROOT_DIR%\modules\backup\backup_archive.ps1" -Action verify-file -File "%RESTORE_LOCAL%"
if errorlevel 1 (
    chcp 866 >nul
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Файл резервной копии не прошёл проверку gzip."
    goto :fail
)
chcp 866 >nul

call "%NX_MODULES_DIR%\common\console.bat" ALERT "ОПАСНАЯ ОПЕРАЦИЯ: запись раздела %RESTORE_PART% (mtd%RESTORE_ID%)" "Не выключайте питание. Проверьте выбранный раздел." "После записи перезагрузка автоматически не выполняется."
call "%NX_MODULES_DIR%\common\prompt.bat" confirm-word "Для продолжения введите RESTORE:" "RESTORE"
if errorlevel 1 goto :fail

set "RESTORE_REMOTE_GZ=%CFG_REMOTE_TMP%/nx31_restore_%RANDOM%.bin.gz"
set "RESTORE_REMOTE_BIN=%CFG_REMOTE_TMP%/nx31_restore_%RANDOM%.bin"
call :scp_put "%RESTORE_LOCAL%" "%RESTORE_REMOTE_GZ%"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Не удалось загрузить файл на роутер."
    goto :restore_fail_remote
)
call :ssh_exec "gzip -dc %RESTORE_REMOTE_GZ% > %RESTORE_REMOTE_BIN% && test -s %RESTORE_REMOTE_BIN% && grep -q %RESTORE_PART% /proc/mtd"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Проверка раздела или распаковка на роутере не выполнены."
    goto :restore_fail_remote
)
call :ssh_exec "mtd write %RESTORE_REMOTE_BIN% %RESTORE_PART% && sync"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Команда mtd write завершилась ошибкой. Не перезагружайте роутер без диагностики."
    goto :restore_fail_remote
)
call :remote_cleanup "%RESTORE_REMOTE_GZ%" "%RESTORE_REMOTE_BIN%"
call "%NX_MODULES_DIR%\common\console.bat" SUCCESS "Раздел %RESTORE_PART% (mtd%RESTORE_ID%) восстановлен из резервной копии."
call "%NX_MODULES_DIR%\common\console.bat" INFO "Перезагрузка не выполнялась. Перезагрузите роутер вручную при необходимости."
exit /b 0

:restore_fail_remote
call :remote_cleanup "%RESTORE_REMOTE_GZ%" "%RESTORE_REMOTE_BIN%"
goto :fail

:fail
call "%NX_MODULES_DIR%\common\logging.bat" write ERROR "restore завершён с ошибкой."
exit /b 1

:ssh_exec
if /i "%NX_AUTH_MODE_BAK%"=="open" call "%NX_MODULES_DIR%\common\ssh.bat" run-open "%NX_AUTH_HOST_BAK%" "%NX_AUTH_USER_BAK%" "%~1"
if /i "%NX_AUTH_MODE_BAK%"=="password" call "%NX_MODULES_DIR%\common\ssh.bat" run-auth "%NX_AUTH_SECRET_BAK%" "%NX_AUTH_HOST_BAK%" "%NX_AUTH_USER_BAK%" "%~1"
exit /b %ERRORLEVEL%

:scp_put
if /i "%NX_AUTH_MODE_BAK%"=="open" call "%NX_MODULES_DIR%\common\scp.bat" put-open "%NX_AUTH_HOST_BAK%" "%NX_AUTH_USER_BAK%" "%~1" "%~2"
if /i "%NX_AUTH_MODE_BAK%"=="password" call "%NX_MODULES_DIR%\common\scp.bat" put-auth "%NX_AUTH_SECRET_BAK%" "%NX_AUTH_HOST_BAK%" "%NX_AUTH_USER_BAK%" "%~1" "%~2"
exit /b %ERRORLEVEL%

:remote_cleanup
call :ssh_exec "rm -f %~1 %~2" >nul 2>&1
exit /b 0

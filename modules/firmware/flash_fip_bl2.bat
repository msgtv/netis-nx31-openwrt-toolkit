@echo off
rem Запись загрузчика: fip.bin -> FIP, bl2.bin -> spi0.0.
chcp 866 >nul

if not defined NX_ROOT_DIR for %%I in ("%~dp0..\..") do set "NX_ROOT_DIR=%%~fI"
call "%NX_ROOT_DIR%\modules\common\preflash_auth.bat"
if errorlevel 1 exit /b 1

if not defined NX_VERIFIED_BACKUP_DIR (
    call "%NX_ROOT_DIR%\modules\backup\verify_backup.bat" latest
    if errorlevel 1 (
        call "%NX_MODULES_DIR%\common\console.bat" ERROR "Проверенная резервная копия не найдена. Запись загрузчика запрещена."
        exit /b 1
    )
)

set "FIP_LOCAL=%CFG_DATA_DIR%\%CFG_FILE_FIP%"
set "BL2_LOCAL=%CFG_DATA_DIR%\%CFG_FILE_BL2%"
call "%NX_MODULES_DIR%\common\validation.bat" require-nonempty "%FIP_LOCAL%" "FIP"
if errorlevel 1 exit /b 1
call "%NX_MODULES_DIR%\common\validation.bat" require-nonempty "%BL2_LOCAL%" "BL2"
if errorlevel 1 exit /b 1

call "%NX_MODULES_DIR%\common\console.bat" STEP "Проверка совместимости разделов роутера..."
call "%NX_MODULES_DIR%\common\remote_ops.bat" ssh-exec "grep -q FIP /proc/mtd && grep -q spi0.0 /proc/mtd && grep -q ubi /proc/mtd"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Разделы FIP/spi0.0/ubi не найдены в /proc/mtd. Прошивка загрузчика остановлена."
    exit /b 1
)

set "REMOTE_FIP=%CFG_REMOTE_TMP%/%CFG_FILE_FIP%"
set "REMOTE_BL2=%CFG_REMOTE_TMP%/%CFG_FILE_BL2%"
call "%NX_MODULES_DIR%\common\console.bat" STEP "Копирование fip.bin и bl2.bin на роутер..."
call "%NX_MODULES_DIR%\common\remote_ops.bat" scp-put "%FIP_LOCAL%" "%REMOTE_FIP%"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Не удалось скопировать %CFG_FILE_FIP% на роутер."
    goto :fail_cleanup
)
call "%NX_MODULES_DIR%\common\remote_ops.bat" scp-put "%BL2_LOCAL%" "%REMOTE_BL2%"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Не удалось скопировать %CFG_FILE_BL2% на роутер."
    goto :fail_cleanup
)
call "%NX_MODULES_DIR%\common\remote_ops.bat" ssh-exec "test -s %REMOTE_FIP% && test -s %REMOTE_BL2%"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Файлы загрузчика не подтверждены на роутере."
    goto :fail_cleanup
)

call "%NX_MODULES_DIR%\common\console.bat" ALERT "ОПАСНАЯ ОПЕРАЦИЯ: запись загрузчика FIP и BL2" "fip.bin будет записан в FIP, bl2.bin - в spi0.0." "Не выключайте питание во время записи." "Повторная прошивка загрузчика автоматически не выполняется."
call "%NX_MODULES_DIR%\common\prompt.bat" confirm-word "Для продолжения введите FLASH:" "FLASH"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" WARNING "Запись загрузчика отменена пользователем."
    goto :fail_cleanup
)

call "%NX_MODULES_DIR%\common\console.bat" STEP "Запись fip.bin в FIP и bl2.bin в spi0.0..."
call "%NX_MODULES_DIR%\common\remote_ops.bat" ssh-exec "mtd write %REMOTE_FIP% %CFG_MTD_FIP% >/dev/null 2>&1"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Ошибка записи FIP."
    goto :fail
)
call "%NX_MODULES_DIR%\common\remote_ops.bat" ssh-exec "mtd write %REMOTE_BL2% %CFG_MTD_BL2% >/dev/null 2>&1"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Ошибка записи BL2. Не перезагружайте роутер без диагностики."
    goto :fail
)
call "%NX_MODULES_DIR%\common\remote_ops.bat" ssh-exec "sync >/dev/null 2>&1"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Ошибка sync после записи загрузчика."
    goto :fail
)
call "%NX_MODULES_DIR%\common\remote_ops.bat" cleanup-remote "%REMOTE_FIP%" >nul 2>&1
call "%NX_MODULES_DIR%\common\remote_ops.bat" cleanup-remote "%REMOTE_BL2%" >nul 2>&1
call "%NX_MODULES_DIR%\common\console.bat" SUCCESS "Загрузчик записан: FIP и spi0.0."
exit /b 0

:fail_cleanup
call "%NX_MODULES_DIR%\common\remote_ops.bat" cleanup-remote "%REMOTE_FIP%" >nul 2>&1
call "%NX_MODULES_DIR%\common\remote_ops.bat" cleanup-remote "%REMOTE_BL2%" >nul 2>&1
:fail
call "%NX_MODULES_DIR%\common\logging.bat" write ERROR "flash_fip_bl2 завершён с ошибкой."
exit /b 1

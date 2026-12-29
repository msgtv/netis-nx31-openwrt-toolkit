@echo off
rem Стирание раздела ubi и перезагрузка в режим восстановления.
chcp 866 >nul

if not defined NX_ROOT_DIR for %%I in ("%~dp0..\..") do set "NX_ROOT_DIR=%%~fI"
call "%NX_ROOT_DIR%\modules\common\preflash_auth.bat"
if errorlevel 1 exit /b 1

if not defined NX_VERIFIED_BACKUP_DIR (
    call "%NX_ROOT_DIR%\modules\backup\verify_backup.bat" latest
    if errorlevel 1 (
        call "%NX_MODULES_DIR%\common\console.bat" ERROR "Проверенная резервная копия не найдена. Стирание UBI запрещено."
        exit /b 1
    )
)

call "%NX_MODULES_DIR%\common\console.bat" STEP "Проверка раздела ubi и подготовка busybox..."
call "%NX_MODULES_DIR%\common\remote_ops.bat" ssh-exec "grep -q ubi /proc/mtd"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Раздел ubi не найден в /proc/mtd."
    exit /b 1
)
call "%NX_MODULES_DIR%\common\remote_ops.bat" ssh-exec "cp $(which busybox) /tmp/busybox && chmod +x /tmp/busybox"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Не удалось скопировать busybox. Перезагрузка невозможна."
    exit /b 1
)

call "%NX_MODULES_DIR%\common\console.bat" ALERT "ОПАСНАЯ ОПЕРАЦИЯ: безвозвратное стирание раздела ubi" "Будет удалён основной раздел прошивки UBI." "После стирания роутер загрузится только через recovery/TFTP." "Не выключайте питание во время операции."
call "%NX_MODULES_DIR%\common\prompt.bat" confirm-word "Для продолжения введите ERASE:" "ERASE"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" WARNING "Стирание UBI отменено пользователем."
    exit /b 1
)

call "%NX_MODULES_DIR%\common\console.bat" STEP "Стирание раздела ubi..."
call "%NX_MODULES_DIR%\common\remote_ops.bat" ssh-exec "mtd erase ubi >/dev/null 2>&1"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Не удалось выполнить команду mtd erase ubi."
    exit /b 1
)
call "%NX_MODULES_DIR%\common\console.bat" SUCCESS "Стирание UBI выполнено."

call "%NX_MODULES_DIR%\common\console.bat" STEP "Синхронизация и перезагрузка..."
call "%NX_MODULES_DIR%\common\remote_ops.bat" ssh-exec "sh -c 'sleep 1 && /tmp/busybox sync && /tmp/busybox reboot -f &'" >nul 2>&1
call "%NX_MODULES_DIR%\common\console.bat" SUCCESS "Команда перезагрузки отправлена. Устройство перезагружается."
exit /b 0

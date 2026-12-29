@echo off
rem Запуск TFTP-сервера для загрузки recovery initramfs.
chcp 866 >nul

if not defined NX_ROOT_DIR for %%I in ("%~dp0..\..") do set "NX_ROOT_DIR=%%~fI"
call "%NX_ROOT_DIR%\modules\common\init.bat" admin
if errorlevel 1 exit /b 1

call "%NX_MODULES_DIR%\common\validation.bat" require-nonempty "%CFG_TFTPD_BAT%" "tftpd64.bat"
if errorlevel 1 exit /b 1
call "%NX_MODULES_DIR%\common\validation.bat" require-nonempty "%CFG_TFTPD_EXE%" "tftpd64.exe"
if errorlevel 1 exit /b 1
call "%NX_MODULES_DIR%\common\validation.bat" require-nonempty "%CFG_DATA_DIR%\%CFG_INITRAMFS_FILE%" "initramfs recovery"
if errorlevel 1 exit /b 1

call "%NX_MODULES_DIR%\common\console.bat" STEP "Подготовка и запуск tftpd64..."
taskkill /f /im tftpd64.exe >nul 2>&1
taskkill /f /im tftpd32.exe >nul 2>&1
pushd "%CFG_RESOURCES_DIR%"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Не удалось перейти в каталог ресурсов: %CFG_RESOURCES_DIR%"
    exit /b 1
)
start /w "" "%CFG_TFTPD_BAT%"
start /b "" "%CFG_TFTPD_EXE%"
set "NX_TFTPD_STARTED=1"
popd

call "%NX_MODULES_DIR%\common\console.bat" SUCCESS "tftpd64 запущен из %CFG_RESOURCES_DIR%. Ожидание recovery initramfs."
exit /b 0

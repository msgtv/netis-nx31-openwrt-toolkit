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
    echo [ERROR] Не найден console.bat рядом с start_tftpd.bat.
    exit /b 1
)
call "%BASE_DIR%console.bat"
call "%ROOT_DIR%\config.bat"
if errorlevel 1 exit /b 1

if not exist "%CFG_TFTPD_BAT%" (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Не найден %CFG_TFTPD_BAT%"
    exit /b 1
)
if not exist "%CFG_TFTPD_EXE%" (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Не найден %CFG_TFTPD_EXE%"
    exit /b 1
)

call "%BASE_DIR%console.bat" STEP "[STEP] Подготовка и запуск tftpd64..."
pushd "%BASE_DIR%"
taskkill /f /t /im tftpd* >nul 2>&1
start /w "" "%CFG_TFTPD_BAT%"
start /b "" "%CFG_TFTPD_EXE%"
popd

call "%BASE_DIR%console.bat" SUCCESS "[SUCCESS] tftpd64 запущен в фоне. Ожидающий загрузки initramfs будет обслужен."
endlocal
exit /b 0

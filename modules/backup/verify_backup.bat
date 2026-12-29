@echo off
rem Проверка последней или указанной резервной копии.
chcp 866 >nul

if not defined NX_ROOT_DIR for %%I in ("%~dp0..\..") do set "NX_ROOT_DIR=%%~fI"
call "%NX_ROOT_DIR%\modules\common\init.bat"
if errorlevel 1 exit /b 1

set "BAK_TARGET=%~1"
set "NX_VERIFIED_BACKUP_DIR="
if /i "%BAK_TARGET%"=="latest" set "BAK_TARGET="

if not defined BAK_TARGET (
    set "BAK_OUT=%NX_TEMP_DIR%\bak_latest_%RANDOM%_%RANDOM%.txt"
    if exist "%BAK_OUT%" del /f /q "%BAK_OUT%" >nul 2>&1
    powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_ROOT_DIR%\modules\backup\backup_archive.ps1" -Action latest > "%BAK_OUT%" 2> "%BAK_OUT%.err"
    set "BAK_LATEST_RC=%ERRORLEVEL%"
    chcp 866 >nul
    if not "%BAK_LATEST_RC%"=="0" (
        if exist "%BAK_OUT%.err" type "%BAK_OUT%.err"
        if exist "%BAK_OUT%" del /f /q "%BAK_OUT%" >nul 2>&1
        if exist "%BAK_OUT%.err" del /f /q "%BAK_OUT%.err" >nul 2>&1
        call "%NX_MODULES_DIR%\common\console.bat" ERROR "Проверенная резервная копия не найдена."
        exit /b 1
    )
    for /f "usebackq delims=" %%D in ("%BAK_OUT%") do set "BAK_TARGET=%%D"
    if exist "%BAK_OUT%" del /f /q "%BAK_OUT%" >nul 2>&1
    if exist "%BAK_OUT%.err" del /f /q "%BAK_OUT%.err" >nul 2>&1
)

if not defined BAK_TARGET (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Проверенная резервная копия не найдена."
    exit /b 1
)
if not exist "%BAK_TARGET%\" (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Каталог резервной копии не найден: %BAK_TARGET%"
    exit /b 1
)

powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_ROOT_DIR%\modules\backup\backup_archive.ps1" -Action verify -Dir "%BAK_TARGET%"
set "BAK_VERIFY_RC=%ERRORLEVEL%"
chcp 866 >nul
if not "%BAK_VERIFY_RC%"=="0" (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Резервная копия не прошла проверку: %BAK_TARGET%"
    exit /b 1
)
set "NX_VERIFIED_BACKUP_DIR=%BAK_TARGET%"
call "%NX_MODULES_DIR%\common\console.bat" SUCCESS "Резервная копия проверена: %BAK_TARGET%"
exit /b 0

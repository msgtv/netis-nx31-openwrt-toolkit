@echo off
rem Единая инициализация: пути, права, консоль, конфигурация и журнал.
chcp 866 >nul

if defined NX_INIT_DONE exit /b 0
if not defined NX_ROOT_DIR (
    echo [ERROR] Не задан корень проекта NX_ROOT_DIR.
    exit /b 1
)

for %%I in ("%NX_ROOT_DIR%") do set "NX_ROOT_DIR=%%~fI"
set "NX_MODULES_DIR=%NX_ROOT_DIR%\modules"
set "NX_RESOURCES_DIR=%NX_ROOT_DIR%\resources"
set "NX_BACKUP_DIR=%NX_ROOT_DIR%\backups"
set "NX_LOG_DIR=%NX_ROOT_DIR%\logs"
set "NX_TEMP_DIR=%NX_ROOT_DIR%\temp"
set "NX_DOCS_DIR=%NX_ROOT_DIR%\docs"

if not exist "%NX_ROOT_DIR%\config.bat" (
    echo [ERROR] Не найден config.bat в корне проекта.
    exit /b 1
)
if not exist "%NX_MODULES_DIR%\common\console.bat" (
    echo [ERROR] Не найден modules\common\console.bat.
    exit /b 1
)
if not exist "%NX_MODULES_DIR%\common\config_tools.ps1" (
    echo [ERROR] Не найден modules\common\config_tools.ps1.
    exit /b 1
)

for %%D in ("%NX_BACKUP_DIR%" "%NX_LOG_DIR%" "%NX_LOG_DIR%\sessions" "%NX_TEMP_DIR%") do (
    if not exist "%%~D" mkdir "%%~D" >nul 2>&1
    if not exist "%%~D" (
        echo [ERROR] Не удалось создать каталог: %%~D
        exit /b 1
    )
)

call "%NX_MODULES_DIR%\common\console.bat"
if errorlevel 1 exit /b 1

if /i "%~1"=="admin" (
    net session >nul 2>&1
    if errorlevel 1 (
        call "%NX_MODULES_DIR%\common\console.bat" ERROR "Для этой операции нужны права администратора."
        exit /b 1
    )
)

call "%NX_ROOT_DIR%\config\defaults.bat"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Ошибка загрузки config\defaults.bat."
    exit /b 1
)
call "%NX_ROOT_DIR%\config.bat"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Ошибка загрузки config.bat."
    exit /b 1
)
call "%NX_ROOT_DIR%\config\config.internal.bat"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Ошибка загрузки config\config.internal.bat."
    exit /b 1
)
chcp 866 >nul

set "NX_CLEANUP_FILE=%NX_TEMP_DIR%\cleanup_%RANDOM%_%RANDOM%.txt"
type nul > "%NX_CLEANUP_FILE%" >nul 2>&1

call "%NX_MODULES_DIR%\common\logging.bat" init
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Не удалось инициализировать журнал."
    exit /b 1
)

call "%NX_MODULES_DIR%\common\validation.bat" validate-config
if errorlevel 1 exit /b 1

for %%F in (
    "%CFG_SSH%"
    "%CFG_SCP%"
    "%CFG_SSHPASS%"
    "%CFG_SSH_KEYSCAN%"
    "%NX_MODULES_DIR%\common\secrets.ps1"
    "%NX_MODULES_DIR%\common\secrets_lib.ps1"
    "%NX_MODULES_DIR%\common\net.ps1"
) do (
    call "%NX_MODULES_DIR%\common\validation.bat" require-file "%%~F" "core"
    if errorlevel 1 exit /b 1
)

set "NX_INIT_DONE=1"
exit /b 0

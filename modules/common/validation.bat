@echo off
rem Общие проверки переменных, файлов и конфигурации.
setlocal EnableExtensions DisableDelayedExpansion

if /i "%~1"=="require-file" goto :require_file
if /i "%~1"=="require-nonempty" goto :require_nonempty
if /i "%~1"=="require-var" goto :require_var
if /i "%~1"=="is-01" goto :is_01
if /i "%~1"=="validate-config" goto :validate_config
exit /b 0

:require_file
if exist "%~2" exit /b 0
set "V_MSG=Не найден обязательный файл: %~2"
call :report_error "%V_MSG%"
exit /b 1

:require_nonempty
if not exist "%~2" (
    set "V_MSG=Не найден обязательный файл: %~2"
    call :report_error "%V_MSG%"
    exit /b 1
)
for %%F in ("%~2") do if %%~zF LEQ 0 (
    set "V_MSG=Обязательный файл пуст: %~2"
    call :report_error "%V_MSG%"
    exit /b 1
)
exit /b 0

:require_var
if defined %~2 exit /b 0
set "V_MSG=Не задана обязательная настройка: %~2"
call :report_error "%V_MSG%"
exit /b 1

:is_01
call set "V_VALUE=%%%~2%%"
if "%V_VALUE%"=="0" exit /b 0
if "%V_VALUE%"=="1" exit /b 0
set "V_MSG=Параметр %~2 должен быть 0 или 1."
call :report_error "%V_MSG%"
exit /b 1

:validate_config
powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_MODULES_DIR%\common\config_tools.ps1" -Action validate
set "V_RC=%ERRORLEVEL%"
chcp 866 >nul
if not "%V_RC%"=="0" (
    if not defined NX_SESSION_LOG call "%~dp0logging.bat" write ERROR "Проверка конфигурации не пройдена."
    exit /b %V_RC%
)
exit /b 0

:report_error
if defined NX_CONSOLE_READY (
    call "%~dp0console.bat" ERROR "%~1"
) else (
    echo [ERROR] %~1
)
exit /b 0

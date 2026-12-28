@echo off
rem Manage the DPAPI-encrypted admin password passed between scripts.

set "BASE_DIR=%~dp0"
chcp 866 >nul

if not exist "%BASE_DIR%console.bat" goto :no_console
call "%BASE_DIR%console.bat"

if /i "%~1"=="ensure" goto :ensure
if /i "%~1"=="clear" goto :clear
call "%BASE_DIR%console.bat" ERROR "[ERROR] secret.bat: unknown action '%~1'."
goto :fail

:ensure
if defined NETIS_SECRET_FILE if exist "%NETIS_SECRET_FILE%" goto :ok
set "NETIS_SECRET_FILE=%TEMP%\netis_nx31_%RANDOM%_%RANDOM%.dpapi"
if exist "%NETIS_SECRET_FILE%" del /f /q "%NETIS_SECRET_FILE%" >nul 2>&1
powershell -NoProfile -ExecutionPolicy Bypass -File "%BASE_DIR%credentials.ps1" -Mode prompt -File "%NETIS_SECRET_FILE%"
if errorlevel 1 (
    set "NETIS_SECRET_FILE="
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Не удалось получить пароль администратора роутера."
    goto :fail
)
if not exist "%NETIS_SECRET_FILE%" (
    set "NETIS_SECRET_FILE="
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Защищённый файл пароля не был создан."
    goto :fail
)
call "%BASE_DIR%console.bat" SUCCESS "[SUCCESS] Пароль администратора принят и сохранён в защищённом виде."
goto :ok

:clear
if defined NETIS_SECRET_FILE if exist "%NETIS_SECRET_FILE%" del /f /q "%NETIS_SECRET_FILE%" >nul 2>&1
set "NETIS_SECRET_FILE="
goto :ok

:no_console
echo [ERROR] Не найден console.bat рядом с secret.bat.
goto :fail

:ok
chcp 866 >nul
exit /b 0

:fail
chcp 866 >nul
exit /b 1

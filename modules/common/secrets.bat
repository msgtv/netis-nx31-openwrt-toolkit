@echo off
rem DPAPI-секреты: администратор stock, Wi-Fi, подписка и root OpenWrt.
rem Файл намеренно меняет переменные окружения вызывающего процесса.

set "NX_SECRETS_PS=%~dp0secrets.ps1"
if /i "%~1"=="ensure" goto :ensure
if /i "%~1"=="clear" goto :clear
if /i "%~1"=="clear-all" goto :clear_all
if /i "%~1"=="decrypt" goto :decrypt
echo [ERROR] secrets.bat: неизвестное действие "%~1".
exit /b 1

:ensure
set "KIND=%~2"
call :map_kind "%KIND%"
if not defined S_VAR (
    echo [ERROR] secrets.bat: неизвестный тип секрета "%KIND%".
    exit /b 1
)
call set "S_CUR=%%%S_VAR%%%"
if defined S_CUR if exist "%S_CUR%" exit /b 0

set "S_PATH=%TEMP%\netis_nx31_%KIND%_%RANDOM%_%RANDOM%.dpapi"
if exist "%S_PATH%" del /f /q "%S_PATH%" >nul 2>&1
powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_SECRETS_PS%" -Mode prompt -Kind "%KIND%" -File "%S_PATH%"
set "S_RC=%ERRORLEVEL%"
chcp 866 >nul
if not "%S_RC%"=="0" (
    if exist "%S_PATH%" del /f /q "%S_PATH%" >nul 2>&1
    if defined NX_CONSOLE_READY call "%~dp0console.bat" ERROR "Не удалось получить секрет (%KIND%)."
    exit /b 1
)
if not exist "%S_PATH%" (
    if defined NX_CONSOLE_READY call "%~dp0console.bat" ERROR "Защищённый файл секрета не создан (%KIND%)."
    exit /b 1
)
call set "%S_VAR%=%S_PATH%"
exit /b 0

:clear
set "KIND=%~2"
call :map_kind "%KIND%"
if not defined S_VAR exit /b 0
call :clear_var %S_VAR%
exit /b 0

:clear_all
for %%V in (NETIS_SECRET_FILE NETIS_WIFI_SECRET_FILE NETIS_ROOT_SECRET_FILE NETIS_SUB_SECRET_FILE NETIS_POSTFLASH_SECRET_FILE) do call :clear_var %%V
exit /b 0

:decrypt
set "KIND=%~2"
set "OUT_FILE=%~3"
call :map_kind "%KIND%"
if not defined S_VAR (
    echo [ERROR] secrets.bat: неизвестный тип секрета "%KIND%".
    exit /b 1
)
call set "S_FILE=%%%S_VAR%%%"
if not defined S_FILE (
    echo [ERROR] secrets.bat: секрет "%KIND%" не запрошен.
    exit /b 1
)
if not exist "%S_FILE%" (
    echo [ERROR] secrets.bat: защищённый файл секрета "%KIND%" не найден.
    exit /b 1
)
if not defined OUT_FILE (
    echo [ERROR] secrets.bat: не указан выходной файл.
    exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_SECRETS_PS%" -Mode decrypt -File "%S_FILE%" -OutFile "%OUT_FILE%"
set "S_RC=%ERRORLEVEL%"
chcp 866 >nul
exit /b %S_RC%

:map_kind
set "S_VAR="
if /i "%~1"=="admin" set "S_VAR=NETIS_SECRET_FILE"
if /i "%~1"=="wifi" set "S_VAR=NETIS_WIFI_SECRET_FILE"
if /i "%~1"=="root-new" set "S_VAR=NETIS_ROOT_SECRET_FILE"
if /i "%~1"=="root-login" set "S_VAR=NETIS_ROOT_SECRET_FILE"
if /i "%~1"=="url" set "S_VAR=NETIS_SUB_SECRET_FILE"
exit /b 0

:clear_var
call set "C_FILE=%%%~1%%"
if defined C_FILE if exist "%C_FILE%" del /f /q "%C_FILE%" >nul 2>&1
set "%~1="
exit /b 0

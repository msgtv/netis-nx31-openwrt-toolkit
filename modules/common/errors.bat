@echo off
chcp 866 >nul
rem Коды ошибок, сообщения и единая очистка временных ресурсов.

if /i "%~1"=="fail" goto :fail
if /i "%~1"=="add-temp" goto :add_temp
if /i "%~1"=="cleanup" goto :cleanup
exit /b 0

:fail
set "E_CODE=%~2"
if not defined E_CODE set "E_CODE=1"
set "E_MSG=%~3"
if not defined E_MSG set "E_MSG=Операция завершилась ошибкой."
set "NX_LAST_ERROR=%E_MSG%"
if defined NX_CONSOLE_READY (
    call "%~dp0console.bat" ERROR "%E_MSG%"
) else (
    echo [ERROR] %E_MSG%
)
exit /b %E_CODE%

:add_temp
set "T_PATH=%~2"
if not defined T_PATH exit /b 0
if not defined NX_CLEANUP_FILE if defined NX_TEMP_DIR set "NX_CLEANUP_FILE=%NX_TEMP_DIR%\cleanup_%RANDOM%_%RANDOM%.txt"
if not defined NX_CLEANUP_FILE exit /b 0
if not exist "%NX_CLEANUP_FILE%" type nul > "%NX_CLEANUP_FILE%" >nul 2>&1
setlocal EnableDelayedExpansion
>>"!NX_CLEANUP_FILE!" echo(!T_PATH!
endlocal
exit /b 0

:cleanup
call "%~dp0secrets.bat" clear-all >nul 2>&1
if /i "%NX_TFTPD_STARTED%"=="1" (
    taskkill /f /im tftpd64.exe >nul 2>&1
    taskkill /f /im tftpd32.exe >nul 2>&1
)
set "NX_TFTPD_STARTED="
if defined NX_CLEANUP_FILE if exist "%NX_CLEANUP_FILE%" (
    for /f "usebackq delims=" %%F in ("%NX_CLEANUP_FILE%") do (
        if exist "%%~F" del /f /q "%%~F" >nul 2>&1
    )
    del /f /q "%NX_CLEANUP_FILE%" >nul 2>&1
)
set "NX_CLEANUP_FILE="
exit /b 0

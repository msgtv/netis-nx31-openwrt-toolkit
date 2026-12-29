@echo off
chcp 866 >nul
rem Единый журнал toolkit и сессии. Секреты сюда передавать нельзя.

if /i "%~1"=="init" goto :init
if /i "%~1"=="write" goto :write
exit /b 0

:init
if defined NX_SESSION_LOG exit /b 0
if not defined NX_LOG_DIR set "NX_LOG_DIR=%~dp0..\..\logs"
if not exist "%NX_LOG_DIR%" mkdir "%NX_LOG_DIR%" >nul 2>&1
if not exist "%NX_LOG_DIR%\sessions" mkdir "%NX_LOG_DIR%\sessions" >nul 2>&1

set "NX_LOG_DATE="
set "NX_RUN_FILE_TIME="
set "NX_RUN_DISPLAY_TIME="
for /f "tokens=1,2,3" %%A in ('powershell -NoProfile -ExecutionPolicy Bypass -Command "$d=Get-Date; [Console]::Out.WriteLine($d.ToString('yyyy-MM-dd')+' '+$d.ToString('HH-mm-ss')+' '+$d.ToString('HH:mm:ss'))" 2^>nul') do (
    set "NX_LOG_DATE=%%A"
    set "NX_RUN_FILE_TIME=%%B"
    set "NX_RUN_DISPLAY_TIME=%%C"
)
if not defined NX_LOG_DATE set "NX_LOG_DATE=unknown-date"
if not defined NX_RUN_FILE_TIME set "NX_RUN_FILE_TIME=unknown-time"
if not defined NX_RUN_DISPLAY_TIME set "NX_RUN_DISPLAY_TIME=%time%"

set "NX_TOOLKIT_LOG=%NX_LOG_DIR%\toolkit_%NX_LOG_DATE%.log"
set "NX_SESSION_LOG=%NX_LOG_DIR%\sessions\session_%NX_LOG_DATE%_%NX_RUN_FILE_TIME%.log"
if exist "%NX_SESSION_LOG%" set "NX_SESSION_LOG=%NX_LOG_DIR%\sessions\session_%NX_LOG_DATE%_%NX_RUN_FILE_TIME%_%RANDOM%.log"
if not defined NX_RUN_START set "NX_RUN_START=%NX_RUN_DISPLAY_TIME%"

>>"%NX_SESSION_LOG%" echo ===== SESSION START %NX_LOG_DATE% %NX_RUN_DISPLAY_TIME% =====
>>"%NX_TOOLKIT_LOG%" echo ===== SESSION START %NX_LOG_DATE% %NX_RUN_DISPLAY_TIME% =====
exit /b 0

:write
if not defined NX_SESSION_LOG exit /b 0
setlocal EnableExtensions DisableDelayedExpansion
set "L_LEVEL=%~2"
if not defined L_LEVEL set "L_LEVEL=INFO"
set "L_MSG=%~3"
if not defined L_MSG set "L_MSG="
setlocal EnableDelayedExpansion
set "L_TS=!date! !time!"
>>"!NX_SESSION_LOG!" echo(!L_TS! [!L_LEVEL!] !L_MSG!
if defined NX_TOOLKIT_LOG >>"!NX_TOOLKIT_LOG!" echo(!L_TS! [session !NX_RUN_FILE_TIME!] [!L_LEVEL!] !L_MSG!
endlocal
endlocal
exit /b 0

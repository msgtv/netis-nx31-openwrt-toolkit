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
    echo [ERROR] Не найден console.bat рядом с test_http.bat.
    exit /b 1
)
call "%BASE_DIR%console.bat"
call "%ROOT_DIR%\config.bat"
if errorlevel 1 exit /b 1

set "URL=%CFG_HTTP_URL%"
if defined CFG_POSTFLASH_HTTP_URL set "URL=%CFG_POSTFLASH_HTTP_URL%"
call "%BASE_DIR%console.bat" STEP "[STEP] Ожидание доступности %URL%..."
set /a WAIT_COUNT=0

:loop
where curl >nul 2>&1
if not errorlevel 1 (
    curl -s -o nul --fail --connect-timeout %CFG_HTTP_CONNECT_TIMEOUT% "%URL%"
    if not errorlevel 1 goto :available
) else (
    powershell -NoProfile -ExecutionPolicy Bypass -Command "try { $null = Invoke-WebRequest -Uri '%URL%' -TimeoutSec %CFG_HTTP_CONNECT_TIMEOUT% -Method Head -UseBasicParsing; exit 0 } catch { exit 1 }" >nul 2>&1
    if not errorlevel 1 goto :available
)

set /a WAIT_COUNT+=1
if %WAIT_COUNT% GEQ %CFG_SSH_WAIT_RETRIES% goto :timeout
timeout /t %CFG_POLL_INTERVAL% /nobreak >nul
goto :loop

:available
call "%BASE_DIR%console.bat" SUCCESS "[SUCCESS] %URL% стал доступен!"
start "" "%URL%"
endlocal
exit /b 0

:timeout
call "%BASE_DIR%console.bat" ERROR "[ERROR] %URL% не стал доступен за отведённое число попыток."
endlocal
exit /b 1

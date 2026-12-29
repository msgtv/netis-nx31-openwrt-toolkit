@echo off
rem Проверка HTTP/LuCI. Аргументы: [URL] [quick] [noopen].
chcp 866 >nul

if not defined NX_ROOT_DIR for %%I in ("%~dp0..\..") do set "NX_ROOT_DIR=%%~fI"
call "%NX_ROOT_DIR%\modules\common\init.bat"
if errorlevel 1 exit /b 1

set "TEST_URL=%~1"
if not defined TEST_URL set "TEST_URL=%CFG_HTTP_URL%"
set "TEST_MODE=%~2"
set "TEST_OPEN=%~3"
if /i "%TEST_MODE%"=="quick" (
    set "TEST_ATTEMPTS=%CFG_MAX_RETRIES%"
) else (
    set "TEST_ATTEMPTS=%CFG_SSH_WAIT_RETRIES%"
)

call "%NX_MODULES_DIR%\common\console.bat" STEP "Ожидание доступности %TEST_URL%..."
set /a WAIT_COUNT=0
:loop
where curl >nul 2>&1
if not errorlevel 1 (
    curl -s -o nul --fail --connect-timeout %CFG_HTTP_CONNECT_TIMEOUT% "%TEST_URL%"
    if not errorlevel 1 goto :available
) else (
    powershell -NoProfile -ExecutionPolicy Bypass -Command "try { $null = Invoke-WebRequest -Uri '%TEST_URL%' -TimeoutSec %CFG_HTTP_CONNECT_TIMEOUT% -Method Head -UseBasicParsing; exit 0 } catch { exit 1 }" >nul 2>&1
    if not errorlevel 1 goto :available
)
chcp 866 >nul
set /a WAIT_COUNT+=1
if %WAIT_COUNT% GEQ %TEST_ATTEMPTS% goto :timeout
timeout /t %CFG_POLL_INTERVAL% /nobreak >nul
goto :loop

:available
call "%NX_MODULES_DIR%\common\console.bat" SUCCESS "%TEST_URL% доступен."
if /i not "%TEST_OPEN%"=="noopen" start "" "%TEST_URL%"
exit /b 0

:timeout
call "%NX_MODULES_DIR%\common\console.bat" ERROR "%TEST_URL% не стал доступен за отведённое число попыток."
exit /b 1

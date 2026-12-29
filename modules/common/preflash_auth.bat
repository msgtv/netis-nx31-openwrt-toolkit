@echo off
rem Подготовка stock-подключения для этапов прошивки.
chcp 866 >nul

if not defined NX_ROOT_DIR for %%I in ("%~dp0..\..") do set "NX_ROOT_DIR=%%~fI"
call "%NX_ROOT_DIR%\modules\common\init.bat" admin
if errorlevel 1 exit /b 1

if not defined NET_ROUTER_IP (
    call "%NX_MODULES_DIR%\common\network_detection.bat"
    if errorlevel 1 exit /b 1
)
if not defined NX_AUTH_HOST (
    call "%NX_MODULES_DIR%\common\router_auth.bat" stock "%NET_ROUTER_IP%"
    if errorlevel 1 exit /b 1
)
call "%NX_MODULES_DIR%\common\remote_ops.bat" wait-auth "%CFG_MAX_RETRIES%" 0
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "SSH stock-роутера недоступен для этапа прошивки."
    exit /b 1
)
exit /b 0

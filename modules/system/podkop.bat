@echo off
rem Установка и настройка Podkop в OpenWrt.
chcp 866 >nul

if not defined NX_ROOT_DIR for %%I in ("%~dp0..\..") do set "NX_ROOT_DIR=%%~fI"
call "%NX_ROOT_DIR%\modules\common\init.bat" admin
if errorlevel 1 exit /b 1

call "%NX_MODULES_DIR%\common\console.bat" STEP "Определение текущего подключения к OpenWrt..."
call "%NX_MODULES_DIR%\common\network_detection.bat"
if errorlevel 1 goto :fail
call "%NX_MODULES_DIR%\common\openwrt_auth.bat" "%NET_ROUTER_IP%"
if errorlevel 1 goto :fail

call "%NX_MODULES_DIR%\common\secrets.bat" ensure url
if errorlevel 1 goto :fail

powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_MODULES_DIR%\system\openwrt_actions.ps1" -Action podkop
set "NX_PODKOP_RC=%ERRORLEVEL%"
chcp 866 >nul
if not "%NX_PODKOP_RC%"=="0" (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Установка и настройка Podkop завершились ошибкой (код %NX_PODKOP_RC%)."
    goto :fail
)
call "%NX_MODULES_DIR%\common\console.bat" SUCCESS "Podkop установлен, настроен и проверен."
exit /b 0

:fail
call "%NX_MODULES_DIR%\common\logging.bat" write ERROR "podkop завершён с ошибкой."
exit /b 1

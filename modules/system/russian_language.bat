@echo off
rem Установка русской локализации LuCI в OpenWrt.
chcp 866 >nul

if not defined NX_ROOT_DIR for %%I in ("%~dp0..\..") do set "NX_ROOT_DIR=%%~fI"
call "%NX_ROOT_DIR%\modules\common\init.bat" admin
if errorlevel 1 exit /b 1

call "%NX_MODULES_DIR%\common\console.bat" STEP "Определение текущего подключения к OpenWrt..."
call "%NX_MODULES_DIR%\common\network_detection.bat"
if errorlevel 1 goto :fail
call "%NX_MODULES_DIR%\common\openwrt_auth.bat" "%NET_ROUTER_IP%"
if errorlevel 1 goto :fail

powershell -NoProfile -ExecutionPolicy Bypass -File "%NX_MODULES_DIR%\system\openwrt_actions.ps1" -Action russian
set "NX_RU_RC=%ERRORLEVEL%"
chcp 866 >nul
if not "%NX_RU_RC%"=="0" (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Русификация OpenWrt завершилась ошибкой (код %NX_RU_RC%)."
    goto :fail
)
call "%NX_MODULES_DIR%\common\console.bat" SUCCESS "Русификация LuCI установлена и проверена."
exit /b 0

:fail
call "%NX_MODULES_DIR%\common\logging.bat" write ERROR "russian_language завершён с ошибкой."
exit /b 1

@echo off
rem Диагностика сетевого подключения и обнаружение роутера.
chcp 866 >nul

if not defined NX_ROOT_DIR for %%I in ("%~dp0..\..") do set "NX_ROOT_DIR=%%~fI"
call "%NX_ROOT_DIR%\modules\common\init.bat" admin
if errorlevel 1 exit /b 1

call "%NX_MODULES_DIR%\common\network_detection.bat"
if errorlevel 1 exit /b 1
call "%NX_MODULES_DIR%\common\console.bat" SUCCESS "Сетевое подключение обнаружено. Роутер: %NET_ROUTER_IP%."
exit /b 0

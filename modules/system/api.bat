@echo off
rem Обёртка Reverse API Netis NX31.
chcp 866 >nul

if not defined NX_ROOT_DIR for %%I in ("%~dp0..\..") do set "NX_ROOT_DIR=%%~fI"
call "%NX_ROOT_DIR%\modules\common\init.bat"
if errorlevel 1 exit /b 1

set "API_ACTION=%~1"
if not defined API_ACTION set "API_ACTION=availability"
if /i "%API_ACTION%"=="availability" goto :availability
if /i "%API_ACTION%"=="check" goto :check
if /i "%API_ACTION%"=="quick-setup" goto :quick_setup
if /i "%API_ACTION%"=="set-lan" goto :set_lan
call "%NX_MODULES_DIR%\common\errors.bat" fail 1 "api.bat: неизвестное действие %API_ACTION%."
exit /b 1

:availability
if /i not "%CFG_API_READY%"=="1" goto :not_ready
if not exist "%CFG_API_MODULE%" goto :not_ready
exit /b 0

:not_ready
call "%NX_MODULES_DIR%\common\console.bat" WARNING "Reverse API отключён в config.bat (CFG_API_READY=0) или модуль не найден."
exit /b 3

:check
call :availability
if errorlevel 1 exit /b 3
powershell -NoProfile -ExecutionPolicy Bypass -File "%CFG_API_MODULE%" -Action Check
set "API_RC=%ERRORLEVEL%"
chcp 866 >nul
call "%NX_MODULES_DIR%\common\logging.bat" write INFO "Reverse API Check: код %API_RC%."
exit /b %API_RC%

:quick_setup
call :availability
if errorlevel 1 exit /b 3
powershell -NoProfile -ExecutionPolicy Bypass -File "%CFG_API_MODULE%" -Action QuickSetup
set "API_RC=%ERRORLEVEL%"
chcp 866 >nul
call "%NX_MODULES_DIR%\common\logging.bat" write INFO "Reverse API QuickSetup: код %API_RC%."
exit /b %API_RC%

:set_lan
call :availability
if errorlevel 1 exit /b 3
powershell -NoProfile -ExecutionPolicy Bypass -File "%CFG_API_MODULE%" -Action SetLan
set "API_RC=%ERRORLEVEL%"
chcp 866 >nul
call "%NX_MODULES_DIR%\common\logging.bat" write INFO "Reverse API SetLan: код %API_RC%."
exit /b %API_RC%

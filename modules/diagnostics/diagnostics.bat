@echo off
rem Подменю диагностики и проверки подключения.
chcp 866 >nul

if not defined NX_ROOT_DIR for %%I in ("%~dp0..\..") do set "NX_ROOT_DIR=%%~fI"
call "%NX_ROOT_DIR%\modules\common\init.bat" admin
if errorlevel 1 exit /b 1

:menu
call "%NX_MODULES_DIR%\common\console.bat" SECTION "Диагностика и проверка подключения"
echo   [1] Обнаружение сети и роутера
echo   [2] Доступность SSH-сервера
echo   [3] Доступность HTTP/LuCI
echo   [4] Проверка Reverse API
echo   [5] Полная сводка
echo   [0] Назад
echo.
set "DG_CHOICE="
set /p "DG_CHOICE=Выберите действие: "
if defined DG_CHOICE for /f "tokens=1" %%A in ("%DG_CHOICE%") do set "DG_CHOICE=%%A"
if "%DG_CHOICE%"=="1" goto :diag_network
if "%DG_CHOICE%"=="2" goto :diag_ssh
if "%DG_CHOICE%"=="3" goto :diag_http
if "%DG_CHOICE%"=="4" goto :diag_api
if "%DG_CHOICE%"=="5" goto :diag_all
if "%DG_CHOICE%"=="0" exit /b 0
call "%NX_MODULES_DIR%\common\console.bat" WARNING "Введите 0, 1, 2, 3, 4 или 5."
goto :menu

:diag_network
call "%NX_ROOT_DIR%\modules\diagnostics\test_network.bat"
set "DG_RC=%ERRORLEVEL%"
if not "%DG_RC%"=="0" call "%NX_MODULES_DIR%\common\console.bat" ERROR "Проверка сети завершилась с кодом %DG_RC%."
pause
goto :menu

:diag_ssh
call "%NX_ROOT_DIR%\modules\diagnostics\test_ssh.bat"
set "DG_RC=%ERRORLEVEL%"
if not "%DG_RC%"=="0" call "%NX_MODULES_DIR%\common\console.bat" ERROR "Проверка SSH завершилась с кодом %DG_RC%."
pause
goto :menu

:diag_http
call "%NX_MODULES_DIR%\common\network_detection.bat"
if errorlevel 1 goto :diag_http_failed
call "%NX_ROOT_DIR%\modules\diagnostics\test_http.bat" "http://%NET_ROUTER_IP%" quick noopen
set "DG_RC=%ERRORLEVEL%"
if not "%DG_RC%"=="0" call "%NX_MODULES_DIR%\common\console.bat" ERROR "Проверка HTTP завершилась с кодом %DG_RC%."
pause
goto :menu
:diag_http_failed
call "%NX_MODULES_DIR%\common\console.bat" ERROR "Не удалось определить адрес роутера для проверки HTTP."
pause
goto :menu

:diag_api
call "%NX_MODULES_DIR%\system\api.bat" availability
if errorlevel 1 (
    pause
    goto :menu
)
call "%NX_MODULES_DIR%\common\secrets.bat" ensure admin
if errorlevel 1 goto :diag_api_done
call "%NX_MODULES_DIR%\common\secrets.bat" ensure wifi
if errorlevel 1 goto :diag_api_done
call "%NX_MODULES_DIR%\system\api.bat" check
set "DG_RC=%ERRORLEVEL%"
if not "%DG_RC%"=="0" call "%NX_MODULES_DIR%\common\console.bat" ERROR "Проверка Reverse API завершилась с кодом %DG_RC%."
:diag_api_done
call "%NX_MODULES_DIR%\common\secrets.bat" clear-all
pause
goto :menu

:diag_all
call "%NX_ROOT_DIR%\modules\diagnostics\test_network.bat"
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" ERROR "Сводная диагностика остановлена: сеть/роутер не обнаружены."
    pause
    goto :menu
)
call "%NX_ROOT_DIR%\modules\diagnostics\test_ssh.bat" "%NET_ROUTER_IP%"
call "%NX_ROOT_DIR%\modules\diagnostics\test_http.bat" "http://%NET_ROUTER_IP%" quick noopen
call "%NX_MODULES_DIR%\system\api.bat" availability
if errorlevel 1 (
    call "%NX_MODULES_DIR%\common\console.bat" INFO "Reverse API отключён или недоступен."
) else (
    call "%NX_MODULES_DIR%\common\console.bat" SUCCESS "Reverse API включён и модуль присутствует."
)
pause
goto :menu

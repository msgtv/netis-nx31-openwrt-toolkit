@echo off
chcp 866 >nul
setlocal EnableExtensions DisableDelayedExpansion

net session >nul 2>&1
if %errorlevel% neq 0 (
    echo Этот скрипт требует прав администратора.
    echo Попытка перезапуска с повышением прав...
    powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process '%~f0' -Verb RunAs"
    exit /b
)

cd /d "%~dp0"
set "ROOT_DIR=%~dp0"
set "BASE_DIR=%ROOT_DIR%src\"
if not exist "%ROOT_DIR%config.bat" (
    echo [ERROR] Не найден config.bat в корне набора.
    pause
    exit /b 1
)
if not exist "%BASE_DIR%console.bat" (
    echo [ERROR] Не найден console.bat в папке src.
    pause
    exit /b 1
)
call "%BASE_DIR%console.bat"
call "%ROOT_DIR%config.bat"
if errorlevel 1 (
    echo [ERROR] Ошибка загрузки config.bat.
    pause
    exit /b 1
)
set "NX_RUN_START=%time%"
call "%BASE_DIR%console.bat" BANNER

if not exist "%CFG_SSH%" (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] OpenSSH не найден: %CFG_SSH%"
    pause
    exit /b 1
)
if not exist "%CFG_SSHPASS%" (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] sshpass.exe не найден: %CFG_SSHPASS%"
    pause
    exit /b 1
)

if not exist "%BASE_DIR%openwrt_postflash_secrets.ps1" (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Не найден openwrt_postflash_secrets.ps1."
    pause
    exit /b 1
)
if not exist "%BASE_DIR%openwrt_postflash.ps1" (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Не найден openwrt_postflash.ps1."
    pause
    exit /b 1
)
if not exist "%BASE_DIR%openwrt_postflash.bat" (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Не найден openwrt_postflash.bat."
    pause
    exit /b 1
)

call "%BASE_DIR%console.bat" STEP "[STEP] Запрос пароля администратора роутера до обнаружения сети и любых попыток авторизации..."
call "%BASE_DIR%secret.bat" ensure
if errorlevel 1 (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Не удалось получить пароль администратора. Запуск остановлен."
    pause
    exit /b 1
)

:ask_auto
set "NX_AUTO_ANSWER="
set /p "NX_AUTO_ANSWER=Выполнить автоматическую первоначальную настройку роутера? [Y/N] "
if not defined NX_AUTO_ANSWER goto :ask_auto
for /f "tokens=1" %%A in ("%NX_AUTO_ANSWER%") do set "NX_AUTO_ANSWER=%%A"
if /i "%NX_AUTO_ANSWER%"=="Y" goto :auto_yes
if /i "%NX_AUTO_ANSWER%"=="Yes" goto :auto_yes
if /i "%NX_AUTO_ANSWER%"=="Д" goto :auto_yes
if /i "%NX_AUTO_ANSWER%"=="Да" goto :auto_yes
if /i "%NX_AUTO_ANSWER%"=="N" goto :auto_no
if /i "%NX_AUTO_ANSWER%"=="No" goto :auto_no
if /i "%NX_AUTO_ANSWER%"=="Н" goto :auto_no
if /i "%NX_AUTO_ANSWER%"=="Нет" goto :auto_no
call "%BASE_DIR%console.bat" WARNING "[WARNING] Некорректный ответ. Введите Y/Yes/Да или N/No/Нет."
goto :ask_auto

:auto_yes
set "NX_AUTO_SETUP=1"
call "%BASE_DIR%console.bat" INFO "[INFO] Автоматическая первоначальная настройка разрешена."
goto :auto_done
:auto_no
set "NX_AUTO_SETUP=0"
call "%BASE_DIR%console.bat" INFO "[INFO] Автоматическая первоначальная настройка отклонена. Роутер изменяться не будет; проверка существующей конфигурации продолжится."

:auto_done
call "%BASE_DIR%console.bat" STEP "[STEP] Запрос имени Wi-Fi, пароля Wi-Fi и ссылки подписки VLESS для настройки после прошивки..."
set "NETIS_POSTFLASH_SECRET_FILE=%TEMP%\netis_nx31_openwrt_%RANDOM%_%RANDOM%.dpapi"
if exist "%NETIS_POSTFLASH_SECRET_FILE%" del /f /q "%NETIS_POSTFLASH_SECRET_FILE%" >nul 2>&1
powershell -NoProfile -ExecutionPolicy Bypass -File "%BASE_DIR%openwrt_postflash_secrets.ps1" -Mode prompt -File "%NETIS_POSTFLASH_SECRET_FILE%"
if errorlevel 1 (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Не удалось получить параметры Wi-Fi и ссылку подписки. Запуск остановлен."
    if defined NETIS_POSTFLASH_SECRET_FILE if exist "%NETIS_POSTFLASH_SECRET_FILE%" del /f /q "%NETIS_POSTFLASH_SECRET_FILE%" >nul 2>&1
    set "NETIS_POSTFLASH_SECRET_FILE="
    pause
    exit /b 1
)
chcp 866 >nul
call "%BASE_DIR%console.bat" SUCCESS "[SUCCESS] Параметры postflash приняты и сохранены в защищённом виде."
call "%BASE_DIR%console.bat" INFO "[INFO] Режим набора: %CFG_WORKFLOW%"
chcp 866 >nul
call "%BASE_DIR%console.bat" SECTION "Запуск последовательности скриптов..." "OpenWRT 25.12.5 netis NX31"

set "SCRIPTS=add_ip.bat backup.bat flash_fip_bl2.bat erase_ubi_reboot.bat start_tftpd.bat sysupgrade.bat openwrt_postflash.bat"

for %%s in (%SCRIPTS%) do (
    if not exist "%BASE_DIR%%%s" (
        call "%BASE_DIR%console.bat" ERROR "[ERROR] Скрипт %%s не найден."
        goto :abort
    )
)

for %%s in (%SCRIPTS%) do (
    chcp 866 >nul
    call "%BASE_DIR%console.bat" STEP "[STEP] [%time%] Выполняется %%s ..."
    timeout /t 5 /nobreak >nul
    call "%BASE_DIR%%%s"
    if errorlevel 1 (
        call "%BASE_DIR%console.bat" ERROR "[ERROR] [%time%] Этап %%s завершился с кодом ошибки. Цепочка остановлена."
        goto :abort
    )
    call "%BASE_DIR%console.bat" SUCCESS "[SUCCESS] [%time%] %%s завершен."
    choice /c yn /n /m "Продолжить? (Y - да, N - нет): "
    if errorlevel 2 goto :abort
)

echo.
call "%BASE_DIR%console.bat" SUCCESS "[SUCCESS] Все скрипты выполнены. Запуск проверки веб-интерфейса..."
chcp 866 >nul
call "%BASE_DIR%test_http.bat"
if defined NETIS_POSTFLASH_SECRET_FILE if exist "%NETIS_POSTFLASH_SECRET_FILE%" del /f /q "%NETIS_POSTFLASH_SECRET_FILE%" >nul 2>&1
set "NETIS_POSTFLASH_SECRET_FILE="
call "%BASE_DIR%secret.bat" clear
chcp 866 >nul
call "%BASE_DIR%console.bat" RESULT OK "Все этапы выполнены" 0 "%NX_RUN_START%" "%time%"
pause
goto :end

:abort
echo.
call "%BASE_DIR%console.bat" WARNING "[WARNING] Процесс прерван или остановлен из-за ошибки."
if defined NETIS_POSTFLASH_SECRET_FILE if exist "%NETIS_POSTFLASH_SECRET_FILE%" del /f /q "%NETIS_POSTFLASH_SECRET_FILE%" >nul 2>&1
set "NETIS_POSTFLASH_SECRET_FILE="
call "%BASE_DIR%secret.bat" clear
chcp 866 >nul
call "%BASE_DIR%console.bat" RESULT ABORT "Процесс прерван или остановлен из-за ошибки; подробности выше." 1 "%NX_RUN_START%" "%time%"
pause
exit /b 1

:end
endlocal

@echo off
chcp 866 > nul
setlocal

:: Путь к tftpd64.exe - в той же папке, что и скрипт
set EXE_PATH=%~dp0tftpd64.exe

:: Имя правила
set RULE_NAME=TFTPD64_All_Traffic

echo Добавляем %EXE_PATH% в исключения брандмауэра Windows...

:: Добавляем правило для входящего трафика (разрешить всё)
netsh advfirewall firewall add rule name="%RULE_NAME% Inbound" dir=in action=allow program="%EXE_PATH%" enable=yes profile=any

if errorlevel 1 (
    echo Ошибка при добавлении входящего правила.
) else (
    echo Входящее правило успешно добавлено.
)

:: Добавляем правило для исходящего трафика (разрешить всё)
netsh advfirewall firewall add rule name="%RULE_NAME% Outbound" dir=out action=allow program="%EXE_PATH%" enable=yes profile=any

if errorlevel 1 (
    echo Ошибка при добавлении исходящего правила.
) else (
    echo Исходящее правило успешно добавлено.
)

exit

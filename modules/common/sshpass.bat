@echo off
rem Запуск команды через sshpass. Путь к DPAPI-секрету задаётся в NX_SSHPASS_SECRET_FILE.
rem Использование: sshpass.bat <exe> [аргументы...]
setlocal EnableExtensions DisableDelayedExpansion
chcp 866 >nul

if not defined NX_SSHPASS_SECRET_FILE (
    echo [ERROR] sshpass.bat: не задан NX_SSHPASS_SECRET_FILE.
    exit /b 1
)
if not exist "%NX_SSHPASS_SECRET_FILE%" (
    echo [ERROR] sshpass.bat: защищённый файл секрета не найден.
    exit /b 1
)
if not defined CFG_SSHPASS (
    echo [ERROR] sshpass.bat: не задан CFG_SSHPASS. Запускайте через модуль инициализации.
    exit /b 1
)
if not exist "%CFG_SSHPASS%" (
    echo [ERROR] sshpass.bat: не найден %CFG_SSHPASS%.
    exit /b 1
)
if "%~1"=="" (
    echo [ERROR] sshpass.bat: не передана команда.
    exit /b 1
)

set "NX_PWD_FILE=%TEMP%\netis_nx31_pwd_%RANDOM%_%RANDOM%.tmp"
if exist "%NX_PWD_FILE%" del /f /q "%NX_PWD_FILE%" >nul 2>&1
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0secrets.ps1" -Mode decrypt -File "%NX_SSHPASS_SECRET_FILE%" -OutFile "%NX_PWD_FILE%" >nul 2>&1
if errorlevel 1 (
    if exist "%NX_PWD_FILE%" del /f /q "%NX_PWD_FILE%" >nul 2>&1
    chcp 866 >nul
    echo [ERROR] sshpass.bat: не удалось подготовить временный файл пароля.
    exit /b 1
)
if not exist "%NX_PWD_FILE%" (
    chcp 866 >nul
    echo [ERROR] sshpass.bat: временный файл пароля не создан.
    exit /b 1
)

"%CFG_SSHPASS%" -f "%NX_PWD_FILE%" %*
set "NX_RC=%ERRORLEVEL%"
del /f /q "%NX_PWD_FILE%" >nul 2>&1
chcp 866 >nul
exit /b %NX_RC%

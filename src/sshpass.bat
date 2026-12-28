@echo off
rem Wrapper: decrypt the DPAPI password into a private temporary file,
rem run sshpass -f, then delete the temporary file.
setlocal EnableExtensions DisableDelayedExpansion

set "BASE_DIR=%~dp0"
for %%I in ("%BASE_DIR%..") do set "ROOT_DIR=%%~fI"
chcp 866 >nul

if not exist "%ROOT_DIR%\config.bat" goto :no_config
if not exist "%BASE_DIR%console.bat" goto :no_console
call "%ROOT_DIR%\config.bat"
if errorlevel 1 goto :config_error
call "%BASE_DIR%console.bat"

if "%~1"=="" (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] sshpass.bat: не передана команда."
    goto :fail
)
if not exist "%CFG_SSHPASS%" (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Не найден sshpass.exe: %CFG_SSHPASS%"
    goto :fail
)

call "%BASE_DIR%secret.bat" ensure
if errorlevel 1 (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Не удалось получить пароль для SSH."
    goto :fail
)

set "NX_PWD_FILE=%TEMP%\netis_nx31_pwd_%RANDOM%_%RANDOM%.tmp"
if exist "%NX_PWD_FILE%" del /f /q "%NX_PWD_FILE%" >nul 2>&1
powershell -NoProfile -ExecutionPolicy Bypass -File "%BASE_DIR%credentials.ps1" -Mode decrypt -File "%NETIS_SECRET_FILE%" -OutFile "%NX_PWD_FILE%"
if errorlevel 1 (
    call "%BASE_DIR%console.bat" ERROR "[ERROR] Не удалось подготовить временный файл пароля."
    goto :fail
)

"%CFG_SSHPASS%" -f "%NX_PWD_FILE%" %*
set "NX_RC=%ERRORLEVEL%"
chcp 866 >nul
del /f /q "%NX_PWD_FILE%" >nul 2>&1
goto :done

:no_config
echo [ERROR] Не найден config.bat в корне набора.
goto :fail

:no_console
echo [ERROR] Не найден console.bat рядом с sshpass.bat.
goto :fail

:config_error
goto :fail

:fail
set "NX_RC=1"

:done
if defined NX_PWD_FILE if exist "%NX_PWD_FILE%" del /f /q "%NX_PWD_FILE%" >nul 2>&1
chcp 866 >nul
exit /b %NX_RC%

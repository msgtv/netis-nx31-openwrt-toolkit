@echo off
rem Общие операции SSH: вход с паролем, вход без пароля, ожидание доступности.
setlocal EnableExtensions DisableDelayedExpansion
chcp 866 >nul

if /i "%~1"=="run-auth" goto :run_auth
if /i "%~1"=="wait-auth" goto :wait_auth
if /i "%~1"=="run-open" goto :run_open
if /i "%~1"=="wait-open" goto :wait_open
echo [ERROR] ssh.bat: неизвестное действие "%~1".
exit /b 1

:run_auth
set "A_SECRET=%~2"
set "A_HOST=%~3"
set "A_USER=%~4"
set "A_CMD=%~5"
set "NX_SSHPASS_SECRET_FILE=%A_SECRET%"
call "%~dp0sshpass.bat" "%CFG_SSH%" %CFG_SSH_OPTS% -p %CFG_SSH_PORT% -o ConnectTimeout=%CFG_SSH_CONNECT_TIMEOUT% -o NumberOfPasswordPrompts=1 -o ServerAliveInterval=15 -o ServerAliveCountMax=4 "%A_USER%@%A_HOST%" "%A_CMD%"
set "A_RC=%ERRORLEVEL%"
set "NX_SSHPASS_SECRET_FILE="
chcp 866 >nul
exit /b %A_RC%

:wait_auth
set "W_SECRET=%~2"
set "W_HOST=%~3"
set "W_USER=%~4"
set "W_ATTEMPTS=%~5"
set "W_DELAY=%~6"
if not defined W_ATTEMPTS set "W_ATTEMPTS=%CFG_MAX_RETRIES%"
if not defined W_DELAY set "W_DELAY=0"
set /a W_COUNT=0
:wait_auth_loop
set /a W_COUNT+=1
call "%~f0" run-auth "%W_SECRET%" "%W_HOST%" "%W_USER%" "exit 0" >nul 2>&1
if not errorlevel 1 exit /b 0
if %W_COUNT% GEQ %W_ATTEMPTS% exit /b 1
if %W_DELAY% GTR 0 timeout /t %W_DELAY% /nobreak >nul
goto :wait_auth_loop

:run_open
set "A_HOST=%~2"
set "A_USER=%~3"
set "A_CMD=%~4"
"%CFG_SSH%" %CFG_SSH_OPTS% -p %CFG_SSH_PORT% -o ConnectTimeout=%CFG_SSH_CONNECT_TIMEOUT% -o BatchMode=yes -o PasswordAuthentication=no -o KbdInteractiveAuthentication=no -o ServerAliveInterval=15 -o ServerAliveCountMax=4 "%A_USER%@%A_HOST%" "%A_CMD%"
set "A_RC=%ERRORLEVEL%"
chcp 866 >nul
exit /b %A_RC%

:wait_open
set "W_HOST=%~2"
set "W_USER=%~3"
set "W_ATTEMPTS=%~4"
set "W_DELAY=%~5"
if not defined W_ATTEMPTS set "W_ATTEMPTS=%CFG_MAX_RETRIES%"
if not defined W_DELAY set "W_DELAY=0"
set /a W_COUNT=0
:wait_open_loop
set /a W_COUNT+=1
call "%~f0" run-open "%W_HOST%" "%W_USER%" "exit 0" >nul 2>&1
if not errorlevel 1 exit /b 0
if %W_COUNT% GEQ %W_ATTEMPTS% exit /b 1
if %W_DELAY% GTR 0 timeout /t %W_DELAY% /nobreak >nul
goto :wait_open_loop

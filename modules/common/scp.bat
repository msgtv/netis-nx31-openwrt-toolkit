@echo off
rem Общие операции SCP с паролем из DPAPI.
setlocal EnableExtensions DisableDelayedExpansion
chcp 866 >nul

if /i "%~1"=="get-auth" goto :get_auth
if /i "%~1"=="put-auth" goto :put_auth
if /i "%~1"=="get-open" goto :get_open
if /i "%~1"=="put-open" goto :put_open
echo [ERROR] scp.bat: неизвестное действие "%~1".
exit /b 1

:get_auth
set "S_SECRET=%~2"
set "S_HOST=%~3"
set "S_USER=%~4"
set "S_REMOTE=%~5"
set "S_LOCAL=%~6"
set "NX_SSHPASS_SECRET_FILE=%S_SECRET%"
call "%~dp0sshpass.bat" "%CFG_SCP%" -q %CFG_SSH_OPTS% -o ConnectTimeout=%CFG_SSH_CONNECT_TIMEOUT% -o ServerAliveInterval=15 -o ServerAliveCountMax=4 -P %CFG_SSH_PORT% "%S_USER%@%S_HOST%:%S_REMOTE%" "%S_LOCAL%"
set "S_RC=%ERRORLEVEL%"
set "NX_SSHPASS_SECRET_FILE="
chcp 866 >nul
exit /b %S_RC%

:get_open
set "S_HOST=%~2"
set "S_USER=%~3"
set "S_REMOTE=%~4"
set "S_LOCAL=%~5"
"%CFG_SCP%" -q %CFG_SSH_OPTS% -o ConnectTimeout=%CFG_SSH_CONNECT_TIMEOUT% -o BatchMode=yes -o PasswordAuthentication=no -o KbdInteractiveAuthentication=no -o ServerAliveInterval=15 -o ServerAliveCountMax=4 -P %CFG_SSH_PORT% "%S_USER%@%S_HOST%:%S_REMOTE%" "%S_LOCAL%"
set "S_RC=%ERRORLEVEL%"
chcp 866 >nul
exit /b %S_RC%

:put_open
set "S_HOST=%~2"
set "S_USER=%~3"
set "S_LOCAL=%~4"
set "S_REMOTE=%~5"
"%CFG_SCP%" -q %CFG_SSH_OPTS% -o ConnectTimeout=%CFG_SSH_CONNECT_TIMEOUT% -o BatchMode=yes -o PasswordAuthentication=no -o KbdInteractiveAuthentication=no -o ServerAliveInterval=15 -o ServerAliveCountMax=4 -P %CFG_SSH_PORT% "%S_LOCAL%" "%S_USER%@%S_HOST%:%S_REMOTE%"
set "S_RC=%ERRORLEVEL%"
chcp 866 >nul
exit /b %S_RC%

:put_auth
set "S_SECRET=%~2"
set "S_HOST=%~3"
set "S_USER=%~4"
set "S_LOCAL=%~5"
set "S_REMOTE=%~6"
set "NX_SSHPASS_SECRET_FILE=%S_SECRET%"
call "%~dp0sshpass.bat" "%CFG_SCP%" -q %CFG_SSH_OPTS% -o ConnectTimeout=%CFG_SSH_CONNECT_TIMEOUT% -o ServerAliveInterval=15 -o ServerAliveCountMax=4 -P %CFG_SSH_PORT% "%S_LOCAL%" "%S_USER%@%S_HOST%:%S_REMOTE%"
set "S_RC=%ERRORLEVEL%"
set "NX_SSHPASS_SECRET_FILE="
chcp 866 >nul
exit /b %S_RC%

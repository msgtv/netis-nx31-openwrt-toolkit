@echo off
chcp 866 >nul
rem Обёртки удалённых операций по текущему контексту NX_AUTH_*.
setlocal EnableExtensions DisableDelayedExpansion

if /i "%~1"=="ssh-exec" goto :ssh_exec
if /i "%~1"=="scp-get" goto :scp_get
if /i "%~1"=="scp-put" goto :scp_put
if /i "%~1"=="wait-auth" goto :wait_auth
if /i "%~1"=="cleanup-remote" goto :cleanup_remote
echo [ERROR] remote_ops.bat: неизвестное действие "%~1".
exit /b 1

:ssh_exec
if not defined NX_AUTH_HOST exit /b 1
if /i "%NX_AUTH_MODE%"=="open" call "%NX_MODULES_DIR%\common\ssh.bat" run-open "%NX_AUTH_HOST%" "%NX_AUTH_USER%" "%~2"
if /i "%NX_AUTH_MODE%"=="password" call "%NX_MODULES_DIR%\common\ssh.bat" run-auth "%NX_AUTH_SECRET_FILE%" "%NX_AUTH_HOST%" "%NX_AUTH_USER%" "%~2"
exit /b %ERRORLEVEL%

:scp_get
if /i "%NX_AUTH_MODE%"=="open" call "%NX_MODULES_DIR%\common\scp.bat" get-open "%NX_AUTH_HOST%" "%NX_AUTH_USER%" "%~2" "%~3"
if /i "%NX_AUTH_MODE%"=="password" call "%NX_MODULES_DIR%\common\scp.bat" get-auth "%NX_AUTH_SECRET_FILE%" "%NX_AUTH_HOST%" "%NX_AUTH_USER%" "%~2" "%~3"
exit /b %ERRORLEVEL%

:scp_put
if /i "%NX_AUTH_MODE%"=="open" call "%NX_MODULES_DIR%\common\scp.bat" put-open "%NX_AUTH_HOST%" "%NX_AUTH_USER%" "%~2" "%~3"
if /i "%NX_AUTH_MODE%"=="password" call "%NX_MODULES_DIR%\common\scp.bat" put-auth "%NX_AUTH_SECRET_FILE%" "%NX_AUTH_HOST%" "%NX_AUTH_USER%" "%~2" "%~3"
exit /b %ERRORLEVEL%

:wait_auth
set "RO_ATTEMPTS=%~2"
set "RO_DELAY=%~3"
if not defined RO_ATTEMPTS set "RO_ATTEMPTS=%CFG_MAX_RETRIES%"
if not defined RO_DELAY set "RO_DELAY=0"
if /i "%NX_AUTH_MODE%"=="open" call "%NX_MODULES_DIR%\common\ssh.bat" wait-open "%NX_AUTH_HOST%" "%NX_AUTH_USER%" "%RO_ATTEMPTS%" "%RO_DELAY%"
if /i "%NX_AUTH_MODE%"=="password" call "%NX_MODULES_DIR%\common\ssh.bat" wait-auth "%NX_AUTH_SECRET_FILE%" "%NX_AUTH_HOST%" "%NX_AUTH_USER%" "%RO_ATTEMPTS%" "%RO_DELAY%"
exit /b %ERRORLEVEL%

:cleanup_remote
if not defined NX_AUTH_HOST exit /b 0
call "%~f0" ssh-exec "rm -f %~2" >nul 2>&1
exit /b 0

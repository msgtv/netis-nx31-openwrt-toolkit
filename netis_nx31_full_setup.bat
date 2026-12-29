@echo off
chcp 866 >nul
rem Совместимость: старый entrypoint запускает полный комплекс через netis_nx31.bat.
call "%~dp0netis_nx31.bat" full
exit /b %ERRORLEVEL%

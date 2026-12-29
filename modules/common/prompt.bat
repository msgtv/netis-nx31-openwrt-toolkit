@echo off
chcp 866 >nul
rem Подтверждения пользователя и защита опасных операций.
setlocal EnableExtensions DisableDelayedExpansion

if /i "%~1"=="yesno" goto :yesno
if /i "%~1"=="confirm-word" goto :confirm_word
echo [ERROR] prompt.bat: неизвестное действие "%~1".
exit /b 1

:yesno
set "P_MSG=%~2"
if not defined P_MSG set "P_MSG=Продолжить? [Y/N]"
:yesno_loop
set "P_ANSWER="
set /p "P_ANSWER=%P_MSG% "
if not defined P_ANSWER goto :yesno_loop
for /f "tokens=1" %%A in ("%P_ANSWER%") do set "P_ANSWER=%%A"
if /i "%P_ANSWER%"=="Y" exit /b 0
if /i "%P_ANSWER%"=="Yes" exit /b 0
if /i "%P_ANSWER%"=="Д" exit /b 0
if /i "%P_ANSWER%"=="Да" exit /b 0
if /i "%P_ANSWER%"=="N" exit /b 1
if /i "%P_ANSWER%"=="No" exit /b 1
if /i "%P_ANSWER%"=="Н" exit /b 1
if /i "%P_ANSWER%"=="Нет" exit /b 1
call "%~dp0console.bat" WARNING "Некорректный ответ. Введите Y/Yes/Да или N/No/Нет."
goto :yesno_loop

:confirm_word
set "P_MSG=%~2"
set "P_WORD=%~3"
if not defined P_WORD set "P_WORD=YES"
:confirm_word_loop
set "P_ANSWER="
set /p "P_ANSWER=%P_MSG% "
if not defined P_ANSWER goto :confirm_word_loop
for /f "tokens=1" %%A in ("%P_ANSWER%") do set "P_ANSWER=%%A"
if /i "%P_ANSWER%"=="%P_WORD%" exit /b 0
call "%~dp0console.bat" WARNING "Подтверждение не принято. Операция отменена."
exit /b 1

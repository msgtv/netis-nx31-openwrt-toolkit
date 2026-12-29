@echo off
rem Unified console output. Call without arguments once to initialize colors,
rem then call with INFO/SUCCESS/WARNING/ERROR/STEP/DEBUG and a quoted message.
rem Additional display helpers: BANNER, SECTION, KV, ALERT, RESULT.

if not defined NX_CONSOLE_READY call :init
if "%~1"=="" exit /b 0

if /i "%~1"=="INFO" goto :emit_info
if /i "%~1"=="SUCCESS" goto :emit_success
if /i "%~1"=="OK" goto :emit_success
if /i "%~1"=="WARNING" goto :emit_warning
if /i "%~1"=="ERROR" goto :emit_error
if /i "%~1"=="STEP" goto :emit_step
if /i "%~1"=="DEBUG" goto :emit_debug
if /i "%~1"=="BANNER" goto :emit_banner
if /i "%~1"=="SECTION" goto :emit_section
if /i "%~1"=="KV" goto :emit_kv
if /i "%~1"=="ALERT" goto :emit_alert
if /i "%~1"=="RESULT" goto :emit_result
exit /b 0

:emit_info
setlocal DisableDelayedExpansion
set "S_OUT=%~2"
if /i "%S_OUT:~0,7%"=="[INFO] " set "S_OUT=%S_OUT:~7%"
call :say "%Cyan%" "  ˆ”Ž      %S_OUT%"
if defined NX_SESSION_LOG call "%~dp0logging.bat" write INFO "%S_OUT%"
endlocal
exit /b 0

:emit_success
setlocal DisableDelayedExpansion
set "S_OUT=%~2"
if /i "%S_OUT:~0,10%"=="[SUCCESS] " set "S_OUT=%S_OUT:~10%"
if /i "%S_OUT:~0,5%"=="[OK] " set "S_OUT=%S_OUT:~5%"
call :say "%LightGreen%" "  ƒŽ’Ž‚Ž    %S_OUT%"
if defined NX_SESSION_LOG call "%~dp0logging.bat" write INFO "%S_OUT%"
endlocal
exit /b 0

:emit_warning
setlocal DisableDelayedExpansion
set "S_OUT=%~2"
if /i "%S_OUT:~0,10%"=="[WARNING] " set "S_OUT=%S_OUT:~10%"
call :say "%LightYellow%" "  ‚ˆŒ€ˆ…  %S_OUT%"
if defined NX_SESSION_LOG call "%~dp0logging.bat" write WARNING "%S_OUT%"
endlocal
exit /b 0

:emit_error
setlocal DisableDelayedExpansion
set "S_OUT=%~2"
if /i "%S_OUT:~0,8%"=="[ERROR] " set "S_OUT=%S_OUT:~8%"
call :say "%LightRed%" "ÚÄ Ž˜ˆŠ€ ÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄ"
call :say "%LightRed%" "³ %S_OUT%"
call :say "%LightRed%" "ÀÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄ"
if defined NX_SESSION_LOG call "%~dp0logging.bat" write ERROR "%S_OUT%"
endlocal
exit /b 0

:emit_step
setlocal DisableDelayedExpansion
set "S_OUT=%~2"
if /i "%S_OUT:~0,7%"=="[STEP] " set "S_OUT=%S_OUT:~7%"
call :say ""
call :say "%LightMagenta%" "ÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄ"
call :say "%LightMagenta%" "  ’€   %S_OUT%"
call :say "%LightMagenta%" "ÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄ"
if defined NX_SESSION_LOG call "%~dp0logging.bat" write INFO "’€: %S_OUT%"
endlocal
exit /b 0

:emit_debug
setlocal DisableDelayedExpansion
set "S_OUT=%~2"
if /i "%S_OUT:~0,8%"=="[DEBUG] " set "S_OUT=%S_OUT:~8%"
call :say "%Gray%" "  DEBUG     %S_OUT%"
if defined NX_SESSION_LOG call "%~dp0logging.bat" write DEBUG "%S_OUT%"
endlocal
exit /b 0

:emit_banner
call :say ""
call :say "%Gray%" "ÚÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄ¿"
call :say "%Cyan%" "³  NETIS NX31 OPENWRT TOOLKIT                                  ³"
call :say "%LightGray%" "³  ®¤£®â®¢ª , ¯à®è¨¢ª  ¨ ¯¥à¢¨ç­ ï ­ áâà®©ª  à®ãâ¥à           ³"
call :say "%Gray%" "ÀÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÙ"
exit /b 0

:emit_section
setlocal DisableDelayedExpansion
set "S_OUT=%~2"
set "S_OUT2=%~3"
call :say ""
call :say "%LightMagenta%" "ÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄ"
call :say "%Cyan%" "  ‡€“‘Š   %S_OUT%"
if defined S_OUT2 call :say "%Cyan%" "            %S_OUT2%"
call :say "%LightMagenta%" "ÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄ"
endlocal
exit /b 0

:emit_kv
setlocal DisableDelayedExpansion
set "K_TITLE=%~2"
shift
shift
call :say ""
call :say "%Cyan%" "ÚÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄ"
call :say "%Cyan%" "³  %K_TITLE%"
:kv_loop
if "%~1"=="" goto :kv_done
call :kv_line "%~1" "%~2"
shift
shift
goto :kv_loop
:kv_done
call :say "%Gray%" "ÀÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄ"
endlocal
exit /b 0

:kv_line
setlocal DisableDelayedExpansion
set "K_LABEL=%~1"
set "K_VALUE=%~2"
if not defined K_LABEL goto :kv_line_done
:kv_pad_loop
if not "%K_LABEL:~11,1%"=="" goto :kv_pad_done
set "K_LABEL=%K_LABEL% "
goto :kv_pad_loop
:kv_pad_done
call :say "%LightGray%" "³ %K_LABEL% : %K_VALUE%"
:kv_line_done
endlocal
exit /b 0

:emit_alert
setlocal DisableDelayedExpansion
shift
call :say ""
call :say "%LightYellow%" "ÚÄ ‚ˆŒ€ˆ… ÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄ"
:alert_loop
if "%~1"=="" goto :alert_done
call :say "%LightYellow%" "³ %~1"
shift
goto :alert_loop
:alert_done
call :say "%LightYellow%" "ÀÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄ"
endlocal
exit /b 0

:emit_result
setlocal DisableDelayedExpansion
set "R_STATUS=%~2"
set "R_REASON=%~3"
set "R_CODE=%~4"
set "R_START=%~5"
set "R_END=%~6"
if /i "%R_STATUS%"=="OK" goto :result_ok
set "R_LABEL=Ž‘’€Ž‚‹…Ž"
set "R_COLOR=%LightRed%"
goto :result_draw
:result_ok
set "R_LABEL=“‘…˜Ž"
set "R_COLOR=%LightGreen%"
:result_draw
call :say ""
call :say "%R_COLOR%" "ÚÄ …‡“‹œ’€’ ÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄ"
call :say "%R_COLOR%" "³ ‘â âãá     : %R_LABEL%"
if defined R_REASON call :say "%LightGray%" "³ à¨ç¨­     : %R_REASON%"
if defined R_START call :say "%LightGray%" "³  ç «®     : %R_START%"
if defined R_END call :say "%LightGray%" "³ ‡ ¢¥àè¥­¨¥ : %R_END%"
call :say "%LightGray%" "³ Š®¤        : %R_CODE%"
call :say "%R_COLOR%" "ÀÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄ"
endlocal
exit /b 0

:init
set "ESC="
for /F %%A in ('echo prompt $E ^| cmd') do set "ESC=%%A"
set "ANSI_OK=0"
for /f "usebackq delims=" %%V in (`powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0enable_ansi.ps1" 2^>nul`) do set "ANSI_OK=%%V"
if "%ANSI_OK%"=="1" if defined ESC goto :init_colors
goto :init_nocolors

:init_colors
set "Reset=%ESC%[0m"
set "Gray=%ESC%[90m"
set "DarkGray=%ESC%[90m"
set "Red=%ESC%[31m"
set "Green=%ESC%[32m"
set "Yellow=%ESC%[33m"
set "Magenta=%ESC%[35m"
set "Cyan=%ESC%[36m"
set "LightGray=%ESC%[37m"
set "LightRed=%ESC%[91m"
set "LightGreen=%ESC%[92m"
set "LightYellow=%ESC%[93m"
set "LightMagenta=%ESC%[95m"
set "LightCyan=%ESC%[96m"
set "White=%ESC%[97m"
set "BgRed=%ESC%[41m"
set "BgGreen=%ESC%[42m"
set "BgYellow=%ESC%[43m"
set "BgMagenta=%ESC%[45m"
set "BgCyan=%ESC%[46m"
set "BgDarkGray=%ESC%[100m"
set "NX_CONSOLE_READY=1"
exit /b 0

:init_nocolors
set "Reset="
set "Gray="
set "DarkGray="
set "Red="
set "Green="
set "Yellow="
set "Magenta="
set "Cyan="
set "LightGray="
set "LightRed="
set "LightGreen="
set "LightYellow="
set "LightMagenta="
set "LightCyan="
set "White="
set "BgRed="
set "BgGreen="
set "BgYellow="
set "BgMagenta="
set "BgCyan="
set "BgDarkGray="
set "NX_CONSOLE_READY=1"
exit /b 0

:: --- Safe colored output: call :say <color> "<text>" ---
:say
chcp 866 >nul
setlocal DisableDelayedExpansion
set "S_COLOR=%~1"
set "S_TEXT=%~2"
if not defined S_TEXT (
    set "S_TEXT=%~1"
    set "S_COLOR="
)
setlocal EnableDelayedExpansion
if not defined S_TEXT (
    echo.
) else (
    echo(!S_COLOR!!S_TEXT!!Reset!
)
endlocal
endlocal
exit /b 0

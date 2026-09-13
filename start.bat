@echo off
setlocal
set "FWC_START_PAUSE=1"
for %%A in (%*) do if /I "%%~A"=="--check" set "FWC_START_PAUSE=0"
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\start.ps1" %*
set "FWC_START_EXIT=%ERRORLEVEL%"
if not defined FW_START_NO_PAUSE if not "%FWC_START_EXIT%"=="0" if "%FWC_START_PAUSE%"=="1" pause
if not defined FW_START_NO_PAUSE if "%~1"=="" if "%FWC_START_EXIT%"=="0" pause
endlocal & exit /b %FWC_START_EXIT%

@echo off
setlocal
pushd "%~dp0"
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0src/tools/start.ps1" %*
set "FW_EXIT=%ERRORLEVEL%"
popd
exit /b %FW_EXIT%

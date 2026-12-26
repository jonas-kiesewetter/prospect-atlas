@echo off
setlocal
title Prospect Atlas 1.0.0 - Install
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -File "%~dp0AtlasSetup.ps1" -Action Install
set "rc=%ERRORLEVEL%"
echo.
pause
exit /b %rc%

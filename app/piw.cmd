@echo off
setlocal DisableDelayedExpansion
set "PIW_CALLER_DIR=%CD%"
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0launcher.ps1" %*
exit /b %errorlevel%

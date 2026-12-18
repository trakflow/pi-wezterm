@echo off
setlocal
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" -TerminalOnly
set "result=%errorlevel%"
if not "%result%"=="0" echo Terminal setup did not finish. Check the error above.
pause
exit /b %result%

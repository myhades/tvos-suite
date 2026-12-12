@echo off
setlocal
cd /d "%~dp0..\.."
if not exist ".preview\current.txt" (
    python tools\preview\sync-preview.py
    if errorlevel 1 goto failed
)
if /i "%~1"=="--home-assistant" (
    rem Keep the listener on python.exe for application-specific firewall rules.
    uv run --script tools\preview\preview.py %*
) else (
    uv run --gui-script tools\preview\preview.py %*
)
if not errorlevel 1 exit /b 0
:failed
pause
exit /b 1

@echo off
setlocal
cd /d "%~dp0..\.."
if not exist ".preview\current.txt" (
    python tools\preview\sync-preview.py
    if errorlevel 1 goto failed
)
uv run --gui-script tools\preview\preview.py
if not errorlevel 1 exit /b 0
:failed
pause
exit /b 1

@echo off
setlocal
where pwsh >nul 2>nul
if errorlevel 1 (
    echo Install PowerShell 7 to run Zap. See src\Game\README.md.
    if "%~1"=="" pause
    exit /b 1
)
pwsh -NoProfile -File "%~dp0Tools\Generate-Network.ps1" %*
set "result=%errorlevel%"
if "%~1"=="" if not defined CI pause
exit /b %result%

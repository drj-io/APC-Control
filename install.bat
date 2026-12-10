@echo off
rem install.bat - Windows launcher for install.ps1 (UNTESTED on Windows so far).
rem Double-click it, or run from a Command Prompt:  install.bat [options] [mpc-address]
rem Options are install.ps1's: -Takeover pickup|scaled|jump, -Uninstall, -Restart, -NoRestart, -Yes
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" %*
echo.
pause

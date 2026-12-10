@echo off
rem install.bat - Windows launcher for install.ps1 (UNTESTED on Windows so far).
rem Double-click it, or run from a Command Prompt:  install.bat [options] [mpc-address]
rem Options are install.ps1's: -Device ID[,ID], -All, -List, -Takeover pickup|scaled|jump, -Theme NAME, -PlayColour VALUE, -Uninstall, -Restart, -NoRestart, -Yes
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" %*
echo.
pause

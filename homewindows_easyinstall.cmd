@echo off
rem Easy install of ccd2 with the site package home
rem Double-click it, or run it from a normal terminal (not as administrator).
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0lib\windows\easy-install.ps1" home %*
pause

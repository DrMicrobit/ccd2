@echo off
rem ccd for cmd and PowerShell: put this directory on PATH ("ccd.cmd install"), then run e.g. "ccd .".
rem Starts ..\lib\windows\ccd.ps1 with Windows PowerShell; -File passes the arguments unchanged.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0..\lib\windows\ccd.ps1" %*
exit /b %ERRORLEVEL%

@echo off
cd /d "%~dp0"
powershell -ExecutionPolicy Bypass -NoProfile -File "tools\play.ps1"
pause

@echo off
cd /d "%~dp0"
echo Updating market data...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0fetch.ps1"
start "" "%~dp0index.html"

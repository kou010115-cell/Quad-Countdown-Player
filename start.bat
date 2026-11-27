@echo off
rem 4-screen Timer Player - start with a console window (use this when something goes wrong)
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0server.ps1"
if errorlevel 1 pause

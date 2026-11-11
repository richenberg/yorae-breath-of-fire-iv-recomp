@echo off
rem Opens the installer window (tools\installer\install.ps1).
powershell -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0tools\installer\install.ps1"

@echo off
rem Abre o instalador grafico (tools\installer\instalar.ps1).
powershell -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0tools\installer\instalar.ps1"

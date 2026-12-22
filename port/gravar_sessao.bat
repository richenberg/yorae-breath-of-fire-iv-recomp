@echo off
rem Grava a partida para um relatorio de erro: tudo o que e apertado, uma
rem copia do bof4.ini e dos cartoes de memoria, em port\sessoes\<data_hora>\.
rem F12 tira uma foto nessa pasta. A pasta pode ser reproduzida quadro a
rem quadro por quem for corrigir, e contem o seu save: so compartilhe se quiser.
rem
rem Records a session for a bug report: your inputs, a copy of bof4.ini and of
rem the memory cards, in port\sessoes\<date_time>\. F12 saves a photo there.
rem The folder can be replayed frame for frame, and it holds your save: only
rem share it if you are happy to.
setlocal
cd /d "%~dp0"
for /f %%i in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set STAMP=%%i
set DIR=%~dp0sessoes\%STAMP%
mkdir "%DIR%"
copy /y bof4.ini "%DIR%\bof4.ini" >nul
if exist bof4_slot1.mcd copy /y bof4_slot1.mcd "%DIR%\slot1.mcd" >nul
if exist bof4_slot2.mcd copy /y bof4_slot2.mcd "%DIR%\slot2.mcd" >nul
set BOF4_DEBUG_DIR=%DIR%
bof4.exe
echo Gravacao salva em %DIR%
pause

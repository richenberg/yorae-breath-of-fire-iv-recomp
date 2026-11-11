@echo off
rem Build BoF4-Installer.exe (Bootstrap.cs) for a GitHub repository, with the
rem .NET Framework compiler every Windows has. Attach the exe to a release.
rem   build.bat owner/repo [branch]
setlocal
cd /d "%~dp0"
if "%~1"=="" (
  echo usage: build.bat owner/repo [branch]
  exit /b 1
)
set REPO=%~1
set BRANCH=%~2
if "%BRANCH%"=="" set BRANCH=main
set CSC=%WINDIR%\Microsoft.NET\Framework64\v4.0.30319\csc.exe
powershell -NoProfile -Command "(Get-Content Bootstrap.cs -Raw).Replace('@REPO@', '%REPO%').Replace('@BRANCH@', '%BRANCH%') | Set-Content '%TEMP%\bof4_bootstrap.cs' -Encoding UTF8"
"%CSC%" /nologo /target:winexe /optimize+ /win32icon:..\..\..\port\assets\icon\bof4.ico /r:System.IO.Compression.dll /r:System.IO.Compression.FileSystem.dll /r:System.Windows.Forms.dll /r:System.Drawing.dll /out:BoF4-Installer.exe "%TEMP%\bof4_bootstrap.cs"
if errorlevel 1 exit /b 1
del "%TEMP%\bof4_bootstrap.cs"
echo built tools\installer\bootstrap\BoF4-Installer.exe for %REPO% (%BRANCH%)

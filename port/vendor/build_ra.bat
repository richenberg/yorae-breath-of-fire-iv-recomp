@echo off
rem Build vendor\bof4_ra.lib: rcheevos (vendor\rcheevos, MIT) and the port's
rem layer over it (vendor\bof4_ra.c), for qol\retroachievements.odin. Needs
rem the Visual Studio C compiler; port\build.bat runs this when the library
rem is missing or older than its sources.
setlocal
cd /d "%~dp0"
where cl >nul 2>nul
if errorlevel 1 (
	for /f "usebackq delims=" %%i in (`"%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe" -latest -products * -property installationPath`) do set VSDIR=%%i
)
if not defined VSDIR goto have_cl
call "%VSDIR%\VC\Auxiliary\Build\vcvars64.bat" >nul
:have_cl
if exist ra_obj rmdir /s /q ra_obj
mkdir ra_obj
set SRC=bof4_ra.c
for %%f in (rcheevos\src\*.c rcheevos\src\rapi\*.c rcheevos\src\rcheevos\*.c rcheevos\src\rhash\*.c) do call set SRC=%%SRC%% %%f
cl /nologo /c /O2 /MT /W1 /DRC_DISABLE_LUA /DRC_CLIENT_SUPPORTS_HASH /Ircheevos\include /Fora_obj\ %SRC%
if errorlevel 1 exit /b 1
lib /nologo /out:bof4_ra.lib ra_obj\*.obj
if errorlevel 1 exit /b 1
rmdir /s /q ra_obj

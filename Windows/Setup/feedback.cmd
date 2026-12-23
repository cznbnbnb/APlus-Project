@echo off
setlocal
for /f "usebackq tokens=*" %%i in (`"%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath`) do set "VS=%%i"
if not defined VS exit /b 1
call "%VS%\VC\Auxiliary\Build\vcvars64.bat" >nul
if errorlevel 1 exit /b 1
pushd "%~dp0obj" || exit /b 1
cl.exe /nologo /utf-8 /LD /O2 /MT /W4 /WX ..\Feedback.c msi.lib /link /out:Feedback.dll
set "RESULT=%ERRORLEVEL%"
popd
exit /b %RESULT%

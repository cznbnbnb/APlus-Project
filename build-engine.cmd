@echo off
setlocal
for /f "usebackq tokens=*" %%i in (`"%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe" -latest -products * -property installationPath`) do set "VS=%%i"
call "%VS%\VC\Auxiliary\Build\vcvars64.bat" >nul
if not exist SwiftRuntime mkdir SwiftRuntime
set "files="
setlocal enabledelayedexpansion
for %%i in (Engine\*.swift) do set "files=!files! %%i"
swiftc -swift-version 5 -I Native -module-name APlusProject -whole-module-optimization %* !files! -Xlinker Native\apnative.lib -o SwiftRuntime\aplus-project.exe


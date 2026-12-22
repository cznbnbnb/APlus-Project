@echo off
setlocal
for /f "usebackq tokens=*" %%i in (`"%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe" -latest -products * -property installationPath`) do set "VS=%%i"
call "%VS%\VC\Auxiliary\Build\vcvars64.bat" >nul
if not exist SwiftRuntime mkdir SwiftRuntime
set "files="
setlocal enabledelayedexpansion
for %%i in (Engine\*.swift) do if /I not "%%~nxi"=="main.swift" set "files=!files! %%i"
swiftc -swift-version 5 -I Native -module-name APlusProject -whole-module-optimization %* !files! Tests\FeishuTests.swift Tests\FeishuBaseTests.swift Tests\main.swift -Xlinker Native\apnative.lib -o Native\obj\features.exe


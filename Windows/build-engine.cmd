@echo off
setlocal
cd /d "%~dp0"
for /f "usebackq tokens=*" %%i in (`"%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe" -latest -products * -property installationPath`) do set "VS=%%i"
call "%VS%\VC\Auxiliary\Build\vcvars64.bat" >nul
if not exist SwiftRuntime mkdir SwiftRuntime
set "files="
setlocal enabledelayedexpansion
for /f "usebackq delims=" %%i in ("..\Shared\SwiftSources.txt") do (
    if not exist "..\Sources\%%i" (echo Missing shared file %%i & exit /b 1)
    set "files=!files! ..\Sources\%%i"
)
for %%i in (Engine\*.swift) do if /I not "%%~nxi"=="main.swift" set "files=!files! %%i"
if /I "%~1"=="--test" goto test
swiftc -swift-version 5 -I Native -module-name APlusProject -whole-module-optimization %* !files! Engine\main.swift -Xlinker Native\apnative.lib -o SwiftRuntime\aplus-project.exe
exit /b %errorlevel%

:test
for %%i in (..\Tests\Features\*.swift) do set "files=!files! %%i"
swiftc -swift-version 5 -I Native -module-name APlusProject -whole-module-optimization !files! ..\Tests\CardRulesTests.swift ..\Tests\FeishuTests.swift ..\Tests\FeishuBaseTests.swift Tests\ReplayBridgeTests.swift -Xlinker Native\apnative.lib -o Native\obj\features.exe

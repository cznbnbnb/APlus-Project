@echo off
setlocal
for /f "usebackq tokens=*" %%i in (`"%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe" -latest -products * -property installationPath`) do set "VS=%%i"
call "%VS%\VC\Auxiliary\Build\vcvars64.bat" >nul
if not exist obj mkdir obj
pushd obj
cl /nologo /c /O2 /MD /DNDEBUG /D_CRT_SECURE_NO_WARNINGS ..\bridge.c ..\..\Dependencies\lzfse-lzfse-1.0\src\lzfse_d*.c ..\..\Dependencies\lzfse-lzfse-1.0\src\lzfse_e*.c ..\..\Dependencies\lzfse-lzfse-1.0\src\lzfse_f*.c ..\..\Dependencies\lzfse-lzfse-1.0\src\lzvn_*.c
if errorlevel 1 exit /b 1
lib /nologo /out:..\apnative.lib bridge.obj lzfse_decode*.obj lzfse_encode*.obj lzfse_fse.obj lzvn*.obj
popd

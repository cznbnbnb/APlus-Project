#requires -Version 7.0
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
dotnet new globaljson --sdk-version 10.0.100 --roll-forward latestFeature
dotnet --version
dotnet tool install wix --version 5.0.2 --tool-path .tools\wix

$installer = Join-Path $env:RUNNER_TEMP 'swift-6.4.4.exe'
curl.exe -fsSL --retry 3 -o $installer 'https://download.swift.org/swift-6.4.4-release/windows10/swift-6.4.4-RELEASE/swift-6.4.4-RELEASE-windows10.exe'
if ((Get-FileHash -LiteralPath $installer).Hash -ne 'EAD2FD8269437D2FBB993F076F05D04824A93B685F0D290D0CEDF4C35A51A525') {
    throw 'Unexpected Swift 6.4.4 installer SHA-256.'
}
$result = Start-Process -FilePath $installer -ArgumentList '-quiet','-norestart' -PassThru -Wait
if ($result.ExitCode -notin 0,3010) { throw "Swift install failed ($($result.ExitCode))" }
foreach ($root in "$env:LOCALAPPDATA\Programs\Swift","$env:ProgramFiles\Swift") {
    $compiler = Get-Item "$root\Toolchains\6.4.4*\usr\bin\swiftc.exe" -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($compiler) {
        $compiler.DirectoryName >> $env:GITHUB_PATH
        "$root\Runtimes\6.4.4\usr\bin" >> $env:GITHUB_PATH
        "SDKROOT=$root\Platforms\6.4.4\Windows.platform\Developer\SDKs\Windows.sdk" >> $env:GITHUB_ENV
        return
    }
}
throw 'The installed Swift 6.4.4 compiler could not be found.'

#requires -Version 7.0
param([string]$SwiftRuntimeDir,[switch]$UseBundledEngine)
$ErrorActionPreference = 'Stop'

$runtime = Join-Path $PSScriptRoot 'SwiftRuntime'
$dlls = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'Dependencies/swift-runtime.txt')
if ($UseBundledEngine) {
    foreach ($file in @('aplus-project.exe') + $dlls) {
        if (!(Test-Path -LiteralPath (Join-Path $runtime $file) -PathType Leaf)) {
            throw "Missing SwiftRuntime\$file. Run build.ps1 without -UseBundledEngine first."
        }
    }
} else {
    $compiler = (Get-Command swiftc.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
    if (!$SwiftRuntimeDir) {
        # Swift/Toolchains/<version>/usr/bin/swiftc.exe and Swift/Runtimes/<version>/usr/bin
        $base = [IO.Path]::GetFullPath((Join-Path (Split-Path $compiler) '..\..\..\..'))
        $SwiftRuntimeDir = Join-Path $base 'Runtimes\6.4.4\usr\bin'
    }
    foreach ($file in $dlls) {
        if (!(Test-Path -LiteralPath (Join-Path $SwiftRuntimeDir $file) -PathType Leaf)) {
            throw "Missing $file in $SwiftRuntimeDir. Pass -SwiftRuntimeDir pointing to the Swift 6.4.4 x64 runtime bin folder."
        }
    }
    $null = New-Item -ItemType Directory -Path $runtime -Force
    foreach ($file in $dlls) {
        Copy-Item -LiteralPath (Join-Path $SwiftRuntimeDir $file) -Destination $runtime -Force
    }
}

$updater = Join-Path $PSScriptRoot 'Dependencies\winsparkle\WinSparkle.dll'
if (!(Test-Path -LiteralPath $updater)) {
    $archive = [IO.Path]::GetTempFileName()
    try {
        $url = 'https://github.com/vslavik/winsparkle/releases/download/v0.9.4/WinSparkle-0.9.4.zip'
        Invoke-WebRequest -Uri $url -OutFile $archive -MaximumRetryCount 2
        if ((Get-FileHash -LiteralPath $archive).Hash -ne '6037df37fc263bd1650a1c4949681a9d40ffe991d01f35892a406cb5d103c976') {
            throw 'Unexpected WinSparkle archive SHA-256.'
        }
        $null = New-Item -ItemType Directory -Path (Split-Path $updater) -Force
        $zip = [IO.Compression.ZipFile]::OpenRead($archive)
        try {
            [IO.Compression.ZipFileExtensions]::ExtractToFile($zip.GetEntry('WinSparkle-0.9.4/x64/Release/WinSparkle.dll'), $updater)
        } finally { $zip.Dispose() }
    } finally { Remove-Item -LiteralPath $archive -Force }
}
if ((Get-FileHash -LiteralPath $updater).Hash -ne '9b43b1c16ee39fb9a91b5bd75138767898779510e0836be2919250607cdbe8ab') {
    throw 'Unexpected WinSparkle x64 library SHA-256.'
}

$exe = Join-Path $PSScriptRoot 'Dependencies\lark\lark-cli.exe'
$binaryHash = '1B9BABBFF017BB5D4C9974F9AD547707AED61005196134B41E1E15764B213D74'
if (!(Test-Path -LiteralPath $exe)) {
    $url = 'https://github.com/larksuite/cli/releases/download/v1.0.99/lark-cli-1.0.99-windows-amd64.zip'
    $archive = [IO.Path]::GetTempFileName()
    $candidate = "$archive.exe"
    try {
        Write-Host 'Downloading lark-cli v1.0.99 for Windows x64 ...'
        Invoke-WebRequest -Uri $url -OutFile $archive -MaximumRetryCount 2
        if ((Get-FileHash -LiteralPath $archive).Hash -ne '1B43CB63FF533EE067DB45D93A862074D147DF5A0D05F95C2D2A7C70C3F97375') {
            throw 'Unexpected lark-cli archive SHA-256.'
        }
        $zip = [IO.Compression.ZipFile]::OpenRead($archive)
        try {
            [IO.Compression.ZipFileExtensions]::ExtractToFile($zip.GetEntry('lark-cli.exe'), $candidate)
        } finally { $zip.Dispose() }
        if ((Get-FileHash -LiteralPath $candidate).Hash -ne $binaryHash) { throw 'Unexpected lark-cli binary SHA-256.' }
        Copy-Item -LiteralPath $candidate -Destination $exe
    } finally {
        Remove-Item -LiteralPath $archive,$candidate -Force -ErrorAction SilentlyContinue
    }
}
if ((Get-FileHash -LiteralPath $exe).Hash -ne $binaryHash) {
    throw 'Unexpected Dependencies\lark\lark-cli.exe. Expected the official v1.0.99 Windows amd64 executable.'
}

#requires -Version 7.0
$ErrorActionPreference = 'Stop'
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

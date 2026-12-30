param([switch]$UseBundledEngine,[switch]$Test,[switch]$Package,[string]$SwiftRuntimeDir,[string]$OutputRoot)
$ErrorActionPreference='Stop'
Push-Location $PSScriptRoot
try {
    $repo=Split-Path $PSScriptRoot
    $tools=Join-Path $repo '.tools'
    if(!(Test-Path $tools)) { $tools=Join-Path (Split-Path $repo) '.tools' }
    if($Test -or $Package) {
        python -S -X utf8 -B ..\Tools\sync.py --check
        if($LASTEXITCODE){throw 'Shared contract checks failed'}
    }
    if(Test-Path "$tools\dotnet\dotnet.exe"){
        $env:DOTNET_ROOT="$tools\dotnet"; $env:PATH="$tools\dotnet;$env:PATH"
        $env:NUGET_PACKAGES="$tools\packages";$env:DOTNET_CLI_HOME=$tools
    }
    $env:DOTNET_CLI_TELEMETRY_OPTOUT='1'
    if(!$UseBundledEngine) {
        $swift="$tools\Swift"
        if(Test-Path "$swift\Toolchains\6.4.4+NoAsserts\usr\bin\swiftc.exe"){
            $env:SDKROOT="$swift\Platforms\6.4.4\Windows.platform\Developer\SDKs\Windows.sdk"
            $env:PATH="$swift\Toolchains\6.4.4+NoAsserts\usr\bin;$swift\Runtimes\6.4.4\usr\bin;$env:PATH"
        }
    }
    .\prepare-dependencies.ps1 -SwiftRuntimeDir $SwiftRuntimeDir -UseBundledEngine:$UseBundledEngine
    $env:PATH="$PSScriptRoot\SwiftRuntime;$env:PATH"
    if(!$UseBundledEngine) {
        Push-Location Native
        try { .\build.cmd; if($LASTEXITCODE){throw 'Native compiler failed'} } finally {Pop-Location}
        .\build-engine.cmd -O
        if($LASTEXITCODE){throw 'Swift compiler failed'}
    }
    if(!$OutputRoot){$OutputRoot=Join-Path $PSScriptRoot 'Dist'}
    $OutputRoot=[IO.Path]::GetFullPath($OutputRoot,$PSScriptRoot)
    $out=Join-Path $OutputRoot 'APlus Project'
    dotnet publish APlus.csproj -c Release -r win-x64 --self-contained true -p:DebugType=None -p:DebugSymbols=false -o $out
    if($LASTEXITCODE){throw 'WPF publish failed'}
    $version=([xml](Get-Content -Raw -LiteralPath APlus.csproj)).Project.PropertyGroup.Version
    $cliVersion=& (Join-Path $out 'aplus-project.exe') --version
    if($LASTEXITCODE -or $cliVersion -ne "APlus Project $version"){
        throw "Engine does not match Windows $version. Rebuild without -UseBundledEngine."
    }
    if($Test){
        $sandbox=Join-Path $PSScriptRoot "obj\checks\$([guid]::NewGuid())"
        $null=New-Item $sandbox -ItemType Directory -Force
        $env:APLUS_PROJECT_HOME=Join-Path $sandbox 'Library'
        $env:APLUS_PROJECT_BIN=Join-Path $out 'aplus-project.exe'
        python -S -X utf8 -B -c "import sys, unittest;sys.path.insert(0,'../Tests');unittest.main(module=None,argv=['test','-v','cli','create','usability'])"
        if($LASTEXITCODE){throw 'CLI tests failed'}
        python -S -X utf8 -B ../Tests/parity.py
        if($LASTEXITCODE){throw 'Mac compatibility tests failed'}
        python -S -X utf8 -B Tests/child_schedules.py $env:APLUS_PROJECT_BIN
        if($LASTEXITCODE){throw 'Child schedule checks failed'}
        python -S -X utf8 -B Tests/windows_update.py --report "$sandbox\windows-update.json"
        if($LASTEXITCODE){throw 'Windows upgrade checks failed'}
        if(!$UseBundledEngine){
            .\build-engine.cmd --test
            if($LASTEXITCODE){throw 'Test build failed'}
            .\Native\obj\features.exe
            if($LASTEXITCODE){throw 'Engine tests failed'}
        }
        $env:APLUS_PROJECT_HOME=Join-Path $sandbox 'UILibrary'
        $report=Join-Path $sandbox 'Render'
        $testProcess=Start-Process -FilePath (Join-Path $out 'APlus Project.exe') -WindowStyle Hidden -ArgumentList ('--test-ui "'+$report+'" --large --motion') -Wait -PassThru
        if($testProcess.ExitCode){
            foreach ($log in "$report\test.txt","$env:APLUS_PROJECT_HOME\last-error.txt") {
                if(Test-Path -LiteralPath $log) { Get-Content -LiteralPath $log -Tail 15 }
            }
            throw "Desktop tests failed. See $sandbox"
        }
        Get-Content -LiteralPath "$report\test.txt"
        Write-Host "Windows $version checks and UI captures: $sandbox"
    }
    if($Package){
        $wix=if(Test-Path "$tools\wix\wix.exe"){"$tools\wix\wix.exe"}else{"wix.exe"}
        $env:DOTNET_ROLL_FORWARD='Major'
        .\Setup\package.ps1 -Publish $out -Output $OutputRoot -Wix $wix
    }
} finally {Pop-Location}

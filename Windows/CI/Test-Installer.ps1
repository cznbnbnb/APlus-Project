#requires -Version 7.0
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted') {
    throw 'MSI tests install and remove APlus Project. Only run on disposable GitHub-hosted Windows runners.'
}
$dist = Resolve-Path Windows\Dist
$version = ([xml](Get-Content -Raw Windows\APlus.csproj)).Project.PropertyGroup.Version
$base = "$dist\APlus-Project-$version-win-x64"
$installed = "$env:LOCALAPPDATA\Programs\APlus Project"
if (Test-Path -LiteralPath $installed) { throw 'Unexpected existing installation.' }
$env:APLUS_PROJECT_HOME = "$env:RUNNER_TEMP\APlus test library"
$null = New-Item -ItemType Directory -Path $env:APLUS_PROJECT_HOME
$sample = Get-ChildItem Shared\Fixtures\*.aproj | Select-Object -First 1
$project = Join-Path $env:APLUS_PROJECT_HOME '保留测试.aproj'
Copy-Item -LiteralPath $sample.FullName -Destination $project

function Invoke-Installer([string]$action, [string]$package, [string]$label) {
    Write-Host "MSI $label"
    $log = "$env:RUNNER_TEMP\$label.log"
    $argsList = @($action, ('"{0}"' -f $package), '/qn', '/norestart', '/L*v', ('"{0}"' -f $log))
    $result = Start-Process msiexec.exe -ArgumentList $argsList -Wait -PassThru
    if ($result.ExitCode) {
        Select-String -LiteralPath $log -Pattern 'Return value 3' -Context 10,1 | Select-Object -First 2
        throw "MSI $label failed ($($result.ExitCode))"
    }
}
function Test-Application([string]$folder) {
    $payload = "$dist\APlus Project"
    foreach ($file in Get-ChildItem -LiteralPath $payload -File -Recurse) {
        $relative = [IO.Path]::GetRelativePath($payload, $file.FullName)
        if ((Get-FileHash -LiteralPath "$folder\$relative").Hash -ne (Get-FileHash -LiteralPath $file.FullName).Hash) {
            throw "Unexpected packaged $relative"
        }
    }
    $actual = & "$folder\aplus-project.exe" --version
    if ($LASTEXITCODE -or $actual -ne "APlus Project $version") { throw "Unexpected version $actual" }
    Write-Host "$actual verified in $folder"
}
# A small, synthetic earlier MSI with the same upgrade code, never uploaded.
$prior = "$env:RUNNER_TEMP\old"
$null = New-Item -ItemType Directory -Path "$prior\payload"
Copy-Item "$dist\APlus Project\APlus Project.exe" "$prior\payload"
Set-Content "$prior\payload\obsolete.txt" 'test'
$env:DOTNET_ROLL_FORWARD = 'Major'
.\Windows\Setup\package.ps1 -Publish "$prior\payload" -Output $prior -Version 1.0.0 -Wix .\.tools\wix\wix.exe
Invoke-Installer /i "$prior\APlus-Project-1.0.0-win-x64.msi" previous
if (!(Test-Path "$installed\obsolete.txt")) { throw 'Test fixture missing.' }
Invoke-Installer /i "$base.msi" upgrade
if (Test-Path "$installed\obsolete.txt") { throw 'Previous MSI still installed.' }
Test-Application $installed
$shortcut = Join-Path ([Environment]::GetFolderPath('Programs')) 'APlus Project.lnk'
if (!(Test-Path $shortcut)) { throw 'Start menu shortcut missing after upgrade.' }
python -S -X utf8 -B Windows/Tests/release_scenarios.py --distribution $installed
if ($LASTEXITCODE) { throw 'Installed application tests failed.' }
Invoke-Installer /x "$base.msi" remove
if ((Test-Path "$installed\APlus Project.exe") -or (Test-Path $shortcut)) { throw 'Uninstall did not remove application.' }
Invoke-Installer /i "$base.msi" fresh
Test-Application $installed
Invoke-Installer /x "$base.msi" cleanup
if ((Get-FileHash $project).Hash -ne (Get-FileHash $sample.FullName).Hash) { throw 'Project data changed.' }
[IO.Compression.ZipFile]::ExtractToDirectory("$base-portable.zip", "$env:RUNNER_TEMP\便携 测试")
Test-Application "$env:RUNNER_TEMP\便携 测试\APlus Project"

param(
    [Parameter(Mandatory)][string]$Publish,
    [Parameter(Mandatory)][string]$Output,
    [string]$Version = ([xml](Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot '../APlus.csproj'))).Project.PropertyGroup.Version,
    [string]$Wix = 'wix.exe'
)
$ErrorActionPreference='Stop'
$Publish=(Resolve-Path -LiteralPath $Publish).Path
$Output=[IO.Path]::GetFullPath($Output)
$null=New-Item -ItemType Directory -Path $Output -Force
$stage=Join-Path $PSScriptRoot "obj"
$null=New-Item -ItemType Directory -Path $stage -Force
function Get-StableId([string]$key) {
    $bytes=[Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes("APlus Windows 2/"+$key.ToLowerInvariant()))
    return ([Guid]::new([byte[]]$bytes[0..15])).ToString()
}
function Get-XmlValue([string]$value){return [Security.SecurityElement]::Escape($value)}
$ids=[Collections.Generic.List[string]]::new()
function Write-DirectoryEntries([string]$folder) {
    foreach ($file in Get-ChildItem -LiteralPath $folder -File | Sort-Object Name) {
        $key=[IO.Path]::GetRelativePath($Publish,$file.FullName)
        $guid=Get-StableId $key
        $id='C'+$guid.Replace('-','')
        $ids.Add($id)
        $path=Get-XmlValue $file.FullName
        $fileid=if($key -eq 'APlus Project.exe'){'APlusApp'}else{'File'+$id}
        @"
        <Component Id="$id" Guid="$guid">
          <File Id="$fileid" Source="$path" />
          <RegistryValue Root="HKCU" Key="Software\APlus Project\Components" Name="$id" Type="integer" Value="1" KeyPath="yes" />
        </Component>
"@
    }
    foreach ($child in Get-ChildItem -LiteralPath $folder -Directory | Sort-Object Name) {
        $id='D'+(Get-StableId ([IO.Path]::GetRelativePath($Publish,$child.FullName))).Replace('-','')
        '<Directory Id="'+$id+'" Name="'+(Get-XmlValue $child.Name)+'">'
        Write-DirectoryEntries $child.FullName
        '</Directory>'
    }
}
$tree=(Write-DirectoryEntries $Publish) -join [Environment]::NewLine
$refs=($ids | ForEach-Object { '<ComponentRef Id="'+$_+'"/>' }) -join [Environment]::NewLine
$source=Join-Path $stage 'APlus.wxs'
$banner=Join-Path $stage 'Setup.bmp'
& (Join-Path $PSScriptRoot 'banner.ps1') -Output $banner
$banner=Get-XmlValue $banner
& (Join-Path $PSScriptRoot 'feedback.cmd')
if ($LASTEXITCODE -ne 0) { throw 'Failed to build the installer UI with the Visual C++ x64 tools.' }
$feedback=Get-XmlValue (Join-Path $stage 'Feedback.dll')
$icon=Get-XmlValue (Join-Path (Split-Path $PSScriptRoot) '../Shared/APlusProject.ico')
@"
<Wix xmlns="http://wixtoolset.org/schemas/v4/wxs">
  <Package Name="APlus Project" Manufacturer="APlus Project" Version="$Version" Language="2052" Codepage="936" UpgradeCode="2F47A48B-76A2-4B23-9EE0-86B0238701CC" Scope="perUser">
    <MajorUpgrade AllowSameVersionUpgrades="yes" DowngradeErrorMessage="已安装更高版本的 APlus Project。请使用最新版安装程序。" />
    <MediaTemplate EmbedCab="yes" CompressionLevel="medium" />
    <Icon Id="App.ico" SourceFile="$icon" />
    <Property Id="ARPPRODUCTICON" Value="App.ico"/>
    <Binary Id="PlanBanner" SourceFile="$banner"/>
    <Binary Id="FeedbackAction" SourceFile="$feedback"/>
    <CustomAction Id="CheckDestination" BinaryRef="FeedbackAction" DllEntry="CheckDestination" Execute="immediate" Return="check"/>
    <CustomAction Id="ReadCleanupNotice" BinaryRef="FeedbackAction" DllEntry="ReadCleanupNotice" Execute="immediate" Return="check"/>
    <UI><EmbeddedUI Id="Feedback" SupportBasicUI="yes" SourceFile="$feedback" /></UI>
    <CustomAction Id="SetRemoveVerb" Property="SetupVerb" Value="卸载"/>
    <CustomAction Id="SetRepairVerb" Property="SetupVerb" Value="修复"/>
    <InstallUISequence>
      <Custom Action="SetRemoveVerb" Before="PlanProgress" Condition="Installed AND REMOVE~=&quot;ALL&quot;"/>
      <Custom Action="SetRepairVerb" Before="SetRemoveVerb" Condition="Installed AND REINSTALL"/>
      <Custom Action="ReadCleanupNotice" After="ExecuteAction" Condition="CleanupSignal"/>
    </InstallUISequence>
    <Property Id="PREVIOUSLOCATION" Secure="yes">
      <RegistrySearch Id="ReadPreviousLocation" Root="HKCU" Key="Software\APlus Project" Name="InstallLocation" Type="raw" Bitness="always64"/>
    </Property>
    <Property Id="INSTALLDIR" Secure="yes"/>
    <SetProperty Id="INSTALLDIR" Value="[PREVIOUSLOCATION]" Before="CostInitialize" Sequence="both" Condition="PREVIOUSLOCATION AND NOT INSTALLDIR"/>
    <SetProperty Id="ARPINSTALLLOCATION" Value="[INSTALLDIR]" After="CostFinalize" Sequence="execute"/>
    <CustomAction Id="LaunchProject" FileRef="APlusApp" ExeCommand="" Return="asyncNoWait" Impersonate="yes"/>
    <?include Dialogs.wxi?>
    <StandardDirectory Id="LocalAppDataFolder">
      <Directory Id="ProgramsRoot" Name="Programs">
        <Directory Id="INSTALLDIR" Name="APlus Project">
          $tree
          <Component Id="APlusIntegration" Guid="55228BD1-A509-4470-B364-C0051C66AA6A">
            <RegistryValue Root="HKCU" Key="Software\Classes\APlus.Project" Type="string" Value="APlus Project" KeyPath="yes" />
            <RegistryValue Root="HKCU" Key="Software\APlus Project" Name="InstallLocation" Type="string" Value="[INSTALLDIR]"/>
            <RegistryValue Root="HKCU" Key="Software\Classes\APlus.Project\DefaultIcon" Type="string" Value="&quot;[#APlusApp]&quot;,0"/>
            <RegistryValue Root="HKCU" Key="Software\Classes\APlus.Project\shell\open\command" Type="string" Value="&quot;[#APlusApp]&quot; &quot;%1&quot;"/>
            <RegistryValue Root="HKCU" Key="Software\Classes\.aproj\OpenWithProgids" Name="APlus.Project" Type="string" Value="" />
            <RegistryValue Root="HKCU" Key="Software\Classes\Applications\APlus Project.exe\shell\open\command" Type="string" Value="&quot;[#APlusApp]&quot; &quot;%1&quot;"/>
            <RegistryValue Root="HKCU" Key="Software\Classes\Applications\APlus Project.exe\SupportedTypes" Name=".aproj" Type="string" Value=""/>
            <Shortcut Id="LaunchAPlus" Directory="ProgramMenuFolder" Name="APlus Project" Target="[#APlusApp]" WorkingDirectory="INSTALLDIR" Icon="App.ico"/>
          </Component>
        </Directory>
      </Directory>
    </StandardDirectory>
    <StandardDirectory Id="ProgramMenuFolder" />
    <Feature Id="Main" Title="APlus Project" Level="1">
      <ComponentRef Id="APlusIntegration" />
      $refs
    </Feature>
  </Package>
</Wix>
"@ | Set-Content -LiteralPath $source -Encoding utf8
$msi=Join-Path $Output "APlus-Project-$Version-win-x64.msi"
& $Wix build $source -I $PSScriptRoot -arch x64 -intermediateFolder $stage -pdbtype none -o $msi
if($LASTEXITCODE -ne 0){throw 'MSI build failed'}
& (Join-Path $PSScriptRoot 'verify.ps1') -Msi $msi
$zip=Join-Path $Output "APlus-Project-$Version-win-x64-portable.zip"
$temp=Join-Path $stage "$([guid]::NewGuid()).zip"
[IO.Compression.ZipFile]::CreateFromDirectory($Publish,$temp,[IO.Compression.CompressionLevel]::Optimal,$true)
Move-Item -LiteralPath $temp -Destination $zip -Force
Get-FileHash -LiteralPath $msi,$zip | ForEach-Object {$_.Hash.ToLowerInvariant()+'  '+[IO.Path]::GetFileName($_.Path)} | Set-Content -LiteralPath (Join-Path $Output "SHA256.txt") -Encoding ascii

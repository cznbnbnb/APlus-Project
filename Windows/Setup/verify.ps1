param([Parameter(Mandatory)][string]$Msi)
$ErrorActionPreference='Stop'
$path=(Resolve-Path -LiteralPath $Msi).Path
$installer=New-Object -ComObject WindowsInstaller.Installer
$database=$installer.OpenDatabase($path,0)

function Assert-InstallerRow([string]$Table,[string]$Condition) {
    $view=$database.OpenView("SELECT * FROM $Table WHERE $Condition")
    try {
        $view.Execute()
        if ($null -eq $view.Fetch()) { throw "MSI does not contain $Table row matching $Condition" }
    } finally { $view.Close() }
}

# Check the compiled tables, not just the authoring source. In particular,
# setting a REINSTALL property after costing can report success without repair.
Assert-InstallerRow Control "Dialog_='PlanInstall' AND Type='PathEdit' AND Property='INSTALLDIR'"
Assert-InstallerRow ControlEvent "Dialog_='PlanInstall' AND Event='SetTargetPath' AND Argument='INSTALLDIR'"
Assert-InstallerRow ControlEvent "Dialog_='PlanInstall' AND Event='SpawnDialog' AND Argument='PlanBrowse'"
Assert-InstallerRow ControlEvent "Dialog_='PlanManage' AND Control_='Repair' AND Event='ReinstallMode' AND Argument='amus'"
Assert-InstallerRow ControlEvent "Dialog_='PlanManage' AND Control_='Repair' AND Event='Reinstall' AND Argument='ALL'"
Assert-InstallerRow ControlEvent "Dialog_='PlanManage' AND Control_='Launch' AND Event='DoAction' AND Argument='LaunchProject'"
Assert-InstallerRow InstallUISequence "Action='PlanManage'"
Assert-InstallerRow InstallUISequence "Action='PlanDone' AND Sequence=-1"
Assert-InstallerRow InstallUISequence "Action='PlanFailed' AND Sequence=-3"
Assert-InstallerRow MsiEmbeddedUI "Attributes=3"
Write-Host 'MSI folder, maintenance, repair, completion and error UI checks passed.'

# The restore-point decision must run after the user's choice and before
# ExecuteAction starts the installer transaction. Never execute the MSI.
Assert-InstallerRow Control "Dialog_='PlanInstall' AND Type='CheckBox' AND Property='RequestRestorePoint'"
Assert-InstallerRow ControlCondition "Dialog_='PlanInstall' AND Control_='RestorePoint' AND Action='Hide'"
Assert-InstallerRow Control "Dialog_='PlanProgress' AND Control='RestoreWait'"
Assert-InstallerRow CustomAction "Action='SetMSIFASTINSTALL' AND Type=51 AND Source='MSIFASTINSTALL' AND Target='1'"
Assert-InstallerRow ActionText "Action='InstallFiles'"

function Get-UpdateStep([string]$Name) {
    $view=$database.OpenView("SELECT * FROM InstallUISequence WHERE Action='$Name'")
    try {
        $null=$view.Execute()
        $row=$view.Fetch()
        if(!$row){throw "Missing installer UI action $Name"}
        return @{ Condition=$row.StringData(2); Position=$row.IntegerData(3) }
    } finally { $null=$view.Close() }
}
$fast=Get-UpdateStep 'SetMSIFASTINSTALL'
if ($fast.Position -le (Get-UpdateStep 'PlanInstall').Position -or
    $fast.Position -ge (Get-UpdateStep 'ExecuteAction').Position) {throw 'Invalid upgrade action order'}

# Evaluate the compiled condition using Windows Installer in an isolated
# session. Only the type 51 property setter is dispatched.
$installer.UILevel=2
$session=$installer.OpenPackage($path,1)
$session.Property('UILevel')='5'
function Assert-UpgradeOption([string]$Case,[bool]$Expected) {
    $result=$session.EvaluateCondition($fast.Condition)
    if($result -ne [int]$Expected){throw "Unexpected MSIFASTINSTALL decision for $Case ($result)"}
}
Assert-UpgradeOption 'fresh install' $false
$session.Property('WIX_UPGRADE_DETECTED')='{11111111-2222-3333-4444-555555555555}'
Assert-UpgradeOption 'interactive upgrade' $true
foreach($key in 'RequestRestorePoint','Installed','REINSTALL','REMOVE','RESUME','PATCH','Preselected','MSIFASTINSTALL'){
    $session.Property($key)=if($key -eq 'MSIFASTINSTALL'){'0'}else{'1'}
    Assert-UpgradeOption $key $false
    $session.Property($key)=''
}
$session.Property('UILevel')='2'
Assert-UpgradeOption 'silent' $false
$session.Property('UILevel')='5'
Assert-UpgradeOption 'default after unchecking' $true
if($session.DoAction('SetMSIFASTINSTALL') -ne 1 -or $session.Property('MSIFASTINSTALL') -ne '1' -or
    $session.Property('DISABLEROLLBACK')){throw 'Expected only the system snapshot to be skipped'}
Write-Host 'MSI upgrade, restore-point choice, maintenance and caller overrides passed.'

param([Parameter(Mandatory)][string]$Msi)
$ErrorActionPreference='Stop'
$database=(New-Object -ComObject WindowsInstaller.Installer).OpenDatabase((Resolve-Path -LiteralPath $Msi).Path,0)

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

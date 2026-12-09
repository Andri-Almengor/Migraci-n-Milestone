# Responsibility: WPF bindings, safe file selection and worker lifecycle.
# The desktop is a shell around existing modules; production adapters stay blocked.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Start-MigrationDesktop {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root,[switch]$SmokeTest)

    Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase,System.Windows.Forms
    $xamlPath = Join-Path $Root 'src/ui/MainWindow.xaml'
    $xml = New-Object System.Xml.XmlDocument
    $xml.XmlResolver = $null
    $xml.Load($xamlPath)
    $reader = New-Object System.Xml.XmlNodeReader($xml)
    try { $window = [Windows.Markup.XamlReader]::Load($reader) }
    finally { $reader.Dispose() }

    $controls = @{}
    foreach ($name in @('Workspace','BrowseWorkspace','Pages','InventoryRole','InventorySql','RunInventory','AdvancedConsole',
        'Operation','OriginProfile','DestinationProfile','SourceInstaller','TargetInstaller','BrowseOrigin','BrowseDestination',
        'BrowseSource','BrowseTarget','RunPlan','PackageFolder','BrowsePackage','BackupConsole','LabConsole','VerifyPackage',
        'PrepareDestination','UpgradeConsole','SwapConsole','PlanFile','BrowsePlan','WorkflowMode','CreateWorkflow',
        'WorkflowFolder','BrowseWorkflow','LoadWorkflow','WorkflowConsole','WorkflowProgress','WorkflowStatus',
        'LabCoordinatorConsole','LabCoordinatorFolder','BrowseLabCoordinator','LoadLabCoordinator','LabCoordinatorProgress','LabCoordinatorStatus',
        'OpenReport','Output','Busy','Status')) {
        $controls[$name] = $window.FindName($name)
        if ($null -eq $controls[$name]) { throw "Missing desktop control: $name" }
    }
    if ($SmokeTest) { $window.Close(); Write-Output 'WPF desktop controls loaded.'; return }

    $state = @{ worker = $null; pending = $null; task = $null; lastFolder = $null; console = $null }
    $timer = New-Object Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(250)
    $taskPath = Join-Path $Root 'src/ui/DesktopTasks.ps1'
    $entryPath = Join-Path $Root 'Start-Migration.ps1'
    $powershell = Join-Path $PSHOME 'powershell.exe'

    $showError = {
        param([string]$Message)
        $controls.Output.Text = $Message
        $controls.Status.Text = 'Error. Revise los datos y el informe local.'
    }.GetNewClosure()
    $pickFile = {
        param([string]$Control,[string]$Filter)
        $dialog = New-Object Microsoft.Win32.OpenFileDialog
        $dialog.Filter = $Filter
        $dialog.CheckFileExists = $true
        if ($dialog.ShowDialog($window) -eq $true) { $controls[$Control].Text = $dialog.FileName }
    }.GetNewClosure()
    $pickFolder = {
        param([string]$Control)
        $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
        try {
            $dialog.ShowNewFolderButton = $false
            if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { $controls[$Control].Text = $dialog.SelectedPath }
        }
        finally { $dialog.Dispose() }
    }.GetNewClosure()
    $startTask = {
        param([string]$Task,[hashtable]$Data)
        if ($state.worker -or $state.console) { return }
        $controls.OpenReport.IsEnabled = $false
        $state.lastFolder = $null
        $controls.Pages.IsEnabled = $false
        $controls.Workspace.IsEnabled = $false
        $controls.BrowseWorkspace.IsEnabled = $false
        $controls.Busy.IsIndeterminate = $true
        $controls.Status.Text = 'Procesando...'
        $controls.Output.Text = 'Operacion en curso. No cierre la aplicacion.'
        try {
            $state.worker = [PowerShell]::Create()
            $null = $state.worker.AddCommand($taskPath).AddParameter('Root',$Root).AddParameter('Task',$Task).AddParameter('InputData',$Data)
            $state.task = $Task
            $state.pending = $state.worker.BeginInvoke()
            $timer.Start()
        }
        catch {
            if ($state.worker) { $state.worker.Dispose() }
            $state.worker = $null
            $state.pending = $null
            $controls.Pages.IsEnabled = $true
            $controls.Workspace.IsEnabled = $true
            $controls.BrowseWorkspace.IsEnabled = $true
            $controls.Busy.IsIndeterminate = $false
            & $showError 'No se pudo iniciar la operacion.'
        }
    }.GetNewClosure()
    $startConsole = {
        param([string]$Mode)
        if ($state.worker -or $state.console) { return }
        # Only static, allowlisted mode arguments. Paths and secrets are requested
        # inside the child console; never interpolate user-controlled shell text.
        if ($Mode -notin @('Backup','LabRestore','Workflow','UpgradeAssessment','RoleSwapAssessment','LabCoordinator','Menu')) { return }
        try {
            $args = '-NoProfile -File "' + $entryPath + '"'
            if ($Mode -ne 'Menu') { $args += ' -Mode ' + $Mode }
            $state.console = Start-Process -FilePath $powershell -ArgumentList $args -PassThru
            $controls.Pages.IsEnabled = $false
            $controls.Workspace.IsEnabled = $false
            $controls.BrowseWorkspace.IsEnabled = $false
            $controls.OpenReport.IsEnabled = $false
            $controls.Busy.IsIndeterminate = $true
            $controls.Status.Text = 'Consola abierta. Complete o cancele sus pasos manuales.'
            $timer.Start()
        }
        catch { & $showError 'No se pudo abrir la consola.' }
    }.GetNewClosure()

    $timer.Add_Tick({
        if ($state.console) {
            if (-not $state.console.HasExited) { return }
            $code = $state.console.ExitCode
            $state.console.Dispose()
            $state.console = $null
            $controls.Output.Text = "Consola cerrada (codigo $code). Revise sus resultados; no se confirma exito por cierre."
        }
        elseif ($state.worker) {
            if (-not $state.pending.IsCompleted) { return }
            try {
                $result = @($state.worker.EndInvoke($state.pending))
                if ($state.worker.HadErrors -or $result.Count -ne 1) { throw 'Unexpected worker result.' }
                $item = $result[0]
                $state.lastFolder = $item.folder
                $controls.OpenReport.IsEnabled = $true
                $controls.Output.Text = "$($item.status)" + [Environment]::NewLine + "$($item.folder)" + [Environment]::NewLine + "$($item.message)"
                if ($state.task -eq 'Inventory') {
                    if ($controls.InventoryRole.SelectedItem.Tag -eq 'Origin') { $controls.OriginProfile.Text = $item.path }
                    else { $controls.DestinationProfile.Text = $item.path }
                }
                if ($state.task -eq 'Plan') { $controls.PlanFile.Text = $item.path }
                if ($item.PSObject.Properties['labSummary']) {
                    $labSummary = $item.labSummary
                    $controls.LabCoordinatorFolder.Text = $item.folder
                    $labDone = @($labSummary.steps | Where-Object status -eq 'reviewed').Count
                    $controls.LabCoordinatorProgress.Value = 100.0 * $labDone / @($labSummary.steps).Count
                    $controls.LabCoordinatorStatus.Text = "$labDone / $(@($labSummary.steps).Count) | $($labSummary.status)"
                    if ($labSummary.nextStep) { $controls.LabCoordinatorStatus.Text += " | Siguiente: $($labSummary.nextStep.title)" }
                }
                if ($item.PSObject.Properties['summary']) {
                    $summary = $item.summary
                    $controls.WorkflowFolder.Text = $item.folder
                    $done = @($summary.steps | Where-Object status -in @('reviewed','simulated')).Count
                    $controls.WorkflowProgress.Value = 100.0 * $done / @($summary.steps).Count
                    $controls.WorkflowStatus.Text = "$($summary.mode) | Revision $($summary.revision) | $done / $(@($summary.steps).Count) | $($summary.status)"
                    if ($summary.nextStep) { $controls.WorkflowStatus.Text += " | Siguiente: $($summary.nextStep.title)" }
                }
            }
            catch {
                # Do not expose raw SQL/API messages that might contain credentials.
                & $showError ("Operacion no completada. Tipo de error: " + $_.Exception.GetType().Name)
            }
            finally {
                $state.worker.Dispose()
                $state.worker = $null
                $state.pending = $null
            }
        }
        $timer.Stop()
        $controls.Pages.IsEnabled = $true
        $controls.Workspace.IsEnabled = $true
        $controls.BrowseWorkspace.IsEnabled = $true
        $controls.OpenReport.IsEnabled = [bool]$state.lastFolder
        $controls.Busy.IsIndeterminate = $false
        if ($controls.Status.Text -notlike 'Error*') { $controls.Status.Text = 'Listo. Produccion bloqueada.' }
    }.GetNewClosure())

    $controls.BrowseWorkspace.Add_Click({ & $pickFolder 'Workspace' }.GetNewClosure())
    $controls.BrowseOrigin.Add_Click({ & $pickFile 'OriginProfile' 'JSON (*.json)|*.json' }.GetNewClosure())
    $controls.BrowseDestination.Add_Click({ & $pickFile 'DestinationProfile' 'JSON (*.json)|*.json' }.GetNewClosure())
    $controls.BrowseSource.Add_Click({ & $pickFile 'SourceInstaller' 'Instaladores (*.exe;*.msi;*.iso)|*.exe;*.msi;*.iso' }.GetNewClosure())
    $controls.BrowseTarget.Add_Click({ & $pickFile 'TargetInstaller' 'Instaladores (*.exe;*.msi;*.iso)|*.exe;*.msi;*.iso' }.GetNewClosure())
    $controls.BrowsePackage.Add_Click({ & $pickFolder 'PackageFolder' }.GetNewClosure())
    $controls.BrowsePlan.Add_Click({ & $pickFile 'PlanFile' 'JSON (*.json)|*.json' }.GetNewClosure())
    $controls.BrowseWorkflow.Add_Click({ & $pickFolder 'WorkflowFolder' }.GetNewClosure())
    $controls.RunInventory.Add_Click({ & $startTask 'Inventory' @{ workspace=$controls.Workspace.Text; role=[string]$controls.InventoryRole.SelectedItem.Tag; sql=$controls.InventorySql.Text } }.GetNewClosure())
    $controls.RunPlan.Add_Click({ & $startTask 'Plan' @{ workspace=$controls.Workspace.Text; origin=$controls.OriginProfile.Text; destination=$controls.DestinationProfile.Text; source=$controls.SourceInstaller.Text; target=$controls.TargetInstaller.Text; operation=[string]$controls.Operation.SelectedItem.Tag } }.GetNewClosure())
    $controls.VerifyPackage.Add_Click({ & $startTask 'Verify' @{ package=$controls.PackageFolder.Text } }.GetNewClosure())
    $controls.PrepareDestination.Add_Click({ & $startTask 'Prepare' @{ workspace=$controls.Workspace.Text; package=$controls.PackageFolder.Text; destination=$controls.DestinationProfile.Text; source=$controls.SourceInstaller.Text } }.GetNewClosure())
    $controls.CreateWorkflow.Add_Click({ & $startTask 'CreateWorkflow' @{ workspace=$controls.Workspace.Text; plan=$controls.PlanFile.Text; mode=[string]$controls.WorkflowMode.SelectedItem.Tag } }.GetNewClosure())
    $controls.LoadWorkflow.Add_Click({ & $startTask 'LoadWorkflow' @{ folder=$controls.WorkflowFolder.Text } }.GetNewClosure())
    $controls.AdvancedConsole.Add_Click({ & $startConsole 'Menu' }.GetNewClosure())
    $controls.BackupConsole.Add_Click({ & $startConsole 'Backup' }.GetNewClosure())
    $controls.LabConsole.Add_Click({ & $startConsole 'LabRestore' }.GetNewClosure())
    $controls.UpgradeConsole.Add_Click({ & $startConsole 'UpgradeAssessment' }.GetNewClosure())
    $controls.SwapConsole.Add_Click({ & $startConsole 'RoleSwapAssessment' }.GetNewClosure())
    $controls.WorkflowConsole.Add_Click({ & $startConsole 'Workflow' }.GetNewClosure())
    $controls.BrowseLabCoordinator.Add_Click({ & $pickFolder 'LabCoordinatorFolder' }.GetNewClosure())
    $controls.LoadLabCoordinator.Add_Click({ & $startTask 'LoadLabCoordinator' @{ folder=$controls.LabCoordinatorFolder.Text } }.GetNewClosure())
    $controls.LabCoordinatorConsole.Add_Click({ & $startConsole 'LabCoordinator' }.GetNewClosure())
    $controls.OpenReport.Add_Click({
        if ($state.lastFolder -and (Test-Path -LiteralPath $state.lastFolder -PathType Container)) {
            Invoke-Item -LiteralPath $state.lastFolder
        }
    }.GetNewClosure())
    $window.Add_Closing({
        param($sender,$eventArgs)
        if ($state.worker -or $state.console) {
            $eventArgs.Cancel = $true
            $controls.Status.Text = 'Complete o cierre la operacion activa antes de salir.'
        }
    }.GetNewClosure())
    try { $null = $window.ShowDialog() }
    finally { $timer.Stop() }
}
Export-ModuleMember -Function Start-MigrationDesktop

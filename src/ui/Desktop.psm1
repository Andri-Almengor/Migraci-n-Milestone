# Responsibility: WPF bindings, safe file selection and worker lifecycle.
# The desktop is a shell around existing modules; production adapters stay blocked.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Start-MigrationDesktop {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root,[switch]$SmokeTest,[switch]$InteractionTest)

    Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase,System.Windows.Forms
    $xamlPath = Join-Path $Root 'src/ui/MainWindow.xaml'
    $xml = New-Object System.Xml.XmlDocument
    $xml.XmlResolver = $null
    $xml.Load($xamlPath)
    $reader = New-Object System.Xml.XmlNodeReader($xml)
    try { $window = [Windows.Markup.XamlReader]::Load($reader) }
    finally { $reader.Dispose() }

    $controls = @{}
    foreach ($name in @('Workspace','BrowseWorkspace','Pages','InventoryRole','InventorySql','InventoryGateway','InventoryToken','RunInventory','AdvancedConsole',
        'Operation','OriginProfile','DestinationProfile','SourceInstaller','TargetInstaller','BrowseOrigin','BrowseDestination',
        'BrowseSource','BrowseTarget','RunPlan','PackageFolder','BrowsePackage','BackupConsole','LabConsole','VerifyPackage',
        'BackupSql','LoadBackupDatabases','BackupSqlIdentity','BackupDatabases','BackupExcluded','BrowseBackupCnf','BackupCnf','ReviewBackupInputs','BackupInputStatus','BackupConfirmation','CreateBackup','BackupProgress',
        'PrepareDestination','UpgradeConsole','SwapConsole','UpgradeEdition','UpgradeFrom','UpgradeTo','UpgradeWindows','UpgradeSql','UpgradeRuntimes','AssessUpgrade','BrowseUpgradeProfile','UpgradeProfile','UpgradeSourceBuild','UpgradeTargetBuild','UpgradeReviewState','UpgradeComponents','UpgradeReviewIssues',
        'SwapAfter','BrowseSwapAfter','LoadSwapRecorders','SwapOld','SwapNew','SwapHistory','SwapConfirmation','AssessSwap','PlanFile','BrowsePlan','WorkflowMode','CreateWorkflow',
        'WorkflowFolder','BrowseWorkflow','LoadWorkflow','WorkflowConsole','WorkflowProgress','WorkflowStatus',
        'WorkflowSteps','WorkflowAction','WorkflowEvidence','BrowseWorkflowEvidence','WorkflowConfirmation','ApplyWorkflowAction',
        'LabCoordinatorConsole','LabCoordinatorFolder','BrowseLabCoordinator','LoadLabCoordinator','LabCoordinatorProgress','LabCoordinatorStatus',
        'LabManifestHash','LabInstallerHash','LabCreateConfirmation','CreateLabCoordinator','LabSteps','LabNextInfo','LabAfter','BrowseLabAfter','LabEvidence','BrowseLabEvidence','LabActionConfirmation','RunLabSafeStep','ReviewLabStep','AbandonLab','LabDiscover','LabInstall','LabRestorePreflight','LabTemplateInfo','LabArguments','LabArgumentsHash','BrowseLabArguments','LabLicense','BrowseLabLicense','LabSql','LabSqlName','LabPreflight','LabPreflightHash','LabBinding','LabBindingHash','BrowseLabPreflight','BrowseLabBinding','LabRestore',
        'FunctionalContext','FunctionalEvidenceFolder','BrowseFunctionalEvidence','FunctionalDraftFile','BrowseFunctionalDraft','LoadFunctional','FunctionalOperator','FunctionalCounts','FunctionalChecks','FunctionalInstruction','FunctionalResult','FunctionalFile','BrowseFunctionalFile','FunctionalHash','ApplyFunctional','FunctionalConfirmation','SaveFunctional',
        'MoveProfile','BrowseMoveProfile','MoveSource','MoveTarget','MoveBatchSize','MovePlan','MoveFolder','BrowseMoveFolder','MoveHash','MoveStatus','MoveState','MoveProgress','MoveHardware','MoveConfirmation','MoveBegin','MoveTemplate','MoveReview','BrowseMoveReview','MoveEvidence','BrowseMoveEvidence','MoveRecord','MoveTemplatePath','MoveReconcile','MoveReconcileState','MoveReconcileRows',
        'MoveLoadReview','MoveOperator','MoveReviewCounts','MoveChecks','MoveInstruction','MoveCheckResult','MoveAttachment','MoveAttach','MoveAttachmentHash','MoveApplyCheck','MoveSaveReview','MoveSaveConfirmation','MoveHistoryPreLoad','MoveHistoryPostLoad','MoveHistoryPreAssess','MoveHistoryPostAssess','MoveHistoryState','MoveHistoryComparison',
        'PilotGateway','PilotBrowse','PilotFile','PilotLoad','PilotSavedHash','PilotHash','PilotToken','PilotConfirmation','PilotSubmit','PilotObserve','PilotState','PilotProgress','PilotDetail',
        'DashLab','BrowseDashLab','DashFunctional','BrowseDashFunctional','DashFunctionalEvidence','BrowseDashFunctionalEvidence','DashMove','BrowseDashMove','DashProfile','BrowseDashProfile','DashHistory','BrowseDashHistory','DashHistoryEvidence','BrowseDashHistoryEvidence','DashInventory','DashPlan','DashBackup','DashPrepare','DashWorkflow','DashLabNav','DashFunctionalNav','DashMoveNav','DashHash','DashCopy','DashRefresh','DashAudit','DashStatus','DashRows','DashBlockers','DashReport',
        'CutA','BrowseCutA','CutB','BrowseCutB','CutPackage','BrowseCutPackage','CutManifest','CutManagement','CutRecording','CutOld','CutFolder','BrowseCutFolder','CutHash','CutNew','CutReview','BrowseCutReview','CutEvidence','BrowseCutEvidence','CutCopy','CutPlan','CutConfirmation','CutStatus','CutBegin','CutObserve','CutState','CutObservation','CutIssues','CutTemplate','CutLoad','CutTemplatePath','CutOperator','CutCounts','CutChecks','CutInstruction','CutCheckResult','CutAttach','CutAttachment','CutApply','CutSaveConfirmation','CutSave','CutRecord','DashCutNav',
        'UpgradeReviewHash','UpPostFile','BrowseUpPostFile','UpPostHash','UpPostAfter','BrowseUpPostAfter','UpPostResults','BrowseUpPostResults','UpPostEvidence','BrowseUpPostEvidence','UpPostConfirm','UpPostObserve','UpPostAssess','UpPostStatus','UpPostRows','UpPostIssues',
        'AssistA','AssistB','AssistOperator','AssistFolder','BrowseAssistFolder','AssistHash','AssistEvidence','BrowseAssistEvidence','AssistPackage','BrowseAssistPackage','AssistManifest','DashAssistNav','AssistPlan','AssistStatus','AssistState','AssistProgress','AssistRows','AssistInstruction','AssistNavigate','AssistConfirm','AssistBegin','AssistResult','AssistRecord','AssistCopy','AssistVerify','AssistCopyResult',
        'AssistPlanConfirm','AssistCopyConfirm','AssistRecordConfirm','PageAssist','PageInventory','PagePlan','PageBackup','PagePrepare','PageWorkflow','PageLab','PageFunctional','PageCut','PageMove','PageAudit',
        'OpenReport','Output','Busy','Status')) {
        $controls[$name] = $window.FindName($name)
        if ($null -eq $controls[$name]) { throw "Missing desktop control: $name" }
    }
    $state = @{ worker = $null; pending = $null; task = $null; lastFolder = $null; console = $null; token = $null
        workflowSummary = $null; workflowFolder = $null; recorderSelection = $null; labSummary = $null; labFolder = $null; backupSelection = $null; backupInputs = $null; functionalDraft = $null; functionalFolder = $null; functionalAttachment = $null; moveDraft = $null; moveAttachment = $null; moveReviewKind = 'batch'; cutDraft=$null; cutAttachment=$null; assistNext=$null }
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
            $dialog.ShowNewFolderButton = ($Control -eq 'Workspace')
            if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { $controls[$Control].Text = $dialog.SelectedPath }
        }
        finally { $dialog.Dispose() }
    }.GetNewClosure()
    $startTask = {
        param([string]$Task,[hashtable]$Data)
        if ($state.worker -or $state.console) { if ($Data.ContainsKey('token') -and $Data.token) { $Data.token.Dispose() }; return }
        if ($Task -in @('Inventory','Plan','Prepare','CreateWorkflow','AssessUpgrade','AssessSwap','CreateLabCoordinator','CreateBackup','SaveFunctional') -and [string]::IsNullOrWhiteSpace($Data.workspace)) {
            if ($Data.ContainsKey('token') -and $Data.token) { $Data.token.Dispose() }
            & $showError 'Seleccione una ruta local absoluta para la carpeta de trabajo.'
            return
        }
        if ($Data.ContainsKey('token')) { $state.token = $Data.token }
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
            if ($state.token) { $state.token.Dispose(); $state.token = $null }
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

    $clearWorkflowActions = {
        $state.workflowSummary = $null
        $state.workflowFolder = $null
        $controls.WorkflowSteps.ItemsSource = $null
        $controls.WorkflowAction.Items.Clear()
        $controls.WorkflowAction.IsEnabled = $false
        $controls.ApplyWorkflowAction.IsEnabled = $false
        $controls.WorkflowProgress.Value = 0
        $controls.WorkflowStatus.Text = 'Consulte el flujo para habilitar acciones.'
        $controls.WorkflowConfirmation.Clear()
        $controls.WorkflowEvidence.Clear()
    }.GetNewClosure()
    $clearLab = {
        $state.labSummary = $null; $state.labFolder = $null
        $controls.LabSteps.ItemsSource = $null
        $controls.LabCoordinatorProgress.Value = 0
        $controls.LabCoordinatorStatus.Text = 'Consulte el ensayo para habilitar acciones.'
        $controls.LabNextInfo.Text = ''
        $controls.RunLabSafeStep.IsEnabled = $false
        $controls.ReviewLabStep.IsEnabled = $false
        $controls.AbandonLab.IsEnabled = $false
        $controls.LabDiscover.IsEnabled = $false
        $controls.LabInstall.IsEnabled = $false
        $controls.LabRestorePreflight.IsEnabled = $false
        $controls.LabRestore.IsEnabled = $false
        $controls.LabPreflight.Clear()
        $controls.LabPreflightHash.Clear()
        $controls.LabBinding.Clear()
        $controls.LabBindingHash.Clear()
        $controls.LabTemplateInfo.Text = ''
        $controls.LabArguments.Clear()
        $controls.LabArgumentsHash.Clear()
        $controls.LabLicense.Clear()
        $controls.LabSql.Clear()
        $controls.LabSqlName.Clear()
        $controls.LabActionConfirmation.Clear()
        $controls.LabEvidence.Clear()
    }.GetNewClosure()
    $refreshBackup = {
        $controls.CreateBackup.IsEnabled = [bool]($state.backupSelection -and $state.backupInputs -and $controls.BackupDatabases.SelectedItems.Count -gt 0)
    }.GetNewClosure()
    $invalidateBackupSql = {
        $state.backupSelection = $null
        $controls.BackupDatabases.ItemsSource = $null
        $controls.BackupDatabases.IsEnabled = $false
        $controls.BackupSqlIdentity.Text = 'Consulte la instancia SQL.'
        $controls.BackupExcluded.Text = ''
        $controls.BackupConfirmation.Clear()
        & $refreshBackup
    }.GetNewClosure()
    $invalidateBackupInputs = {
        $state.backupInputs = $null
        $controls.BackupInputStatus.Text = 'Revise perfil A y CNF.'
        $controls.BackupConfirmation.Clear()
        & $refreshBackup
    }.GetNewClosure()
    $refreshFunctional = {
        if ($state.functionalDraft) {
            $checks = $state.functionalDraft.checks
            $passed = @($checks | Where-Object result -eq 'passed').Count
            $failed = @($checks | Where-Object result -eq 'failed').Count
            $pending = @($checks | Where-Object result -eq 'not-tested').Count
            $controls.FunctionalCounts.Text = "Total: $($checks.Count) | Aprobadas: $passed | Fallidas: $failed | Pendientes: $pending"
        }
    }.GetNewClosure()
    $clearFunctional = {
        $state.functionalDraft = $null; $state.functionalFolder = $null; $state.functionalAttachment = $null
        $controls.FunctionalChecks.ItemsSource = $null
        $controls.FunctionalContext.Text = 'Sin expediente cargado.'
        $controls.FunctionalCounts.Text = 'Sin comprobaciones.'
        $controls.FunctionalOperator.Clear()
        $controls.FunctionalOperator.IsEnabled = $false
        $controls.FunctionalConfirmation.Clear()
        $controls.SaveFunctional.IsEnabled = $false
        $controls.ApplyFunctional.IsEnabled = $false
        $controls.BrowseFunctionalFile.IsEnabled = $false
        $controls.FunctionalResult.IsEnabled = $false
        $controls.FunctionalInstruction.Text = 'Seleccione una comprobacion.'
        $controls.FunctionalFile.Clear()
        $controls.FunctionalHash.Text = ''
    }.GetNewClosure()
    $refreshMoveReview = {
        if ($state.moveDraft) {
            $checks = @($state.moveDraft.checks)
            $passed = @($checks | Where-Object result -eq 'passed').Count
            $failed = @($checks | Where-Object result -eq 'failed').Count
            $pending = @($checks | Where-Object result -eq 'not-tested').Count
            $controls.MoveReviewCounts.Text = "Total: $($checks.Count) | Aprobadas: $passed | Fallidas: $failed | Pendientes: $pending"
        }
    }.GetNewClosure()
    $clearMoveEditor = {
        $state.moveDraft = $null
        $state.moveReviewKind = 'batch'
        $state.moveAttachment = $null
        $controls.MoveChecks.ItemsSource = $null
        $controls.MoveOperator.Clear()
        $controls.MoveOperator.IsEnabled = $false
        $controls.MoveSaveReview.IsEnabled = $false
        $controls.MoveApplyCheck.IsEnabled = $false
        $controls.MoveAttach.IsEnabled = $false
        $controls.MoveCheckResult.IsEnabled = $false
        $controls.MoveReviewCounts.Text = 'Sin comprobaciones.'
        $controls.MoveInstruction.Text = 'Seleccione una comprobacion.'
        $controls.MoveAttachment.Clear()
        $controls.MoveAttachmentHash.Text = ''
        $controls.MoveSaveConfirmation.Clear()
    }.GetNewClosure()
    $clearMove = {
        & $clearMoveEditor
        $controls.PilotLoad.IsEnabled=$false
        $controls.PilotSubmit.IsEnabled=$false
        $controls.PilotObserve.IsEnabled=$false
        $controls.PilotToken.Clear()
        $controls.PilotConfirmation.Clear()
        $controls.PilotProgress.Value=0
        $controls.PilotDetail.Text=''
        $controls.PilotState.Text='Consulte el diario. No repita un intento incierto.'
        $controls.MoveLoadReview.IsEnabled = $false
        $controls.MoveHistoryPreLoad.IsEnabled = $false
        $controls.MoveHistoryPostLoad.IsEnabled = $false
        $controls.MoveHistoryPreAssess.IsEnabled = $false
        $controls.MoveHistoryPostAssess.IsEnabled = $false
        $controls.MoveHistoryState.Text = ''
        $controls.MoveHistoryComparison.ItemsSource = $null
        $controls.MoveReconcile.IsEnabled = $false
        $controls.MoveReconcileState.Text = ''
        $controls.MoveReconcileRows.ItemsSource = $null
        $controls.MoveBegin.IsEnabled = $false
        $controls.MoveTemplate.IsEnabled = $false
        $controls.MoveRecord.IsEnabled = $false
        $controls.MoveProgress.Value = 0
        $controls.MoveState.Text = 'Consulte nuevamente el diario. No repita una operacion incierta.'
        $controls.MoveHardware.Text = ''
        $controls.MoveTemplatePath.Text = ''
    }.GetNewClosure()
    $clearDashboard = {
        $controls.DashRows.ItemsSource=$null
        $controls.DashStatus.Text='Sin consulta actual. Produccion bloqueada.'
        $controls.DashBlockers.Text=''
        $controls.DashReport.Text=''
    }.GetNewClosure()
    $clearCutDraft={
        $state.cutDraft=$null; $state.cutAttachment=$null
        $controls.CutChecks.ItemsSource=$null
        $controls.CutOperator.Clear()
        $controls.CutOperator.IsEnabled=$false
        $controls.CutCounts.Text='Sin comprobaciones.'
        $controls.CutInstruction.Text=''
        $controls.CutAttachment.Text=''
        $controls.CutCheckResult.IsEnabled=$false
        $controls.CutAttach.IsEnabled=$false
        $controls.CutApply.IsEnabled=$false
        $controls.CutSave.IsEnabled=$false
        $controls.CutSaveConfirmation.Clear()
    }.GetNewClosure()
    $clearCut={
        & $clearCutDraft
        foreach ($name in @('CutBegin','CutObserve','CutTemplate','CutLoad','CutRecord')) { $controls[$name].IsEnabled=$false }
        $controls.CutState.Text='Consulte el diario. No repita un corte incierto.'
        $controls.CutObservation.Text=''
        $controls.CutIssues.Text=''
        $controls.CutTemplatePath.Text=''
        $controls.CutConfirmation.Clear()
    }.GetNewClosure()
    $refreshCut={
        $checks=@($state.cutDraft.checks)
        $controls.CutCounts.Text="Total: $($checks.Count) | Aprobadas: $(@($checks | Where-Object result -eq 'passed').Count) | Fallidas: $(@($checks | Where-Object result -eq 'failed').Count) | Pendientes: $(@($checks | Where-Object result -eq 'not-tested').Count)"
    }.GetNewClosure()
    $showCutObservation={
        param($c)
        if (-not $c) { return }
        $controls.CutObservation.Text="$($c.status) | A: Management $($c.services.managementA), Recording $($c.services.recordingA) | B: Management $($c.services.managementB), Recording $($c.services.recordingB)"
        $controls.CutIssues.Text=(@($c.issues) -join [Environment]::NewLine)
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
            if (-not $state.pending.IsCompleted) {
                if ($state.task -eq 'CreateBackup' -and $state.worker.Streams.Progress.Count -gt 0) {
                    $progress = $state.worker.Streams.Progress[$state.worker.Streams.Progress.Count - 1]
                    $controls.BackupProgress.Text = "$($progress.StatusDescription) | $($progress.PercentComplete)% de bases iniciadas"
                }
                return
            }
            try {
                $result = $state.worker.EndInvoke($state.pending)
                if ($null -eq $result -or $result.Count -ne 1) { throw 'Unexpected worker result count.' }
                $item = $result[0]
                # A caught validation error can still set HadErrors. Accept only the
                # explicit error envelope in that case, never a successful result.
                if ($state.worker.HadErrors -and $item.status -ne 'desktop-error') { throw 'Worker reported unexpected errors.' }
                if ($item.status -eq 'desktop-error') {
                    & $showError $item.message
                    if ($state.task -eq 'CreateBackup') {
                        $controls.BackupProgress.Text = 'Respaldo no confirmado. Revise carpetas de trabajo; no reutilice paquetes incompletos.'
                        & $invalidateBackupSql
                        & $invalidateBackupInputs
                    }
                    if ($state.task -in @('LoadWorkflow','CreateWorkflow','WorkflowAction')) { & $clearWorkflowActions }
                if ($state.task -in @('CreateLabCoordinator','LoadLabCoordinator','LabReview','LabAbandon','LabPrepare','LabValidate','LabDiscover','LabInstall','LabRestorePreflight','LabRestore')) { & $clearLab }
                }
                else {
                $state.lastFolder = $item.folder
                $controls.OpenReport.IsEnabled = [bool]$item.folder
                if ($item.PSObject.Properties['integrationRows']) {
                    $controls.DashRows.ItemsSource=@($item.integrationRows)
                    $controls.DashStatus.Text=$item.status
                    $controls.DashBlockers.Text=(@($item.integrationBlockers) -join [Environment]::NewLine)
                    $controls.DashReport.Text=$item.integrationReport
                }
                if ($item.PSObject.Properties['upgradeReview'] -and $item.upgradeReview) {
                    $review=$item.upgradeReview
                    $controls.UpgradeComponents.ItemsSource=@($review.components)
                    $controls.UpgradeReviewHash.Text="SHA-256 (conserve por separado): $($item.upgradeReviewHash)"
                    $controls.UpgradeReviewState.Text="$($review.status) | Ruta: $($review.route.status) | Grabadores: $($review.recorderCount) | Camaras: $($review.cameraCount)"
                    $controls.UpgradeReviewIssues.Text=(@($review.issues)+@($review.warnings) -join [Environment]::NewLine)
                }
                if ($item.PSObject.Properties['upgradePost']) {
                    $post=$item.upgradePost
                    $obs=$post.observation
                    $controls.UpPostStatus.Text="$($post.status) | $($obs.status) | Build antes: $($obs.beforeBuild) | despues: $($obs.afterBuild) | esperado: $($obs.expectedBuild)"
                    $controls.UpPostRows.ItemsSource=@($obs.recorders)
                    $controls.UpPostIssues.Text=(@($obs.issues)+@("Plantilla: $($post.templatePath)","Informe: $($post.path)","SHA-256: $($post.sha256)","Ruta: $($obs.routeStatus). No se autoriza reintento ni rollback.") -join [Environment]::NewLine)
                }
                if ($item.PSObject.Properties['assistSummary']) {
                    $summary=$item.assistSummary
                    $controls.AssistFolder.Text=$summary.folder
                    $controls.AssistHash.Text=$item.assistHash
                    $state.assistNext=$summary.next
                    $controls.AssistState.Text="$($summary.status) | A: $($summary.hostA) | B: $($summary.hostB)"
                    $controls.AssistRows.ItemsSource=@($summary.rows)
                    $controls.AssistProgress.Value=@($summary.rows | Where-Object status -eq 'operator-reported-passed').Count
                    $controls.AssistBegin.IsEnabled=$summary.status -eq 'pending'
                    $controls.AssistRecord.IsEnabled=$summary.status -eq 'open-reconcile-before-action'
                    $controls.AssistNavigate.IsEnabled=[bool]($summary.next -and $summary.next.id -in @('inventory','backup','transfer','close'))
                    $controls.AssistInstruction.Text=if ($summary.next) { "$($summary.next.host) | $($summary.next.instruction)" } else { 'Detenga la operacion. Revise el diario y obtenga revision independiente.' }
                    $controls.AssistConfirm.Clear()
                    $controls.AssistPlanConfirm.Clear()
                    $controls.AssistRecordConfirm.Clear()
                    $controls.AssistEvidence.Clear()
                    $controls.AssistResult.SelectedIndex=-1
                }
                if ($item.PSObject.Properties['assistCopy']) { $controls.AssistCopyResult.Text="Expediente verificado: $($item.assistCopy)" }
                if ($item.PSObject.Properties['cutSummary']) {
                    $cut=$item.cutSummary
                    if ($item.PSObject.Properties['cutPlanHash']) {
                        $controls.CutFolder.Text=$cut.folder
                        $controls.CutHash.Text=$item.cutPlanHash
                    }
                    $controls.CutState.Text="$($cut.status) | A: $($cut.hostA) | B: $($cut.hostB) | Grabador B: $($cut.oldRecorder)"
                    $controls.CutBegin.IsEnabled=$cut.status -eq 'pending'
                    $controls.CutObserve.IsEnabled=$true
                    $open=$cut.status -eq 'cutover-open-reconcile-before-action'
                    $controls.CutTemplate.IsEnabled=$open
                    $controls.CutLoad.IsEnabled=$open
                    $controls.CutRecord.IsEnabled=$open
                    & $showCutObservation $cut.comparison
                    if ($item.PSObject.Properties['cutObservation']) { & $showCutObservation $item.cutObservation }
                    if ($item.PSObject.Properties['cutTemplate']) { $controls.CutTemplatePath.Text=$item.cutTemplate }
                }
                if ($item.PSObject.Properties['cutDraft']) {
                    $state.cutDraft=$item.cutDraft
                    $controls.CutOperator.Text=$state.cutDraft.operator
                    $controls.CutOperator.IsEnabled=$true
                    $controls.CutChecks.ItemsSource=@($state.cutDraft.checks)
                    $controls.CutSave.IsEnabled=$true
                    & $refreshCut
                }
                if ($item.PSObject.Properties['cutAttachment']) {
                    if ($controls.CutChecks.SelectedItem -and $controls.CutChecks.SelectedItem.id -ceq $item.checkId) {
                        $state.cutAttachment=$item.cutAttachment
                        $controls.CutAttachment.Text="$($state.cutAttachment.evidenceFile) | SHA-256: $($state.cutAttachment.evidenceSha256)"
                    }
                }
                if ($item.PSObject.Properties['cutSaved']) {
                    $controls.CutReview.Text=$item.cutSaved
                    & $clearCutDraft
                    $controls.CutState.Text='Borrador guardado. Consulte nuevamente el diario antes de registrar.'
                }
                if ($item.PSObject.Properties['moveSummary']) {
                    $move = $item.moveSummary
                    if ($item.PSObject.Properties['movePlanHash']) {
                        $controls.MoveFolder.Text = $item.folder
                        $controls.MoveHash.Text = $item.movePlanHash
                    }
                    $controls.MoveState.Text = "$($move.reviewedBatches) / $($move.totalBatches) | $($move.status)"
                    $controls.MoveProgress.Value = 100.0 * $move.reviewedBatches / $move.totalBatches
                    $controls.MoveHardware.Text = if ($null -ne $move.nextBatch) { "Lote $($move.nextBatch) | Hardware: " + ($move.nextHardware -join ', ') } else { 'Sin lotes restantes. Retiro de B bloqueado.' }
                    $controls.MoveReconcile.IsEnabled = $true
                    $controls.MoveHistoryPreLoad.IsEnabled = ($move.status -eq 'pending' -and $move.reviewedBatches -eq 0 -and -not $move.preHistoryRegistered)
                    $controls.MoveHistoryPreAssess.IsEnabled = $controls.MoveHistoryPreLoad.IsEnabled
                    $controls.MoveHistoryPostLoad.IsEnabled = $move.status -eq 'all-batches-reviewed-no-retirement'
                    $controls.MoveHistoryPostAssess.IsEnabled = $controls.MoveHistoryPostLoad.IsEnabled
                    $controls.MoveHistoryState.Text = if ($move.preHistoryRegistered) { 'Existe referencia previa registrada; se revalida al evaluar el historico.' } else { 'Sin referencia historica previa registrada.' }
                    $controls.MoveBegin.IsEnabled = $move.status -eq 'pending'
                    $controls.MoveTemplate.IsEnabled = $move.status -eq 'awaiting-observation'
                    $pilotOpen=$move.status -eq 'awaiting-observation' -and $move.nextBatch -eq 1 -and $move.preHistoryRegistered
                    $controls.PilotLoad.IsEnabled=$pilotOpen -and $move.apiPilotStatus -eq 'not-submitted'
                    $controls.PilotSubmit.IsEnabled=$controls.PilotLoad.IsEnabled
                    $controls.PilotObserve.IsEnabled=$pilotOpen -and $move.apiPilotStatus -in @('task-known-no-retry','server-success-functional-review-required')
                    $controls.PilotState.Text="$($move.apiPilotStatus) | Tarea: $($move.apiPilotTaskId)"
                    $controls.MoveRecord.IsEnabled = $controls.MoveTemplate.IsEnabled -and ($move.nextBatch -ne 1 -or $move.apiPilotStatus -in @('not-submitted','server-success-functional-review-required'))
                    $controls.MoveLoadReview.IsEnabled = $controls.MoveTemplate.IsEnabled
                    $controls.MoveConfirmation.Clear()
                    if ($item.PSObject.Properties['moveTemplate']) { $controls.MoveTemplatePath.Text = $item.moveTemplate }
                }
                if ($item.PSObject.Properties['moveReconciliation']) {
                    $r=$item.moveReconciliation
                    $label=switch ($r.status) {
                        'pending-baseline-matches' { 'Pendiente: coincide con el estado previo.' }
                        'open-batch-on-source-no-retry' { 'Lote abierto en origen: no repetir; puede existir una tarea pendiente.' }
                        'open-batch-on-target-functional-review-required' { 'Lote en destino: verificar tareas, video e historico antes de registrar.' }
                        'partial-movement-stop' { 'Traslado parcial: detener y revisar cada tarea.' }
                        'movement-without-intent-stop' { 'Movimiento sin intencion registrada: detener.' }
                        'reviewed-topology-matches-history-unverified' { 'Topologia revisada; historico sin certificar.' }
                        'journal-blocked-review-required' { 'Diario bloqueado; requiere revision.' }
                        default { 'Topologia inesperada: detener y reconciliar.' }
                    }
                    $controls.MoveReconcileState.Text = "$label Origen: $($r.counts.source) | Destino: $($r.counts.target) | Desconocido: $($r.counts.unknown) | Diferencias: $(@($r.comparison.issues).Count)"
                    $controls.MoveReconcileRows.ItemsSource = @($r.hardware)
                    if ($r.status -ne 'pending-baseline-matches') { $controls.MoveBegin.IsEnabled=$false }
                    if ($r.status -ne 'open-batch-on-target-functional-review-required') { $controls.MoveRecord.IsEnabled=$false }
                    $controls.PilotLoad.IsEnabled=$false
                    $controls.PilotSubmit.IsEnabled=$false
                }
                if ($item.PSObject.Properties['pilotObservation']) {
                    $p=$item.pilotObservation
                    $controls.PilotState.Text="$($p.status) | Tarea: $($p.taskId)"
                    $controls.PilotProgress.Value=if ($null -ne $p.progress) { [double]$p.progress } else { 0 }
                    $controls.PilotDetail.Text=if ($null -ne $p.progress) { "Progreso informado: $($p.progress)% | $($p.path)" } else { "Sin porcentaje informado | $($p.path)" }
                }
                if ($item.PSObject.Properties['historyAssessment']) {
                    $h=$item.historyAssessment
                    $controls.MoveHistoryState.Text = "$($h.status) | Aprobadas: $($h.assessment.counts.passed) | Fallidas: $($h.assessment.counts.failed) | Pendientes: $($h.assessment.counts.pending). Retiro bloqueado."
                    if ($h.PSObject.Properties['sampleComparison']) { $controls.MoveHistoryComparison.ItemsSource=@($h.sampleComparison.rows) }
                }
                if ($item.PSObject.Properties['moveDraft']) {
                    $state.moveReviewKind=$item.moveReviewKind
                    $state.moveDraft = $item.moveDraft
                    $controls.MoveOperator.Text = $item.moveDraft.operator
                    $controls.MoveOperator.IsEnabled = $true
                    $controls.MoveChecks.ItemsSource = @($item.moveDraft.checks)
                    $controls.MoveSaveReview.IsEnabled = $true
                    $controls.MoveSaveConfirmation.Clear()
                    & $refreshMoveReview
                }
                if ($item.PSObject.Properties['moveAttachment']) {
                    if ($controls.MoveChecks.SelectedItem -and $controls.MoveChecks.SelectedItem.id -ceq $item.checkId) {
                        $state.moveAttachment = $item.moveAttachment
                        $controls.MoveAttachment.Text = $item.moveAttachment.evidenceFile
                        $controls.MoveAttachmentHash.Text = $item.moveAttachment.evidenceSha256
                    }
                }
                if ($item.PSObject.Properties['moveSaved']) {
                    if ($item.moveSavedKind -eq 'pilot') {
                        $controls.PilotFile.Text=$item.moveSaved
                        $controls.PilotSavedHash.Text="SHA-256 generado (conserve por separado): $($item.moveSavedHash)"
                        & $clearMoveEditor
                    } else { $controls.MoveReview.Text = $item.moveSaved }
                    $controls.MoveSaveConfirmation.Clear()
                }
                if ($item.PSObject.Properties['functionalDraft']) {
                    $state.functionalDraft = $item.functionalDraft
                    $state.functionalFolder = $item.functionalFolder
                    $controls.FunctionalContext.Text = $item.functionalFolder
                    $controls.FunctionalOperator.Text = $item.functionalDraft.operator
                    $controls.FunctionalOperator.IsEnabled = $true
                    $controls.FunctionalChecks.ItemsSource = @($item.functionalDraft.checks)
                    $controls.SaveFunctional.IsEnabled = $true
                    $controls.FunctionalConfirmation.Clear()
                    & $refreshFunctional
                }
                if ($item.PSObject.Properties['attachment']) {
                    if ($controls.FunctionalChecks.SelectedItem -and $controls.FunctionalChecks.SelectedItem.id -ceq $item.checkId) {
                        $state.functionalAttachment = $item.attachment
                        $controls.FunctionalFile.Text = $item.attachment.evidenceFile
                        $controls.FunctionalHash.Text = $item.attachment.evidenceSha256
                    }
                }
                if ($item.PSObject.Properties['functionalSaved']) {
                    $controls.FunctionalConfirmation.Clear()
                    $controls.FunctionalContext.Text = "$($state.functionalFolder) | Guardado: $($item.functionalSaved)"
                    $controls.DashFunctional.Text=$item.functionalSaved
                    $controls.DashFunctionalEvidence.Text=$controls.FunctionalEvidenceFolder.Text
                }
                if ($item.PSObject.Properties['backupSelection']) {
                    $state.backupSelection = $item.backupSelection
                    $controls.BackupSqlIdentity.Text = "SQL: $($item.backupSelection.serverName) | Host: $($item.backupSelection.physicalHost)"
                    $controls.BackupDatabases.ItemsSource = @($item.backupSelection.rows | Where-Object eligible)
                    $controls.BackupDatabases.IsEnabled = $true
                    $excluded = @($item.backupSelection.rows | Where-Object { -not $_.eligible })
                    $controls.BackupExcluded.Text = "No elegibles (offline, cifradas u otras): $($excluded.Count). Revise cobertura."
                    & $refreshBackup
                }
                if ($item.PSObject.Properties['backupInputs']) {
                    $state.backupInputs = $item.backupInputs
                    $controls.BackupInputStatus.Text = "A: $($item.backupInputs.originHost) | Hashes calculados. Revise correspondencia."
                    & $refreshBackup
                }
                if ($item.PSObject.Properties['backupCreated']) {
                    $controls.PackageFolder.Text = $item.folder
                    $controls.BackupProgress.Text = 'Paquete verificado. Sin prueba de restauracion.'
                    & $invalidateBackupSql
                    & $invalidateBackupInputs
                }
                if ($item.PSObject.Properties['recorderSelection']) {
                    $state.recorderSelection = $item.recorderSelection
                    foreach ($pair in @(@{ control='SwapOld'; rows=$item.recorderSelection.old },@{ control='SwapNew'; rows=$item.recorderSelection.new })) {
                        $combo = $controls[$pair.control]
                        $combo.Items.Clear()
                        foreach ($row in @($pair.rows)) {
                            $choice = New-Object Windows.Controls.ComboBoxItem
                            $choice.Tag = $row.id
                            $choice.Content = $row.label
                            $null = $combo.Items.Add($choice)
                        }
                        $combo.IsEnabled = $combo.Items.Count -gt 0
                    }
                    $controls.AssessSwap.IsEnabled = $controls.SwapOld.Items.Count -gt 0
                }
                $controls.Output.Text = "$($item.status)" + [Environment]::NewLine + "$($item.folder)" + [Environment]::NewLine + "$($item.message)"
                if ($state.task -eq 'Inventory') {
                    if ($controls.InventoryRole.SelectedItem.Tag -eq 'Origin') { $controls.OriginProfile.Text = $item.path }
                    else { $controls.DestinationProfile.Text = $item.path }
                }
                if ($state.task -eq 'Plan') { $controls.PlanFile.Text = $item.path }
                if ($item.PSObject.Properties['labSummary']) {
                    $labSummary = $item.labSummary
                    $controls.LabCoordinatorFolder.Text = $item.folder
                    $state.labSummary = $labSummary
                    $state.labFolder = $item.folder
                    $controls.LabSteps.ItemsSource = @($labSummary.steps)
                    $controls.LabActionConfirmation.Clear()
                    $controls.LabEvidence.Clear()
                    $controls.LabCreateConfirmation.Clear()
                    $next = $labSummary.nextStep
                    $controls.RunLabSafeStep.IsEnabled = [bool]($next -and $labSummary.status -eq 'pending' -and $next.id -in @('prepare','validate'))
                    $controls.LabDiscover.IsEnabled = [bool]($next -and $labSummary.status -eq 'pending' -and $next.id -eq 'discover')
                    $controls.LabInstall.IsEnabled = [bool]($next -and $labSummary.status -eq 'pending' -and $next.id -eq 'install')
                    $controls.LabRestorePreflight.IsEnabled = [bool]($next -and $labSummary.status -eq 'pending' -and $next.id -eq 'restore')
                    $controls.LabRestore.IsEnabled = $controls.LabRestorePreflight.IsEnabled
                    if ($item.PSObject.Properties['preflight'] -and $item.preflight) {
                        $controls.LabPreflight.Text = $item.preflight.path
                        $controls.LabPreflightHash.Text = $item.preflight.sha256
                    }
                    $discovery = @($labSummary.steps | Where-Object id -eq 'discover')[0]
                    $controls.LabTemplateInfo.Text = if ($discovery.artifactPath) { 'Plantilla: ' + (Join-Path (Split-Path -Parent $discovery.artifactPath) 'generated/Arguments.xml') } else { 'Plantilla no generada.' }
                    $controls.ReviewLabStep.IsEnabled = [bool]($next -and $labSummary.status -eq 'awaiting-review')
                    $controls.AbandonLab.IsEnabled = [bool]($next -and $labSummary.status -in @('pending','awaiting-review','recovery-required'))
                    $controls.LabNextInfo.Text = if (-not $next) { 'No hay acciones disponibles.' } elseif ($labSummary.status -eq 'awaiting-review') { 'Revise el informe: ' + $next.artifactPath } elseif ($labSummary.status -eq 'recovery-required') { 'No repita. Reconcilie manualmente antes de abandonar.' } elseif ($next.id -eq 'restore') { 'Compruebe SQL, revise informe y atestacion separada antes de restaurar exclusivamente en VM aislada.' } elseif ($next.id -in @('discover','install')) { 'Complete los campos y la confirmacion especifica. Solo VM aislada; nunca A/B.' } else { 'Confirme requisitos y aislamiento antes de ejecutar.' }
                    $labDone = @($labSummary.steps | Where-Object status -eq 'reviewed').Count
                    $controls.LabCoordinatorProgress.Value = 100.0 * $labDone / @($labSummary.steps).Count
                    $controls.LabCoordinatorStatus.Text = "$labDone / $(@($labSummary.steps).Count) | $($labSummary.status)"
                    if ($labSummary.nextStep) { $controls.LabCoordinatorStatus.Text += " | Siguiente: $($labSummary.nextStep.title)" }
                }
                if ($item.PSObject.Properties['summary']) {
                    $summary = $item.summary
                    $controls.WorkflowFolder.Text = $item.folder
                    $state.workflowSummary = $summary
                    $state.workflowFolder = $item.folder
                    $controls.WorkflowSteps.ItemsSource = @($summary.steps)
                    $controls.WorkflowAction.Items.Clear()
                    $controls.WorkflowConfirmation.Clear()
                    $controls.WorkflowEvidence.Clear()
                    $available = @()
                    if ($summary.nextStep) {
                        switch ($summary.nextStep.status) {
                            'pending' { $available = @('Begin') }
                            'awaiting-manual' { $available = @('Approve','Fail') }
                            'running' { $available = @('Approve','RecoverInterrupted','Fail') }
                            'recovery-required' { $available = @('Reconcile') }
                        }
                    }
                    $labels = @{ Begin='Iniciar etapa'; Approve='Registrar revision / completar simulacion'; Fail='Registrar fallo'; RecoverInterrupted='Registrar interrupcion'; Reconcile='Reconciliar y volver a pendiente' }
                    foreach ($action in $available) {
                        $choice = New-Object Windows.Controls.ComboBoxItem
                        $choice.Tag = $action
                        $choice.Content = $labels[$action]
                        $null = $controls.WorkflowAction.Items.Add($choice)
                    }
                    $controls.WorkflowAction.IsEnabled = $available.Count -gt 0
                    $controls.ApplyWorkflowAction.IsEnabled = $available.Count -gt 0
                    if ($available.Count) { $controls.WorkflowAction.SelectedIndex = 0 }
                    $done = @($summary.steps | Where-Object status -in @('reviewed','simulated')).Count
                    $controls.WorkflowProgress.Value = 100.0 * $done / @($summary.steps).Count
                    $controls.WorkflowStatus.Text = "$($summary.mode) | Revision $($summary.revision) | $done / $(@($summary.steps).Count) | $($summary.status)"
                    if ($summary.nextStep) { $controls.WorkflowStatus.Text += " | Siguiente: $($summary.nextStep.title)" }
                }
                }
            }
            catch {
                if ($InteractionTest) {
                    # Only synthetic CI inputs may emit exception details.
                    Write-Host ("Synthetic worker failure: " + $_.Exception.Message + " | " + $_.ScriptStackTrace)
                    foreach ($entry in $state.worker.Streams.Error) { Write-Host ("Synthetic error: " + $entry.Exception.Message) }
                }
                # Only explicitly generated form errors are safe to display.
                $message = $_.Exception.Message
                if ($state.worker.Streams.Error.Count -gt 0) { $message = $state.worker.Streams.Error[0].Exception.Message }
                if ($message -match '\ADMS_INPUT: ([^\r\n]{1,180})\z') { & $showError $Matches[1] }
                else { & $showError ("Operacion no completada. Revise los datos. Tipo: " + $_.Exception.GetType().Name) }
                if ($state.task -in @('LoadWorkflow','CreateWorkflow','WorkflowAction')) { & $clearWorkflowActions }
                if ($state.task -in @('CreateLabCoordinator','LoadLabCoordinator','LabReview','LabAbandon','LabPrepare','LabValidate','LabDiscover','LabInstall','LabRestorePreflight','LabRestore')) { & $clearLab }
            }
            finally {
                $state.worker.Dispose()
                $state.worker = $null
                $state.pending = $null
                if ($state.token) { $state.token.Dispose(); $state.token = $null }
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

    $controls.DashInventory.Add_Click({ $controls.Pages.SelectedItem=$controls.PageInventory }.GetNewClosure())
    $controls.DashPlan.Add_Click({ $controls.Pages.SelectedItem=$controls.PagePlan }.GetNewClosure())
    $controls.DashBackup.Add_Click({ $controls.Pages.SelectedItem=$controls.PageBackup }.GetNewClosure())
    $controls.DashPrepare.Add_Click({ $controls.Pages.SelectedItem=$controls.PagePrepare }.GetNewClosure())
    $controls.DashWorkflow.Add_Click({ $controls.Pages.SelectedItem=$controls.PageWorkflow }.GetNewClosure())
    $controls.DashLabNav.Add_Click({ $controls.Pages.SelectedItem=$controls.PageLab }.GetNewClosure())
    $controls.DashFunctionalNav.Add_Click({ $controls.Pages.SelectedItem=$controls.PageFunctional }.GetNewClosure())
    $controls.DashMoveNav.Add_Click({ $controls.Pages.SelectedItem=$controls.PageMove }.GetNewClosure())
    $controls.DashCutNav.Add_Click({ $controls.Pages.SelectedItem=$controls.PageCut }.GetNewClosure())
    $controls.DashAssistNav.Add_Click({ $controls.Pages.SelectedItem=$controls.PageAssist }.GetNewClosure())
    $controls.BrowseAssistFolder.Add_Click({ & $pickFolder 'AssistFolder' }.GetNewClosure())
    $controls.BrowseAssistEvidence.Add_Click({ & $pickFile 'AssistEvidence' 'Evidencia (*.txt;*.json;*.csv;*.pdf;*.png;*.jpg;*.jpeg;*.mp4)|*.txt;*.json;*.csv;*.pdf;*.png;*.jpg;*.jpeg;*.mp4' }.GetNewClosure())
    $controls.BrowseAssistPackage.Add_Click({ & $pickFolder 'AssistPackage' }.GetNewClosure())
    $clearAssist={
        $state.assistNext=$null
        $controls.AssistRows.ItemsSource=$null
        $controls.AssistState.Text='Consulte el diario antes de continuar.'
        $controls.AssistInstruction.Text=''
        $controls.AssistProgress.Value=0
        $controls.AssistBegin.IsEnabled=$false
        $controls.AssistRecord.IsEnabled=$false
        $controls.AssistNavigate.IsEnabled=$false
        $controls.AssistConfirm.Clear()
        $controls.AssistRecordConfirm.Clear()
    }.GetNewClosure()
    foreach ($name in @('AssistFolder','AssistHash','AssistA','AssistB','AssistOperator','Workspace')) { $controls[$name].Add_TextChanged({ & $clearAssist }.GetNewClosure()) }
    foreach ($name in @('AssistPackage','AssistManifest')) { $controls[$name].Add_TextChanged({ $controls.AssistCopyResult.Text=''; $controls.AssistCopyConfirm.Clear() }.GetNewClosure()) }
    $assistAction={
        param([string]$Mode)
        if ($state.worker -or $state.console) { return }
        if ($Mode -eq 'Begin' -and -not $controls.AssistBegin.IsEnabled) { return }
        if ($Mode -eq 'Record' -and (-not $controls.AssistRecord.IsEnabled -or -not $controls.AssistResult.SelectedItem)) { & $showError 'Seleccione resultado observado.'; return }
        $result=if ($controls.AssistResult.SelectedItem) { [string]$controls.AssistResult.SelectedItem.Tag } else { '' }
        $confirmation=if ($Mode -eq 'Plan') { $controls.AssistPlanConfirm.Text } elseif ($Mode -in @('CopyPackage','VerifyReceivedPackage')) { $controls.AssistCopyConfirm.Text } elseif ($Mode -eq 'Record') { $controls.AssistRecordConfirm.Text } else { $controls.AssistConfirm.Text }
        $data=@{ mode=$Mode; workspace=$controls.Workspace.Text; a=$controls.AssistA.Text; b=$controls.AssistB.Text; operator=$controls.AssistOperator.Text; folder=$controls.AssistFolder.Text; hash=$controls.AssistHash.Text; confirmation=$confirmation; evidence=$controls.AssistEvidence.Text; result=$result; package=$controls.AssistPackage.Text; manifest=$controls.AssistManifest.Text; step=if ($state.assistNext) { $state.assistNext.id } else { '' } }
        if ($Mode -notin @('CopyPackage','VerifyReceivedPackage')) { & $clearAssist; $controls.AssistPlanConfirm.Clear() } else { $controls.AssistCopyResult.Text=''; $controls.AssistCopyConfirm.Clear() }
        & $startTask 'AssistedMigration' $data
    }.GetNewClosure()
    $controls.AssistPlan.Add_Click({ & $assistAction 'Plan' }.GetNewClosure())
    $controls.AssistStatus.Add_Click({ & $assistAction 'Status' }.GetNewClosure())
    $controls.AssistBegin.Add_Click({ & $assistAction 'Begin' }.GetNewClosure())
    $controls.AssistRecord.Add_Click({ & $assistAction 'Record' }.GetNewClosure())
    $controls.AssistCopy.Add_Click({ & $assistAction 'CopyPackage' }.GetNewClosure())
    $controls.AssistVerify.Add_Click({ & $assistAction 'VerifyReceivedPackage' }.GetNewClosure())
    $controls.AssistNavigate.Add_Click({ if ($state.assistNext) { switch ($state.assistNext.id) { 'inventory' { $controls.Pages.SelectedItem=$controls.PageInventory } 'backup' { $controls.Pages.SelectedItem=$controls.PageBackup } 'transfer' { $controls.Pages.SelectedItem=$controls.PageBackup } 'close' { $controls.Pages.SelectedItem=$controls.PageBackup } } } }.GetNewClosure())
    $controls.BrowseCutA.Add_Click({ & $pickFile 'CutA' 'JSON (*.json)|*.json' }.GetNewClosure())
    $controls.BrowseCutB.Add_Click({ & $pickFile 'CutB' 'JSON (*.json)|*.json' }.GetNewClosure())
    $controls.BrowseCutPackage.Add_Click({ & $pickFolder 'CutPackage' }.GetNewClosure())
    $controls.BrowseCutFolder.Add_Click({ & $pickFolder 'CutFolder' }.GetNewClosure())
    $controls.BrowseCutReview.Add_Click({ & $pickFile 'CutReview' 'JSON (*.json)|*.json' }.GetNewClosure())
    $controls.BrowseCutEvidence.Add_Click({ & $pickFolder 'CutEvidence' }.GetNewClosure())
    foreach ($name in @('CutFolder','CutHash','CutA','CutB','CutNew','CutReview','CutEvidence','CutPackage','CutManifest','CutOld','CutManagement','CutRecording')) {
        $controls[$name].Add_TextChanged({ & $clearCut }.GetNewClosure())
    }
    $controls.CutCopy.Add_Click({
        if ($state.worker -or $state.console) { return }
        $controls.CutA.Text=$controls.OriginProfile.Text
        $controls.CutB.Text=$controls.DestinationProfile.Text
        $controls.CutPackage.Text=$controls.PackageFolder.Text
    }.GetNewClosure())
    $cutAction={
        param([string]$Mode)
        if ($state.worker -or $state.console) { return }
        if ($state.cutDraft -and $Mode -ne 'SaveDraft') { & $showError 'Guarde el borrador antes de cambiar de accion.'; return }
        $data=@{ mode=$Mode; workspace=$controls.Workspace.Text; folder=$controls.CutFolder.Text; hash=$controls.CutHash.Text
            a=$controls.CutA.Text; b=$controls.CutB.Text; package=$controls.CutPackage.Text; manifest=$controls.CutManifest.Text
            management=$controls.CutManagement.Text; recording=$controls.CutRecording.Text; old=$controls.CutOld.Text; new=$controls.CutNew.Text
            review=$controls.CutReview.Text; evidence=$controls.CutEvidence.Text; confirmation=$controls.CutConfirmation.Text }
        if ($Mode -eq 'SaveDraft') {
            $state.cutDraft.operator=$controls.CutOperator.Text.Trim()
            $data.draft=$state.cutDraft
            $data.confirmation=$controls.CutSaveConfirmation.Text
        } elseif ($Mode -ne 'LoadDraft') { & $clearCut }
        & $startTask 'RoleCutover' $data
    }.GetNewClosure()
    $controls.CutPlan.Add_Click({ & $cutAction 'Plan' }.GetNewClosure())
    $controls.CutStatus.Add_Click({ & $cutAction 'Status' }.GetNewClosure())
    $controls.CutBegin.Add_Click({ & $cutAction 'Begin' }.GetNewClosure())
    $controls.CutObserve.Add_Click({ & $cutAction 'Observe' }.GetNewClosure())
    $controls.CutTemplate.Add_Click({ & $cutAction 'Template' }.GetNewClosure())
    $controls.CutLoad.Add_Click({ & $cutAction 'LoadDraft' }.GetNewClosure())
    $controls.CutSave.Add_Click({ if ($state.cutDraft) { & $cutAction 'SaveDraft' } }.GetNewClosure())
    $controls.CutRecord.Add_Click({ & $cutAction 'Record' }.GetNewClosure())
    $controls.CutChecks.Add_SelectionChanged({
        $state.cutAttachment=$null
        $row=$controls.CutChecks.SelectedItem
        $enabled=[bool]($state.cutDraft -and $row)
        $controls.CutCheckResult.IsEnabled=$enabled
        $controls.CutAttach.IsEnabled=$enabled
        $controls.CutApply.IsEnabled=$enabled
        $controls.CutAttachment.Text=''
        $controls.CutInstruction.Text=if ($enabled) { $row.instruction } else { '' }
        $controls.CutCheckResult.SelectedIndex=0
    }.GetNewClosure())
    $controls.CutAttach.Add_Click({
        if ($state.worker -or $state.console -or -not $state.cutDraft -or -not $controls.CutChecks.SelectedItem) { return }
        $dialog=New-Object Microsoft.Win32.OpenFileDialog
        $dialog.CheckFileExists=$true
        $dialog.Filter='Evidencia (*.txt;*.json;*.csv;*.png;*.jpg;*.jpeg;*.pdf;*.mp4)|*.txt;*.json;*.csv;*.png;*.jpg;*.jpeg;*.pdf;*.mp4'
        if ($dialog.ShowDialog($window) -eq $true) {
            $state.cutAttachment=$null; $controls.CutAttachment.Text=''
            & $startTask 'AttachCutover' @{ evidenceFolder=$controls.CutEvidence.Text; file=$dialog.FileName; checkId=$controls.CutChecks.SelectedItem.id }
        }
    }.GetNewClosure())
    $controls.CutApply.Add_Click({
        $row=$controls.CutChecks.SelectedItem
        if ($state.worker -or -not $state.cutDraft -or -not $row) { return }
        $value=[string]$controls.CutCheckResult.SelectedItem.Tag
        if ($value -ne 'not-tested' -and -not $state.cutAttachment) { & $showError 'Adjunte evidencia antes de registrar el resultado.'; return }
        $row.result=$value
        $row.evidenceFile=if ($value -eq 'not-tested') { '' } else { $state.cutAttachment.evidenceFile }
        $row.evidenceSha256=if ($value -eq 'not-tested') { '' } else { $state.cutAttachment.evidenceSha256 }
        $controls.CutChecks.Items.Refresh()
        $controls.CutSaveConfirmation.Clear()
        & $refreshCut
    }.GetNewClosure())
    $controls.BrowseDashLab.Add_Click({ & $pickFolder 'DashLab' }.GetNewClosure())
    $controls.BrowseDashFunctional.Add_Click({ & $pickFile 'DashFunctional' 'JSON (*.json)|*.json' }.GetNewClosure())
    $controls.BrowseDashFunctionalEvidence.Add_Click({ & $pickFolder 'DashFunctionalEvidence' }.GetNewClosure())
    $controls.BrowseDashMove.Add_Click({ & $pickFolder 'DashMove' }.GetNewClosure())
    $controls.BrowseDashProfile.Add_Click({ & $pickFile 'DashProfile' 'JSON (*.json)|*.json' }.GetNewClosure())
    $controls.BrowseDashHistory.Add_Click({ & $pickFile 'DashHistory' 'JSON (*.json)|*.json' }.GetNewClosure())
    $controls.BrowseDashHistoryEvidence.Add_Click({ & $pickFolder 'DashHistoryEvidence' }.GetNewClosure())
    foreach ($name in @('DashLab','DashFunctional','DashFunctionalEvidence','DashMove','DashHash','DashProfile','DashHistory','DashHistoryEvidence','Workspace')) {
        $controls[$name].Add_TextChanged({ & $clearDashboard }.GetNewClosure())
    }
    $controls.DashCopy.Add_Click({
        if ($state.worker -or $state.console) { return }
        $controls.DashLab.Text=$controls.LabCoordinatorFolder.Text
        if (-not $controls.DashFunctional.Text) { $controls.DashFunctional.Text=$controls.FunctionalDraftFile.Text }
        $controls.DashFunctionalEvidence.Text=$controls.FunctionalEvidenceFolder.Text
        $controls.DashMove.Text=$controls.MoveFolder.Text
        $controls.DashHash.Text=$controls.MoveHash.Text
        $controls.DashProfile.Text=$controls.MoveProfile.Text
        $controls.DashHistory.Text=$controls.MoveReview.Text
        $controls.DashHistoryEvidence.Text=$controls.MoveEvidence.Text
        & $clearDashboard
    }.GetNewClosure())
    $controls.DashRefresh.Add_Click({
        & $clearDashboard
        & $startTask 'IntegrationStatus' @{ lab=$controls.DashLab.Text; move=$controls.DashMove.Text; hash=$controls.DashHash.Text }
    }.GetNewClosure())
    $controls.DashAudit.Add_Click({
        & $clearDashboard
        & $startTask 'IntegrationAudit' @{ workspace=$controls.Workspace.Text; lab=$controls.DashLab.Text; functional=$controls.DashFunctional.Text; functionalEvidence=$controls.DashFunctionalEvidence.Text; move=$controls.DashMove.Text; hash=$controls.DashHash.Text; profile=$controls.DashProfile.Text; history=$controls.DashHistory.Text; historyEvidence=$controls.DashHistoryEvidence.Text }
    }.GetNewClosure())
    $controls.PilotBrowse.Add_Click({ & $pickFile 'PilotFile' 'JSON (*.json)|*.json' }.GetNewClosure())
    $controls.PilotFile.Add_TextChanged({
        if ($state.moveReviewKind -eq 'pilot') { & $clearMoveEditor }
        $controls.PilotSavedHash.Text=''
        $controls.PilotHash.Clear()
        $controls.PilotConfirmation.Clear()
        $controls.PilotToken.Clear()
    }.GetNewClosure())
    $controls.PilotGateway.Add_TextChanged({ $controls.PilotToken.Clear(); $controls.PilotConfirmation.Clear() }.GetNewClosure())
    $controls.PilotHash.Add_TextChanged({ $controls.PilotConfirmation.Clear() }.GetNewClosure())
    $controls.LabCoordinatorFolder.Add_TextChanged({ & $clearMove }.GetNewClosure())
    $controls.PilotLoad.Add_Click({
        if ($state.worker -or $state.console -or $state.moveDraft -or -not $controls.PilotLoad.IsEnabled) { return }
        & $clearMoveEditor
        & $startTask 'LoadMoveReview' @{ folder=$controls.MoveFolder.Text; hash=$controls.MoveHash.Text; review=$controls.PilotFile.Text; evidence=$controls.MoveEvidence.Text; reviewKind='pilot'; lab=$controls.LabCoordinatorFolder.Text }
    }.GetNewClosure())
    $pilotAction={
        param([string]$Mode)
        if ($state.worker -or $state.console -or $state.moveDraft) { return }
        if ($Mode -eq 'SubmitApiPilot' -and -not $controls.PilotSubmit.IsEnabled) { return }
        if ($Mode -eq 'ObserveApiPilot' -and -not $controls.PilotObserve.IsEnabled) { return }
        $expected=if ($Mode -eq 'SubmitApiPilot') { 'EJECUTAR UN PILOTO API AISLADO' } else { 'CONSULTAR PILOTO API' }
        if ($controls.PilotConfirmation.Text -cne $expected) { & $showError 'Confirme exactamente la accion de piloto.'; return }
        $token=$controls.PilotToken.SecurePassword
        if ($token.Length -eq 0) { $token.Dispose(); & $showError 'Introduzca un token temporal.'; return }
        $data=@{ mode=$Mode; folder=$controls.MoveFolder.Text; hash=$controls.MoveHash.Text; lab=$controls.LabCoordinatorFolder.Text; gateway=$controls.PilotGateway.Text; token=$token; review=$controls.PilotFile.Text; preflightHash=$controls.PilotHash.Text; evidence=$controls.MoveEvidence.Text; confirmation=$controls.PilotConfirmation.Text }
        & $clearMove
        & $startTask 'ApiPilot' $data
    }.GetNewClosure()
    $controls.PilotSubmit.Add_Click({ & $pilotAction 'SubmitApiPilot' }.GetNewClosure())
    $controls.PilotObserve.Add_Click({ & $pilotAction 'ObserveApiPilot' }.GetNewClosure())
    $controls.MoveFolder.Add_TextChanged({ & $clearMove }.GetNewClosure())
    $controls.MoveHash.Add_TextChanged({ & $clearMove }.GetNewClosure())
    $controls.BrowseMoveProfile.Add_Click({ & $pickFile 'MoveProfile' 'JSON (*.json)|*.json' }.GetNewClosure())
    $controls.BrowseMoveFolder.Add_Click({ & $pickFolder 'MoveFolder' }.GetNewClosure())
    $controls.BrowseMoveReview.Add_Click({ & $pickFile 'MoveReview' 'JSON (*.json)|*.json' }.GetNewClosure())
    $controls.BrowseMoveEvidence.Add_Click({ & $pickFolder 'MoveEvidence' }.GetNewClosure())
    $moveAction = {
        param([string]$Mode)
        if ($state.worker -or $state.console) { return }
        if ($Mode -eq 'Begin' -and -not $controls.MoveBegin.IsEnabled) { return }
        if ($Mode -eq 'Template' -and -not $controls.MoveTemplate.IsEnabled) { return }
        if ($Mode -eq 'Reconcile' -and -not $controls.MoveReconcile.IsEnabled) { return }
        if ($Mode -eq 'Reconcile' -and $state.moveDraft) { & $showError 'Guarde el borrador antes de reconciliar.'; return }
        if ($Mode -eq 'Record' -and -not $controls.MoveRecord.IsEnabled) { return }
        if ($Mode -eq 'HistoryPreAssess' -and -not $controls.MoveHistoryPreAssess.IsEnabled) { return }
        if ($Mode -eq 'HistoryAssess' -and -not $controls.MoveHistoryPostAssess.IsEnabled) { return }
        if ($Mode -in @('HistoryPreAssess','HistoryAssess') -and $state.moveDraft) { & $showError 'Guarde primero el borrador historico.'; return }
        if ($Mode -eq 'Record' -and $state.moveDraft) { & $showError 'Guarde el borrador de revision antes de registrar el lote.'; return }
        $data = @{ mode=$Mode; workspace=$controls.Workspace.Text; profile=$controls.MoveProfile.Text
            source=$controls.MoveSource.Text; target=$controls.MoveTarget.Text; size=$controls.MoveBatchSize.Text
            folder=$controls.MoveFolder.Text; hash=$controls.MoveHash.Text; confirmation=$controls.MoveConfirmation.Text
            review=$controls.MoveReview.Text; evidence=$controls.MoveEvidence.Text }
        & $clearMove
        & $startTask 'MoveJournal' $data
    }.GetNewClosure()
    $controls.MovePlan.Add_Click({ & $moveAction 'Plan' }.GetNewClosure())
    $controls.MoveStatus.Add_Click({ & $moveAction 'Status' }.GetNewClosure())
    $controls.MoveReconcile.Add_Click({ & $moveAction 'Reconcile' }.GetNewClosure())
    $controls.MoveBegin.Add_Click({ & $moveAction 'Begin' }.GetNewClosure())
    $controls.MoveTemplate.Add_Click({ & $moveAction 'Template' }.GetNewClosure())
    $controls.MoveRecord.Add_Click({ & $moveAction 'Record' }.GetNewClosure())
    $controls.MoveHistoryPreAssess.Add_Click({ & $moveAction 'HistoryPreAssess' }.GetNewClosure())
    $controls.MoveHistoryPostAssess.Add_Click({ & $moveAction 'HistoryAssess' }.GetNewClosure())
    $loadHistory = {
        param([string]$Kind)
        if ($state.worker -or $state.console -or $state.moveDraft) { return }
        if ($Kind -eq 'pre' -and -not $controls.MoveHistoryPreLoad.IsEnabled) { return }
        if ($Kind -eq 'post' -and -not $controls.MoveHistoryPostLoad.IsEnabled) { return }
        & $clearMoveEditor
        & $startTask 'LoadMoveReview' @{ folder=$controls.MoveFolder.Text; hash=$controls.MoveHash.Text; review=$controls.MoveReview.Text; evidence=$controls.MoveEvidence.Text; profile=$controls.MoveProfile.Text; reviewKind=$Kind }
    }.GetNewClosure()
    $controls.MoveHistoryPreLoad.Add_Click({ & $loadHistory 'pre' }.GetNewClosure())
    $controls.MoveHistoryPostLoad.Add_Click({ & $loadHistory 'post' }.GetNewClosure())
    $controls.MoveProfile.Add_TextChanged({ if ($state.moveReviewKind -ne 'batch') { & $clearMoveEditor }; $controls.MoveHistoryComparison.ItemsSource=$null }.GetNewClosure())
    $controls.MoveEvidence.Add_TextChanged({ & $clearMoveEditor }.GetNewClosure())
    $controls.MoveReview.Add_TextChanged({ & $clearMoveEditor }.GetNewClosure())
    $controls.MoveLoadReview.Add_Click({
        if ($state.worker -or $state.console -or -not $controls.MoveLoadReview.IsEnabled) { return }
        & $clearMoveEditor
        & $startTask 'LoadMoveReview' @{ folder=$controls.MoveFolder.Text; hash=$controls.MoveHash.Text; review=$controls.MoveReview.Text; evidence=$controls.MoveEvidence.Text }
    }.GetNewClosure())
    $controls.MoveChecks.Add_SelectionChanged({
        $row = $controls.MoveChecks.SelectedItem
        $state.moveAttachment = $null
        $controls.MoveAttachment.Clear()
        $controls.MoveAttachmentHash.Text = ''
        $controls.MoveCheckResult.IsEnabled = [bool]$row
        $controls.MoveAttach.IsEnabled = [bool]$row
        $controls.MoveApplyCheck.IsEnabled = [bool]$row
        if ($row) {
            $controls.MoveInstruction.Text = $row.instruction
            $controls.MoveCheckResult.SelectedIndex = switch ($row.result) { 'passed' { 1 }; 'failed' { 2 }; default { 0 } }
            if ($row.evidenceFile) {
                $state.moveAttachment = [pscustomobject]@{ evidenceFile=$row.evidenceFile; evidenceSha256=$row.evidenceSha256 }
                $controls.MoveAttachment.Text = $row.evidenceFile
                $controls.MoveAttachmentHash.Text = $row.evidenceSha256
            }
        }
        else { $controls.MoveInstruction.Text = 'Seleccione una comprobacion.' }
    }.GetNewClosure())
    $controls.MoveAttach.Add_Click({
        if ($state.worker -or $state.console -or -not $state.moveDraft -or -not $controls.MoveChecks.SelectedItem) { return }
        $dialog = New-Object Microsoft.Win32.OpenFileDialog
        $dialog.CheckFileExists = $true
        $dialog.Filter = 'Evidencia (*.txt;*.json;*.csv;*.png;*.jpg;*.jpeg;*.pdf;*.mp4)|*.txt;*.json;*.csv;*.png;*.jpg;*.jpeg;*.pdf;*.mp4'
        if ($dialog.ShowDialog($window) -eq $true) {
            $state.moveAttachment = $null
            $controls.MoveAttachment.Clear()
            $controls.MoveAttachmentHash.Text = ''
            & $startTask 'AttachMoveReview' @{ evidenceFolder=$controls.MoveEvidence.Text; file=$dialog.FileName; checkId=$controls.MoveChecks.SelectedItem.id }
        }
    }.GetNewClosure())
    $controls.MoveApplyCheck.Add_Click({
        $row = $controls.MoveChecks.SelectedItem
        if ($state.worker -or -not $state.moveDraft -or -not $row) { return }
        $result = [string]$controls.MoveCheckResult.SelectedItem.Tag
        if ($result -ne 'not-tested' -and -not $state.moveAttachment) { & $showError 'Adjunte evidencia antes de registrar una prueba aprobada o fallida.'; return }
        $row.result = $result
        $row.evidenceFile = if ($result -eq 'not-tested') { '' } else { $state.moveAttachment.evidenceFile }
        $row.evidenceSha256 = if ($result -eq 'not-tested') { '' } else { $state.moveAttachment.evidenceSha256 }
        $controls.MoveChecks.Items.Refresh()
        $controls.MoveSaveConfirmation.Clear()
        & $refreshMoveReview
    }.GetNewClosure())
    $controls.MoveSaveReview.Add_Click({
        if ($state.worker -or $state.console -or -not $state.moveDraft) { return }
        if ([string]::IsNullOrWhiteSpace($controls.MoveOperator.Text)) { & $showError 'Indique el responsable de pruebas.'; return }
        $state.moveDraft.operator = $controls.MoveOperator.Text.Trim()
        & $startTask 'SaveMoveReview' @{ workspace=$controls.Workspace.Text; folder=$controls.MoveFolder.Text; hash=$controls.MoveHash.Text; draft=$state.moveDraft; evidence=$controls.MoveEvidence.Text; confirmation=$controls.MoveSaveConfirmation.Text; reviewKind=$state.moveReviewKind; profile=$controls.MoveProfile.Text; lab=$controls.LabCoordinatorFolder.Text }
    }.GetNewClosure())

    $controls.BrowseWorkspace.Add_Click({ & $pickFolder 'Workspace' }.GetNewClosure())
    $controls.BrowseOrigin.Add_Click({ & $pickFile 'OriginProfile' 'JSON (*.json)|*.json' }.GetNewClosure())
    $controls.BrowseDestination.Add_Click({ & $pickFile 'DestinationProfile' 'JSON (*.json)|*.json' }.GetNewClosure())
    $controls.BrowseSource.Add_Click({ & $pickFile 'SourceInstaller' 'Instaladores (*.exe;*.msi;*.iso)|*.exe;*.msi;*.iso' }.GetNewClosure())
    $controls.BrowseTarget.Add_Click({ & $pickFile 'TargetInstaller' 'Instaladores (*.exe;*.msi;*.iso)|*.exe;*.msi;*.iso' }.GetNewClosure())
    $controls.BrowsePackage.Add_Click({ & $pickFolder 'PackageFolder' }.GetNewClosure())
    $controls.BrowsePlan.Add_Click({ & $pickFile 'PlanFile' 'JSON (*.json)|*.json' }.GetNewClosure())
    $controls.BrowseWorkflow.Add_Click({ & $pickFolder 'WorkflowFolder' }.GetNewClosure())
    $controls.RunInventory.Add_Click({
        if ($state.worker -or $state.console) { return }
        $token = $controls.InventoryToken.SecurePassword
        $controls.InventoryToken.Clear()
        & $startTask 'Inventory' @{ workspace=$controls.Workspace.Text; role=[string]$controls.InventoryRole.SelectedItem.Tag; sql=$controls.InventorySql.Text; gateway=$controls.InventoryGateway.Text; token=$token }
    }.GetNewClosure())
    $controls.RunPlan.Add_Click({ & $startTask 'Plan' @{ workspace=$controls.Workspace.Text; origin=$controls.OriginProfile.Text; destination=$controls.DestinationProfile.Text; source=$controls.SourceInstaller.Text; target=$controls.TargetInstaller.Text; operation=[string]$controls.Operation.SelectedItem.Tag } }.GetNewClosure())
    $controls.VerifyPackage.Add_Click({ & $startTask 'Verify' @{ package=$controls.PackageFolder.Text } }.GetNewClosure())
    $controls.PrepareDestination.Add_Click({ & $startTask 'Prepare' @{ workspace=$controls.Workspace.Text; package=$controls.PackageFolder.Text; destination=$controls.DestinationProfile.Text; source=$controls.SourceInstaller.Text } }.GetNewClosure())
    $controls.CreateWorkflow.Add_Click({ & $startTask 'CreateWorkflow' @{ workspace=$controls.Workspace.Text; plan=$controls.PlanFile.Text; mode=[string]$controls.WorkflowMode.SelectedItem.Tag } }.GetNewClosure())
    $controls.LoadWorkflow.Add_Click({ & $startTask 'LoadWorkflow' @{ folder=$controls.WorkflowFolder.Text } }.GetNewClosure())
    $controls.WorkflowFolder.Add_TextChanged({
        if ($state.workflowSummary -and $controls.WorkflowFolder.Text -ine $state.workflowFolder) { & $clearWorkflowActions }
    }.GetNewClosure())
    $controls.BrowseWorkflowEvidence.Add_Click({ & $pickFile 'WorkflowEvidence' 'Archivos de evidencia (*.*)|*.*' }.GetNewClosure())
    $controls.ApplyWorkflowAction.Add_Click({
        $summary = $state.workflowSummary
        if (-not $summary -or -not $summary.nextStep -or $controls.WorkflowFolder.Text -ine $state.workflowFolder -or -not $controls.WorkflowAction.SelectedItem) {
            & $showError 'Consulte el flujo y seleccione una accion.'
            return
        }
        & $startTask 'WorkflowAction' @{ folder=$state.workflowFolder; workflowId=$summary.workflowId; revision=$summary.revision; step=$summary.nextStep.id
            action=[string]$controls.WorkflowAction.SelectedItem.Tag; evidence=$controls.WorkflowEvidence.Text; confirmation=$controls.WorkflowConfirmation.Text }
    }.GetNewClosure())
    $controls.AdvancedConsole.Add_Click({ & $startConsole 'Menu' }.GetNewClosure())
    $controls.BackupSql.Add_TextChanged({ & $invalidateBackupSql }.GetNewClosure())
    $controls.OriginProfile.Add_TextChanged({ & $invalidateBackupInputs }.GetNewClosure())
    $controls.BackupCnf.Add_TextChanged({ & $invalidateBackupInputs }.GetNewClosure())
    $controls.BackupDatabases.Add_SelectionChanged({ $controls.BackupConfirmation.Clear(); & $refreshBackup }.GetNewClosure())
    $controls.BrowseBackupCnf.Add_Click({ & $pickFile 'BackupCnf' 'CNF (*.cnf)|*.cnf' }.GetNewClosure())
    $controls.LoadBackupDatabases.Add_Click({
        if ($state.worker -or $state.console) { return }
        & $invalidateBackupSql
        & $startTask 'LoadBackupDatabases' @{ sql=$controls.BackupSql.Text }
    }.GetNewClosure())
    $controls.ReviewBackupInputs.Add_Click({
        if ($state.worker -or $state.console) { return }
        & $invalidateBackupInputs
        & $startTask 'ReviewBackupInputs' @{ origin=$controls.OriginProfile.Text; configuration=$controls.BackupCnf.Text }
    }.GetNewClosure())
    $controls.CreateBackup.Add_Click({
        if (-not $state.backupSelection -or -not $state.backupInputs -or $state.backupSelection.endpoint -cne $controls.BackupSql.Text -or $controls.BackupDatabases.SelectedItems.Count -lt 1) { & $showError 'Consulte SQL, seleccione bases y revise archivos.'; return }
        if ($controls.BackupConfirmation.Text -cne 'CREAR RESPALDO SQL') { & $showError 'Confirme CREAR RESPALDO SQL tras revisar los requisitos.'; return }
        $names = @($controls.BackupDatabases.SelectedItems | ForEach-Object { $_.name })
        $controls.BackupProgress.Text = 'Iniciando comprobaciones...'
        & $startTask 'CreateBackup' @{ workspace=$controls.Workspace.Text; origin=$controls.OriginProfile.Text; configuration=$controls.BackupCnf.Text
            sql=$controls.BackupSql.Text; serverName=$state.backupSelection.serverName; databases=$names; originHash=$state.backupInputs.originHash
            configurationHash=$state.backupInputs.configurationHash; confirmation=$controls.BackupConfirmation.Text }
    }.GetNewClosure())
    $controls.BackupConsole.Add_Click({ & $startConsole 'Backup' }.GetNewClosure())
    $controls.LabConsole.Add_Click({ & $startConsole 'LabRestore' }.GetNewClosure())
    $clearUpgradeReview={
        $controls.UpgradeComponents.ItemsSource=$null
        $controls.UpgradeReviewState.Text='Sin revision de componentes actual.'
        $controls.UpgradeReviewIssues.Text=''
        $controls.UpgradeReviewHash.Text=''
    }.GetNewClosure()
    foreach ($name in @('UpgradeEdition','UpgradeFrom','UpgradeTo','UpgradeWindows','UpgradeSql','UpgradeRuntimes','UpgradeProfile','UpgradeSourceBuild','UpgradeTargetBuild','SourceInstaller','TargetInstaller','Workspace')) {
        $controls[$name].Add_TextChanged({ & $clearUpgradeReview }.GetNewClosure())
    }
    $controls.BrowseUpgradeProfile.Add_Click({ & $pickFile 'UpgradeProfile' 'JSON (*.json)|*.json' }.GetNewClosure())
    $controls.AssessUpgrade.Add_Click({
        & $clearUpgradeReview
        & $startTask 'AssessUpgrade' @{ workspace=$controls.Workspace.Text; edition=$controls.UpgradeEdition.Text; from=$controls.UpgradeFrom.Text; to=$controls.UpgradeTo.Text; windows=$controls.UpgradeWindows.Text; sql=$controls.UpgradeSql.Text; runtimes=$controls.UpgradeRuntimes.Text; source=$controls.SourceInstaller.Text; target=$controls.TargetInstaller.Text; upgradeProfile=$controls.UpgradeProfile.Text; sourceBuild=$controls.UpgradeSourceBuild.Text; targetBuild=$controls.UpgradeTargetBuild.Text }
    }.GetNewClosure())
    $controls.BrowseUpPostFile.Add_Click({ & $pickFile 'UpPostFile' 'JSON (*.json)|*.json' }.GetNewClosure())
    $controls.BrowseUpPostAfter.Add_Click({ & $pickFile 'UpPostAfter' 'JSON (*.json)|*.json' }.GetNewClosure())
    $controls.BrowseUpPostResults.Add_Click({ & $pickFile 'UpPostResults' 'JSON (*.json)|*.json' }.GetNewClosure())
    $controls.BrowseUpPostEvidence.Add_Click({ & $pickFolder 'UpPostEvidence' }.GetNewClosure())
    $clearUpPost={
        $controls.UpPostRows.ItemsSource=$null
        $controls.UpPostStatus.Text='Sin observacion posterior actual.'
        $controls.UpPostIssues.Text=''
    }.GetNewClosure()
    foreach ($name in @('UpPostFile','UpPostHash','UpPostAfter','UpPostResults','UpPostEvidence','Workspace')) {
        $controls[$name].Add_TextChanged({ & $clearUpPost }.GetNewClosure())
    }
    $upPostAction={
        param([string]$Mode)
        if ($state.worker -or $state.console) { return }
        & $clearUpPost
        & $startTask 'UpgradePostReview' @{ mode=$Mode; workspace=$controls.Workspace.Text; review=$controls.UpPostFile.Text; hash=$controls.UpPostHash.Text; after=$controls.UpPostAfter.Text; results=$controls.UpPostResults.Text; evidence=$controls.UpPostEvidence.Text; confirmation=$controls.UpPostConfirm.Text }
    }.GetNewClosure()
    $controls.UpPostObserve.Add_Click({ & $upPostAction 'Observe' }.GetNewClosure())
    $controls.UpPostAssess.Add_Click({ & $upPostAction 'Assess' }.GetNewClosure())
    $invalidateSwap = {
        $state.recorderSelection = $null
        $controls.SwapOld.Items.Clear()
        $controls.SwapNew.Items.Clear()
        $controls.SwapOld.IsEnabled = $false
        $controls.SwapNew.IsEnabled = $false
        $controls.AssessSwap.IsEnabled = $false
        $controls.SwapConfirmation.Clear()
    }.GetNewClosure()
    $controls.BrowseSwapAfter.Add_Click({ & $pickFile 'SwapAfter' 'JSON (*.json)|*.json' }.GetNewClosure())
    $controls.OriginProfile.Add_TextChanged({ & $invalidateSwap }.GetNewClosure())
    $controls.DestinationProfile.Add_TextChanged({ & $invalidateSwap }.GetNewClosure())
    $controls.SwapAfter.Add_TextChanged({ & $invalidateSwap }.GetNewClosure())
    $controls.LoadSwapRecorders.Add_Click({
        if ($state.worker -or $state.console) { return }
        & $invalidateSwap
        & $startTask 'LoadSwapRecorders' @{ origin=$controls.OriginProfile.Text; after=$controls.SwapAfter.Text }
    }.GetNewClosure())
    $controls.AssessSwap.Add_Click({
        $selection = $state.recorderSelection
        if (-not $selection -or -not $controls.SwapOld.SelectedItem) { & $showError 'Cargue y seleccione el grabador original.'; return }
        $newId = if ($controls.SwapNew.SelectedItem) { [string]$controls.SwapNew.SelectedItem.Tag } else { '' }
        & $startTask 'AssessSwap' @{ workspace=$controls.Workspace.Text; origin=$controls.OriginProfile.Text; destination=$controls.DestinationProfile.Text
            after=$controls.SwapAfter.Text; originHash=$selection.originHash; afterHash=$selection.afterHash
            oldId=[string]$controls.SwapOld.SelectedItem.Tag; newId=$newId; strategy=[string]$controls.SwapHistory.SelectedItem.Tag; confirmation=$controls.SwapConfirmation.Text }
    }.GetNewClosure())
    $controls.UpgradeConsole.Add_Click({ & $startConsole 'UpgradeAssessment' }.GetNewClosure())
    $controls.SwapConsole.Add_Click({ & $startConsole 'RoleSwapAssessment' }.GetNewClosure())
    $controls.WorkflowConsole.Add_Click({ & $startConsole 'Workflow' }.GetNewClosure())
    $controls.BrowseLabCoordinator.Add_Click({ & $pickFolder 'LabCoordinatorFolder' }.GetNewClosure())
    $controls.LoadLabCoordinator.Add_Click({ & $startTask 'LoadLabCoordinator' @{ folder=$controls.LabCoordinatorFolder.Text } }.GetNewClosure())
    $controls.LabCoordinatorFolder.Add_TextChanged({
        if ($state.labSummary -and $controls.LabCoordinatorFolder.Text -ine $state.labFolder) { & $clearLab }
    }.GetNewClosure())
    $controls.CreateLabCoordinator.Add_Click({
        & $startTask 'CreateLabCoordinator' @{ workspace=$controls.Workspace.Text; package=$controls.PackageFolder.Text; destination=$controls.DestinationProfile.Text; source=$controls.SourceInstaller.Text
            manifestHash=$controls.LabManifestHash.Text; installerHash=$controls.LabInstallerHash.Text; confirmation=$controls.LabCreateConfirmation.Text }
    }.GetNewClosure())
    $controls.BrowseLabAfter.Add_Click({ & $pickFile 'LabAfter' 'JSON (*.json)|*.json' }.GetNewClosure())
    $controls.BrowseLabEvidence.Add_Click({ & $pickFile 'LabEvidence' 'Archivos de evidencia (*.*)|*.*' }.GetNewClosure())
    $labAction = {
        param([string]$Task)
        $summary = $state.labSummary
        if (-not $summary -or -not $summary.nextStep -or $controls.LabCoordinatorFolder.Text -ine $state.labFolder) { & $showError 'Consulte nuevamente el ensayo.'; return }
        if ($Task -eq 'RunSafe') {
            $Task = switch ($summary.nextStep.id) { 'prepare' { 'LabPrepare' }; 'validate' { 'LabValidate' }; default { '' } }
            if (-not $Task) { & $showError 'Esta etapa requiere la consola.'; return }
        }
        & $startTask $Task @{ folder=$state.labFolder; step=$summary.nextStep.id; expectedStatus=$summary.status; resultHash=$summary.nextStep.resultSha256
            confirmation=$controls.LabActionConfirmation.Text; evidence=$controls.LabEvidence.Text; after=$controls.LabAfter.Text
            arguments=$controls.LabArguments.Text; argumentsHash=$controls.LabArgumentsHash.Text; license=$controls.LabLicense.Text
            sql=$controls.LabSql.Text; sqlName=$controls.LabSqlName.Text; preflight=$controls.LabPreflight.Text; preflightHash=$controls.LabPreflightHash.Text
            binding=$controls.LabBinding.Text; bindingHash=$controls.LabBindingHash.Text }
    }.GetNewClosure()
    $controls.RunLabSafeStep.Add_Click({ & $labAction 'RunSafe' }.GetNewClosure())
    $controls.ReviewLabStep.Add_Click({ & $labAction 'LabReview' }.GetNewClosure())
    $controls.AbandonLab.Add_Click({ & $labAction 'LabAbandon' }.GetNewClosure())
    $controls.BrowseLabArguments.Add_Click({ & $pickFile 'LabArguments' 'XML (*.xml)|*.xml' }.GetNewClosure())
    $controls.BrowseLabLicense.Add_Click({ & $pickFile 'LabLicense' 'LIC (*.lic)|*.lic' }.GetNewClosure())
    $controls.LabDiscover.Add_Click({ & $labAction 'LabDiscover' }.GetNewClosure())
    $controls.LabInstall.Add_Click({ & $labAction 'LabInstall' }.GetNewClosure())
    $controls.LabRestorePreflight.Add_Click({ & $labAction 'LabRestorePreflight' }.GetNewClosure())
    $controls.BrowseLabPreflight.Add_Click({ & $pickFile 'LabPreflight' 'JSON (*.json)|*.json' }.GetNewClosure())
    $controls.BrowseLabBinding.Add_Click({ & $pickFile 'LabBinding' 'Archivos de evidencia (*.*)|*.*' }.GetNewClosure())
    $controls.LabRestore.Add_Click({ & $labAction 'LabRestore' }.GetNewClosure())
    $controls.LabCoordinatorFolder.Add_TextChanged({ & $clearFunctional }.GetNewClosure())
    $controls.FunctionalEvidenceFolder.Add_TextChanged({ & $clearFunctional }.GetNewClosure())
    $controls.FunctionalDraftFile.Add_TextChanged({ & $clearFunctional }.GetNewClosure())
    $controls.BrowseFunctionalEvidence.Add_Click({ & $pickFolder 'FunctionalEvidenceFolder' }.GetNewClosure())
    $controls.BrowseFunctionalDraft.Add_Click({ & $pickFile 'FunctionalDraftFile' 'JSON (*.json)|*.json' }.GetNewClosure())
    $controls.LoadFunctional.Add_Click({
        if ($state.worker -or $state.console) { return }
        & $clearFunctional
        & $startTask 'LoadFunctional' @{ folder=$controls.LabCoordinatorFolder.Text; resultsFile=$controls.FunctionalDraftFile.Text; evidenceFolder=$controls.FunctionalEvidenceFolder.Text }
    }.GetNewClosure())
    $controls.FunctionalChecks.Add_SelectionChanged({
        $row = $controls.FunctionalChecks.SelectedItem
        $state.functionalAttachment = $null
        $controls.FunctionalFile.Clear()
        $controls.FunctionalHash.Text = ''
        $controls.FunctionalResult.IsEnabled = [bool]$row
        $controls.BrowseFunctionalFile.IsEnabled = [bool]$row
        $controls.ApplyFunctional.IsEnabled = [bool]$row
        if ($row) {
            $controls.FunctionalInstruction.Text = $row.instruction
            $controls.FunctionalResult.SelectedIndex = switch ($row.result) { 'passed' { 1 }; 'failed' { 2 }; default { 0 } }
            if ($row.evidenceFile) {
                $state.functionalAttachment = [pscustomobject]@{ evidenceFile=$row.evidenceFile; evidenceSha256=$row.evidenceSha256 }
                $controls.FunctionalFile.Text = $row.evidenceFile
                $controls.FunctionalHash.Text = $row.evidenceSha256
            }
        }
        else { $controls.FunctionalInstruction.Text = 'Seleccione una comprobacion.' }
    }.GetNewClosure())
    $controls.BrowseFunctionalFile.Add_Click({
        if ($state.worker -or $state.console -or -not $controls.FunctionalChecks.SelectedItem) { return }
        $dialog = New-Object Microsoft.Win32.OpenFileDialog
        $dialog.CheckFileExists = $true
        $dialog.Filter = 'Evidencia (*.txt;*.json;*.csv;*.png;*.jpg;*.jpeg;*.pdf;*.mp4)|*.txt;*.json;*.csv;*.png;*.jpg;*.jpeg;*.pdf;*.mp4'
        if ($dialog.ShowDialog($window) -eq $true) {
            $state.functionalAttachment = $null
            $controls.FunctionalFile.Clear()
            $controls.FunctionalHash.Text = ''
            & $startTask 'AttachFunctional' @{ evidenceFolder=$controls.FunctionalEvidenceFolder.Text; file=$dialog.FileName; checkId=$controls.FunctionalChecks.SelectedItem.id }
        }
    }.GetNewClosure())
    $controls.ApplyFunctional.Add_Click({
        $row = $controls.FunctionalChecks.SelectedItem
        if (-not $state.functionalDraft -or -not $row) { return }
        $result = [string]$controls.FunctionalResult.SelectedItem.Tag
        if ($result -ne 'not-tested' -and -not $state.functionalAttachment) { & $showError 'Adjunte evidencia antes de registrar una prueba aprobada o fallida.'; return }
        $row.result = $result
        $row.evidenceFile = if ($result -eq 'not-tested') { '' } else { $state.functionalAttachment.evidenceFile }
        $row.evidenceSha256 = if ($result -eq 'not-tested') { '' } else { $state.functionalAttachment.evidenceSha256 }
        $controls.FunctionalChecks.Items.Refresh()
        $controls.FunctionalConfirmation.Clear()
        & $refreshFunctional
    }.GetNewClosure())
    $controls.SaveFunctional.Add_Click({
        if (-not $state.functionalDraft -or $state.functionalFolder -ine $controls.LabCoordinatorFolder.Text) { & $showError 'Cargue nuevamente el expediente.'; return }
        if ([string]::IsNullOrWhiteSpace($controls.FunctionalOperator.Text)) { & $showError 'Indique el responsable de pruebas.'; return }
        $state.functionalDraft.operator = $controls.FunctionalOperator.Text.Trim()
        & $startTask 'SaveFunctional' @{ workspace=$controls.Workspace.Text; folder=$state.functionalFolder; draft=$state.functionalDraft; evidenceFolder=$controls.FunctionalEvidenceFolder.Text; confirmation=$controls.FunctionalConfirmation.Text }
    }.GetNewClosure())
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
    if ($SmokeTest) { $window.Close(); Write-Output 'WPF desktop controls and handlers loaded.'; return }
    if ($InteractionTest) {
        # Synthetic WPF events only, no network, SQL, installers or production data.
        $fixture = Join-Path ([IO.Path]::GetTempPath()) ('DMS-UI-' + [guid]::NewGuid().ToString('N'))
        try {
            $null = New-Item -ItemType Directory -Path $fixture
            $plan = Join-Path $fixture 'plan.json'
            [IO.File]::WriteAllText($plan,'{"schemaVersion":1,"status":"blocked-planning-only","executionAllowed":false,"origin":"FIX-A","destination":"FIX-B","operation":"Migrate"}')
            $clickAndWait = {
                param($Button)
                $Button.RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
                $watch = [Diagnostics.Stopwatch]::StartNew()
                while ($state.worker -and $watch.Elapsed.TotalSeconds -lt 30) {
                    $window.Dispatcher.Invoke([Action]{},[Windows.Threading.DispatcherPriority]::Background)
                    Start-Sleep -Milliseconds 40
                }
                if ($state.worker) { throw 'WPF interaction test timed out.' }
            }
            & $clickAndWait $controls.RunPlan
            if ($controls.Status.Text -notlike 'Error*' -or $controls.Output.Text -notmatch 'carpeta de trabajo') { throw ("Missing workspace validation not displayed: " + $controls.Status.Text + " / " + $controls.Output.Text) }
            $controls.Workspace.Text = Join-Path $fixture 'not-created'
            & $clickAndWait $controls.RunPlan
            if ($controls.Status.Text -notlike 'Error*' -or $controls.Output.Text -notmatch 'carpeta de trabajo') { throw ("Worker path validation not displayed: " + $controls.Status.Text + " / " + $controls.Output.Text) }
            $controls.Workspace.Text = $fixture
            $controls.PlanFile.Text = $plan
            $controls.WorkflowMode.SelectedIndex = 1
            & $clickAndWait $controls.CreateWorkflow
            if (-not $state.workflowSummary -or $state.workflowSummary.revision -ne 0 -or -not $controls.ApplyWorkflowAction.IsEnabled) { throw 'Workflow creation binding failed.' }
            & $clickAndWait $controls.ApplyWorkflowAction
            if (-not $state.workflowSummary -or $state.workflowSummary.revision -ne 1 -or $state.workflowSummary.nextStep.status -ne 'running') { throw 'Workflow begin binding failed.' }
            & $clickAndWait $controls.ApplyWorkflowAction
            if (-not $state.workflowSummary -or $state.workflowSummary.revision -ne 2 -or $controls.WorkflowProgress.Value -le 0) { throw 'Workflow approve/progress binding failed.' }
            $saved = $controls.WorkflowFolder.Text
            $controls.WorkflowFolder.Text = $fixture
            if ($controls.ApplyWorkflowAction.IsEnabled) { throw 'Stale workflow action remains enabled.' }
            $controls.WorkflowFolder.Text = $saved
            & $clickAndWait $controls.LoadWorkflow
            if (-not $state.workflowSummary -or $state.workflowSummary.revision -ne 2) { throw 'Reopen workflow binding failed.' }
            $controls.UpgradeEdition.Text = 'Professional+'
            $controls.UpgradeFrom.Text = '2024 R2'
            $controls.UpgradeTo.Text = '2026 R2'
            $controls.UpgradeWindows.Text = '2022'
            $controls.UpgradeSql.Text = '2022'
            $controls.UpgradeRuntimes.Text = '8,10'
            & $clickAndWait $controls.AssessUpgrade
            if ($controls.Status.Text -like 'Error*' -or -not $state.lastFolder) { throw ("Upgrade assessment UI failed: " + $controls.Output.Text) }
            $upgradeReport = Get-Content -LiteralPath (Join-Path $state.lastFolder 'upgrade-assessment.json') -Raw | ConvertFrom-Json
            if ($upgradeReport.executionAllowed -ne $false -or $upgradeReport.route.status -ne 'route-unverified') { throw 'Upgrade assessment must remain blocked.' }
            # No SQL calls: verify input review with synthetic local files and
            # guard against a backup before the database list is observed.
            $backupProfile = Join-Path $fixture 'backup-origin.json'
            $backupCnf = Join-Path $fixture 'fixture.cnf'
            [IO.File]::WriteAllText($backupProfile,'{"schemaVersion":1,"computerName":"FIX-A","operatorRole":"Origin","detectedRoles":["ManagementServer"],"status":"collected","probes":[]}')
            [IO.File]::WriteAllText($backupCnf,'synthetic CNF; not a real configuration')
            $controls.OriginProfile.Text = $backupProfile
            $controls.BackupCnf.Text = $backupCnf
            & $clickAndWait $controls.ReviewBackupInputs
            if (-not $state.backupInputs -or $controls.CreateBackup.IsEnabled) { throw ("Backup review or selection guard failed: " + $controls.Output.Text) }
            $controls.BackupCnf.Text = $plan
            if ($state.backupInputs -or $controls.CreateBackup.IsEnabled) { throw 'Stale backup input remained valid.' }
            $guardResult = & $taskPath -Root $Root -Task 'CreateBackup' -InputData @{ workspace=$fixture; confirmation='INVALID' }
            if ($guardResult.status -ne 'desktop-error' -or $guardResult.message -notmatch 'CREAR RESPALDO SQL') { throw 'Backup confirmation guard failed.' }
            # Synthetic lab journal: exercise load/abandon, never invoke installation/restore.
            $lab = Join-Path $fixture 'lab'
            $null = New-Item -ItemType Directory -Path $lab
            $config = [pscustomobject]@{ schemaVersion=1; mode='IsolatedSameVersionLab'; host=$env:COMPUTERNAME; originHost='SYNTHETIC-A'; destinationHost='SYNTHETIC-B'; productionApproved=$false }
            [IO.File]::WriteAllText((Join-Path $lab 'lab-coordinator.json'),(ConvertTo-Json -InputObject $config))
            $controls.LabCoordinatorFolder.Text = $lab
            & $clickAndWait $controls.LoadLabCoordinator
            if (-not $state.labSummary -or $state.labSummary.status -ne 'pending' -or -not $controls.RunLabSafeStep.IsEnabled -or $controls.ReviewLabStep.IsEnabled) { throw ("Lab load binding failed: " + $controls.Output.Text) }
            if ($controls.LabDiscover.IsEnabled -or $controls.LabInstall.IsEnabled -or $controls.LabRestorePreflight.IsEnabled -or $controls.LabRestore.IsEnabled) { throw 'Later laboratory operations must remain disabled.' }
            foreach ($task in @('LabDiscover','LabInstall','LabRestorePreflight','LabRestore')) {
                $guardResult = & $taskPath -Root $Root -Task $task -InputData @{ folder=$lab; step='prepare'; expectedStatus='pending'; confirmation='INVALID' }
                if ($guardResult.status -ne 'desktop-error') { throw 'Unsafe stage dispatch was not blocked.' }
            }
            $controls.LabActionConfirmation.Text = 'ABANDONAR'
            $controls.LabEvidence.Text = $plan
            & $clickAndWait $controls.AbandonLab
            if (-not $state.labSummary -or $state.labSummary.status -ne 'abandoned' -or $controls.RunLabSafeStep.IsEnabled -or $controls.AbandonLab.IsEnabled) { throw ("Lab abandon binding failed: " + $controls.Output.Text) }
            & $clickAndWait $controls.LoadFunctional
            if ($state.functionalDraft -or $controls.SaveFunctional.IsEnabled -or $controls.Status.Text -notlike 'Error*') { throw 'Abandoned lab functional gate failed.' }
            $attachmentPath = Join-Path $fixture 'functional.txt'
            [IO.File]::WriteAllText($attachmentPath,'Synthetic attachment only.')
            $attachmentResult = & $taskPath -Root $Root -Task 'AttachFunctional' -InputData @{ evidenceFolder=$fixture; file=$attachmentPath; checkId='fixture-check' }
            if ($attachmentResult.status -ne 'attachment-hashed' -or $attachmentResult.attachment.evidenceSha256 -ne (Get-FileHash -LiteralPath $attachmentPath -Algorithm SHA256).Hash) { throw 'Attachment worker failed.' }
            $state.functionalDraft = [pscustomobject]@{ operator=''; checks=@([pscustomobject]@{ id='fixture-check'; instruction='Synthetic only'; result='not-tested'; evidenceFile=''; evidenceSha256='' }) }
            $controls.FunctionalChecks.ItemsSource = @($state.functionalDraft.checks)
            $controls.FunctionalChecks.SelectedIndex = 0
            $controls.FunctionalResult.SelectedIndex = 1
            & $clickAndWait $controls.ApplyFunctional
            if ($state.functionalDraft.checks[0].result -ne 'not-tested') { throw 'Evidence-less editor pass accepted.' }
            $state.functionalAttachment = $attachmentResult.attachment
            & $clickAndWait $controls.ApplyFunctional
            if ($state.functionalDraft.checks[0].result -ne 'passed' -or $controls.FunctionalCounts.Text -notmatch 'Aprobadas: 1') { throw 'Functional editor binding failed.' }
            $controls.FunctionalEvidenceFolder.Text = $fixture
            if ($state.functionalDraft -or $controls.SaveFunctional.IsEnabled) { throw 'Changing evidence folder did not invalidate draft.' }
            if ($controls.MoveBegin.IsEnabled -or $controls.MoveRecord.IsEnabled -or $controls.MoveTemplate.IsEnabled -or $controls.MoveReconcile.IsEnabled) { throw 'Unloaded recorder journal must remain disabled.' }
            & $clickAndWait $controls.MovePlan
            if ($controls.Status.Text -notlike 'Error*' -or $controls.Output.Text -notmatch 'Confirme exactamente') { throw 'Recorder plan confirmation gate failed.' }
            $controls.MoveFolder.Text = $fixture
            $controls.MoveHash.Text = 'bad-hash'
            & $clickAndWait $controls.MoveStatus
            if ($controls.Status.Text -notlike 'Error*' -or $controls.MoveBegin.IsEnabled -or $controls.MoveRecord.IsEnabled) { throw 'Recorder journal invalid hash gate failed.' }
            if ($controls.MoveLoadReview.IsEnabled -or $controls.MoveSaveReview.IsEnabled -or $controls.MoveHistoryPreLoad.IsEnabled -or $controls.MoveHistoryPostLoad.IsEnabled -or $controls.MoveHistoryPreAssess.IsEnabled -or $controls.MoveHistoryPostAssess.IsEnabled) { throw 'Unloaded move editor must stay disabled.' }
            $state.moveDraft = [pscustomobject]@{ operator=''; checks=@([pscustomobject]@{ id='move-fixture'; instruction='Synthetic only'; result='not-tested'; evidenceFile=''; evidenceSha256='' }) }
            $controls.MoveChecks.ItemsSource = @($state.moveDraft.checks)
            $controls.MoveChecks.SelectedIndex = 0
            $controls.MoveCheckResult.SelectedIndex = 1
            & $clickAndWait $controls.MoveApplyCheck
            if ($state.moveDraft.checks[0].result -ne 'not-tested') { throw 'Move editor accepted pass without evidence.' }
            $state.moveAttachment = $attachmentResult.attachment
            & $clickAndWait $controls.MoveApplyCheck
            if ($state.moveDraft.checks[0].result -ne 'passed' -or $controls.MoveReviewCounts.Text -notmatch 'Aprobadas: 1') { throw 'Move editor binding failed.' }
            $controls.MoveEvidence.Text = $fixture
            if ($state.moveDraft -or $controls.MoveSaveReview.IsEnabled) { throw 'Evidence path change must invalidate move draft.' }
            if ($controls.PilotLoad.IsEnabled -or $controls.PilotSubmit.IsEnabled -or $controls.PilotObserve.IsEnabled) { throw 'Unloaded pilot actions must stay disabled.' }
            $controls.PilotToken.Password='synthetic-only'
            $controls.PilotGateway.Text='https://localhost'
            if ($controls.PilotToken.Password.Length -ne 0) { throw 'Gateway edit must clear token.' }
            & $clickAndWait $controls.DashMoveNav
            if ($controls.Pages.SelectedItem -ne $controls.PageMove) { throw 'Dashboard navigation failed.' }
            $controls.Pages.SelectedItem=$controls.PageAudit
            $controls.DashLab.Clear()
            $controls.DashMove.Clear()
            & $clickAndWait $controls.DashRefresh
            if (@($controls.DashRows.ItemsSource).Count -lt 3 -or $controls.DashStatus.Text -ne 'integration-status-observed') { throw 'Dashboard empty status failed.' }
            $controls.DashHash.Text='changed'
            if ($null -ne $controls.DashRows.ItemsSource) { throw 'Dashboard retained stale result.' }
            $controls.DashLab.Clear()
            & $clickAndWait $controls.DashAudit
            if ($controls.Status.Text -notlike 'Error*' -or $controls.DashReport.Text) { throw 'Dashboard invalid input gate failed.' }
            & $clickAndWait $controls.DashCutNav
            if ($controls.Pages.SelectedItem -ne $controls.PageCut -or $controls.CutBegin.IsEnabled -or $controls.CutRecord.IsEnabled) { throw 'Cutover navigation or initial gate failed.' }
            & $clickAndWait $controls.CutPlan
            if ($controls.Status.Text -notlike 'Error*' -or $controls.CutRecord.IsEnabled) { throw 'Cutover confirmation gate failed.' }
            & $clickAndWait $controls.DashAssistNav
            if ($controls.Pages.SelectedItem -ne $controls.PageAssist -or $controls.Pages.Items[0] -ne $controls.PageAssist) { throw 'Assisted workflow must be first.' }
            $expectedPages=@('PageAssist','PageInventory','PagePlan','PageBackup','PagePrepare','PageWorkflow','PageLab','PageFunctional','PageCut','PageMove','PageAudit')
            for ($i=0;$i -lt $expectedPages.Count;$i++) {
                if ($controls.Pages.Items[$i].Name -cne $expectedPages[$i] -or $controls.Pages.Items[$i].Header -notlike "$($i+1).*") { throw 'Numbered tab order invalid.' }
            }
            $controls.AssistA.Text='FIX-A'; $controls.AssistB.Text='FIX-B'; $controls.AssistOperator.Text='Synthetic'
            $controls.AssistPlanConfirm.Text='CREAR GUIA ASISTIDA'
            & $clickAndWait $controls.AssistPlan
            if (-not $controls.AssistBegin.IsEnabled -or $controls.AssistRecord.IsEnabled -or -not $state.assistNext -or $state.assistNext.id -ne 'inventory') { throw ('Assisted initial state failed: '+$controls.Output.Text) }
            & $clickAndWait $controls.AssistNavigate
            if ($controls.Pages.SelectedItem -ne $controls.PageInventory) { throw 'Assisted inventory navigation failed.' }
            Write-Output 'WPF synthetic interaction checks passed.'
        }
        finally {
            $timer.Stop()
            if ($state.worker) { $state.worker.Stop(); $state.worker.Dispose(); $state.worker = $null }
            if ($state.token) { $state.token.Dispose(); $state.token = $null }
            $window.Close()
            if (Test-Path -LiteralPath $fixture) { Remove-Item -LiteralPath $fixture -Recurse -Force }
        }
        return
    }
    try { $null = $window.ShowDialog() }
    finally { $timer.Stop() }
}
Export-ModuleMember -Function Start-MigrationDesktop

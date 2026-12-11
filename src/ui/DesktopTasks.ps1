# Responsibility: execute only named desktop operations in a worker runspace.
# No arbitrary command text, installer execution or production mutation.
param([string]$Root,[string]$Task,[hashtable]$InputData)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
# Only fixed, localized validation messages cross the UI boundary. Never
# display raw SQL/API errors or credentials. Recheck inputs in the worker.
function Get-DesktopLocalItem {
    param([string]$Path,[ValidateSet('File','Folder')][string]$Kind,[string]$Label,[string[]]$Extensions)
    if ([string]::IsNullOrWhiteSpace($Path) -or $Path -notmatch '^[A-Za-z]:\\') { throw "DMS_INPUT: Seleccione una ruta local absoluta para $Label." }
    try {
        $local = Assert-PackageLocalPath -Path $Path
        $item = Get-Item -LiteralPath $local -Force -ErrorAction Stop
    }
    catch { throw "DMS_INPUT: Ruta no disponible o no admitida para $Label." }
    if (($Kind -eq 'Folder' -and -not $item.PSIsContainer) -or
        ($Kind -eq 'File' -and ($item.PSIsContainer -or $item.Length -lt 1))) { throw "DMS_INPUT: Seleccione un elemento valido para $Label." }
    if ($Extensions -and $item.Extension -notin $Extensions) { throw "DMS_INPUT: Extension de archivo no admitida para $Label." }
    return $local
}
try {
foreach ($name in @('Workspace','Inventory','AdvancedInventory','Planning','BackupPackage','DestinationPreparation','WorkflowState')) {
    Import-Module (Join-Path $Root "src/$name.psm1") -ErrorAction Stop
}
$workspace = $null
if ($Task -in @('Inventory','Plan','Prepare','CreateWorkflow','AssessUpgrade','AssessSwap','CreateLabCoordinator','CreateBackup','SaveFunctional')) {
    $workspace = Get-DesktopLocalItem -Path $InputData.workspace -Kind Folder -Label 'la carpeta de trabajo'
}
switch ($Task) {
    'AssistedMigration' {
        $mode=$InputData.mode
        if ($mode -cnotin @('Plan','Status','Begin','Record','CopyPackage','VerifyReceivedPackage')) { throw 'DMS_INPUT: Accion asistida no admitida.' }
        $params=@{ Mode=$mode }
        if ($mode -in @('Plan','CopyPackage','VerifyReceivedPackage')) {
            $params.OutputRoot=Get-DesktopLocalItem -Path $InputData.workspace -Kind Folder -Label 'la carpeta de trabajo'
            $params.Confirmation=$InputData.confirmation
            if ($mode -eq 'Plan') {
                if ($InputData.confirmation -cne 'CREAR GUIA ASISTIDA') { throw 'DMS_INPUT: Confirme CREAR GUIA ASISTIDA.' }
                $params.HostA=$InputData.a; $params.HostB=$InputData.b; $params.Operator=$InputData.operator
            } else {
                $expected=if ($mode -eq 'CopyPackage') { 'COPIAR PAQUETE VERIFICADO' } else { 'VERIFICAR PAQUETE RECIBIDO' }
                if ($InputData.confirmation -cne $expected) { throw ('DMS_INPUT: Confirme '+$expected+'.') }
                $params.PackageFolder=Get-DesktopLocalItem -Path $InputData.package -Kind Folder -Label 'el paquete original'
                $params.ManifestHash=$InputData.manifest
            }
        } else {
            $params.JournalFolder=Get-DesktopLocalItem -Path $InputData.folder -Kind Folder -Label 'el diario asistido'
            if ($InputData.hash -notmatch '\A[A-Fa-f0-9]{64}\z') { throw 'DMS_INPUT: Indique el SHA-256 original del plan.' }
            $params.PlanHash=$InputData.hash
            if ($mode -in @('Begin','Record')) { $params.StepId=$InputData.step; $params.Confirmation=$InputData.confirmation }
            if ($mode -eq 'Record') { $params.Result=$InputData.result; $params.EvidenceFile=Get-DesktopLocalItem -Path $InputData.evidence -Kind File -Label 'la evidencia' }
        }
        $runner=Join-Path $Root 'Start-AssistedMigration.ps1'
        $answer=& $runner @params
        if ($mode -in @('CopyPackage','VerifyReceivedPackage')) { return [pscustomobject]@{ folder=$answer.folder; status=$answer.status; message='Integridad de paquete verificada. No autoriza restaurar.'; assistCopy=$answer.folder } }
        $folder=if ($mode -eq 'Plan') { $answer.folder } else { $params.JournalFolder }
        $hash=if ($mode -eq 'Plan') { $answer.planHash } else { $params.PlanHash }
        $summary=if ($mode -eq 'Status') { $answer } else { & $runner -Mode Status -JournalFolder $folder -PlanHash $hash }
        return [pscustomobject]@{ folder=$folder; status=$summary.status; message='Registro asistido. No ejecuta ni autoriza cambios en Milestone.'; assistSummary=$summary; assistHash=$hash }
    }
    'IntegrationStatus' {
        $rows=New-Object 'System.Collections.Generic.List[object]'
        if ([string]::IsNullOrWhiteSpace($InputData.lab)) {
            $rows.Add([pscustomobject]@{ stage='Gestion'; status='Sin expediente'; detail='Seleccione el coordinador.' })
        } else {
            Import-Module (Join-Path $Root 'src/LabCoordinator.psm1') -ErrorAction Stop
            $lab=Get-DesktopLocalItem -Path $InputData.lab -Kind Folder -Label 'el coordinador'
            $summary=Get-LabCoordinatorStatus -Folder $lab
            $done=@($summary.steps | Where-Object status -eq 'reviewed').Count
            $rows.Add([pscustomobject]@{ stage='Gestion'; status=$summary.status; detail=("$done / "+@($summary.steps).Count+' etapas revisadas') })
        }
        if ([string]::IsNullOrWhiteSpace($InputData.move)) {
            $rows.Add([pscustomobject]@{ stage='Traslado'; status='Sin expediente'; detail='Seleccione diario y hash original.' })
        } else {
            $journal=Get-DesktopLocalItem -Path $InputData.move -Kind Folder -Label 'el diario de traslado'
            if ($InputData.hash -notmatch '\A[A-Fa-f0-9]{64}\z') { throw 'DMS_INPUT: Introduzca el SHA-256 original del plan.' }
            $summary=& (Join-Path $Root 'Start-RecorderTransition.ps1') -Mode Status -JournalFolder $journal -PlanHash $InputData.hash
            $rows.Add([pscustomobject]@{ stage='Traslado'; status=$summary.status; detail=("$($summary.reviewedBatches) / $($summary.totalBatches) lotes revisados") })
            $rows.Add([pscustomobject]@{ stage='Historico previo'; status=if ($summary.preHistoryRegistered) { 'Referencia presente' } else { 'Sin referencia' }; detail='Se revalida durante auditoria.' })
        }
        $rows.Add([pscustomobject]@{ stage='Validacion funcional e historica'; status='Sin auditar'; detail='Genere auditoria integral para verificar resultados.' })
        $rows.Add([pscustomobject]@{ stage='Produccion'; status='Bloqueada'; detail='Ensayo real y aprobacion independiente pendientes.' })
        return [pscustomobject]@{ folder=$null; status='integration-status-observed'; message='Consulta independiente de diarios; no certifica correspondencia.'; integrationRows=@($rows.ToArray()); integrationBlockers=@('Correlacion integral pendiente.'); integrationReport='' }
    }
    'IntegrationAudit' {
        $rootOutput=Get-DesktopLocalItem -Path $InputData.workspace -Kind Folder -Label 'la carpeta de trabajo'
        $lab=Get-DesktopLocalItem -Path $InputData.lab -Kind Folder -Label 'el coordinador'
        $functional=Get-DesktopLocalItem -Path $InputData.functional -Kind File -Label 'los resultados funcionales' -Extensions @('.json')
        $functionalEvidence=Get-DesktopLocalItem -Path $InputData.functionalEvidence -Kind Folder -Label 'las evidencias funcionales'
        $journal=Get-DesktopLocalItem -Path $InputData.move -Kind Folder -Label 'el diario de traslado'
        if ($InputData.hash -notmatch '\A[A-Fa-f0-9]{64}\z') { throw 'DMS_INPUT: Introduzca el SHA-256 original del plan.' }
        $profile=Get-DesktopLocalItem -Path $InputData.profile -Kind File -Label 'el perfil Destination actual' -Extensions @('.json')
        $history=Get-DesktopLocalItem -Path $InputData.history -Kind File -Label 'los resultados historicos' -Extensions @('.json')
        $historyEvidence=Get-DesktopLocalItem -Path $InputData.historyEvidence -Kind Folder -Label 'las evidencias historicas'
        $result=& (Join-Path $Root 'Start-IntegrationReview.ps1') -LabFolder $lab -FunctionalResults $functional -FunctionalEvidenceFolder $functionalEvidence -JournalFolder $journal -PlanHash $InputData.hash -CurrentProfile $profile -HistoryResults $history -HistoryEvidenceFolder $historyEvidence -OutputRoot $rootOutput
        $reportPath=Get-DesktopLocalItem -Path $result.path -Kind File -Label 'el informe integral' -Extensions @('.json')
        if ((Get-Item -LiteralPath $reportPath).Length -gt 32MB) { throw 'Integration report too large.' }
        $bytes=[IO.File]::ReadAllBytes($reportPath)
        $sha=[Security.Cryptography.SHA256]::Create()
        try { $actual=[BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','') }
        finally { $sha.Dispose() }
        if ($actual -ne $result.sha256) { throw 'Integration report changed.' }
        $report=[Text.Encoding]::UTF8.GetString($bytes).TrimStart([char]0xFEFF) | ConvertFrom-Json
        if ($report.mode -ne 'IntegratedLabEvidenceReviewOnly' -or $report.productionApproved -ne $false -or $report.retirementAllowed -ne $false) { throw 'Unexpected integration report.' }
        $rows=@(
            [pscustomobject]@{ stage='Gestion'; status='Base revisada'; detail='Coordinador y manifiesto revalidados.' }
            [pscustomobject]@{ stage='Validacion funcional'; status=$report.functionalAssessment.status; detail=("$($report.functionalAssessment.counts.passed) aprobadas / $($report.functionalAssessment.counts.total) comprobaciones") }
            [pscustomobject]@{ stage='Correlacion de identidad'; status=$report.comparison.status; detail=("$(@($report.comparison.issues).Count) diferencias") }
            [pscustomobject]@{ stage='Traslado'; status=$report.transition.status; detail=("$($report.transition.reviewedBatches) / $($report.transition.totalBatches) lotes") }
            [pscustomobject]@{ stage='Historico'; status=if ($report.historyReportPath) { 'Informe generado' } else { 'Sin evaluar' }; detail='Consulte expediente y bloqueos; no certifica cobertura.' }
            [pscustomobject]@{ stage='Produccion'; status='Bloqueada'; detail='Sin certificacion real ni autorizacion de retiro.' }
        )
        return [pscustomobject]@{ folder=$result.folder; path=$reportPath; status=$result.status; message='Auditoria de evidencias, no autorizacion de produccion.'; integrationRows=$rows; integrationBlockers=@($report.blockers)+@($report.comparison.issues)+@($report.outstandingRealValidation); integrationReport=("$reportPath | SHA-256: "+$actual) }
    }
    { $_ -in @('LoadMoveReview','SaveMoveReview') } {
        Import-Module (Join-Path $Root 'src/FunctionalEvidence.psm1') -ErrorAction Stop
        $folder = Get-DesktopLocalItem -Path $InputData.folder -Kind Folder -Label 'el diario de traslado'
        if ($InputData.hash -notmatch '\A[A-Fa-f0-9]{64}\z') { throw 'DMS_INPUT: Introduzca el SHA-256 original del plan.' }
        $evidence = Get-DesktopLocalItem -Path $InputData.evidence -Kind Folder -Label 'las evidencias del lote'
        if ($Task -eq 'SaveMoveReview' -and $InputData.confirmation -cne 'GUARDAR REVISION DE LOTE') { throw 'DMS_INPUT: Confirme GUARDAR REVISION DE LOTE.' }
        $runner = Join-Path $Root 'Start-RecorderTransition.ps1'
        $kind=if ($InputData.ContainsKey('reviewKind')) { $InputData.reviewKind } else { 'batch' }
        if ($kind -cnotin @('batch','pre','post','pilot')) { throw 'DMS_INPUT: Tipo de revision no admitido.' }
        if ($kind -eq 'batch') {
            $open = & $runner -Mode Template -JournalFolder $folder -PlanHash $InputData.hash
            $templatePath=$open.reviewTemplate
        } elseif ($kind -eq 'pilot') {
            $lab=Get-DesktopLocalItem -Path $InputData.lab -Kind Folder -Label 'el coordinador de laboratorio'
            $open=& $runner -Mode ApiPilotTemplate -JournalFolder $folder -PlanHash $InputData.hash -LabFolder $lab
            $templatePath=$open.path
        } else {
            $profile=Get-DesktopLocalItem -Path $InputData.profile -Kind File -Label 'el perfil Destination actual' -Extensions @('.json')
            $mode=if ($kind -eq 'pre') { 'HistoryPreTemplate' } else { 'HistoryTemplate' }
            $open=& $runner -Mode $mode -JournalFolder $folder -PlanHash $InputData.hash -Profile $profile
            $templatePath=$open.path
        }
        $template = Get-Content -LiteralPath $templatePath -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($Task -eq 'LoadMoveReview') {
            $draft = $template
            if ($InputData.review) {
                $path = Get-DesktopLocalItem -Path $InputData.review -Kind File -Label 'el borrador del lote' -Extensions @('.json')
                if ((Get-Item -LiteralPath $path).Length -gt 32MB) { throw 'DMS_INPUT: El borrador supera 32 MB.' }
                $bytes = [IO.File]::ReadAllBytes($path)
                if ($bytes.Length -gt 32MB) { throw 'DMS_INPUT: El borrador supera 32 MB.' }
                $draft = [Text.Encoding]::UTF8.GetString($bytes).TrimStart([char]0xFEFF) | ConvertFrom-Json
                $null = Test-LabFunctionalEvidence -Template $template -Results $draft -EvidenceFolder $evidence
            }
            return [pscustomobject]@{ folder=$null; status='move-review-loaded'; message='Registre solo pruebas observadas.'; moveDraft=$draft; moveReviewKind=$kind }
        }
        $workspace = Get-DesktopLocalItem -Path $InputData.workspace -Kind Folder -Label 'la carpeta de trabajo'
        $draft = $InputData.draft
        $report = Test-LabFunctionalEvidence -Template $template -Results $draft -EvidenceFolder $evidence
        $output = New-MigrationWorkspace -Root $workspace
        $draftPath = Join-Path $output ($kind+'-review-draft.json')
        Write-MigrationJson -Path $draftPath -Data $draft
        return [pscustomobject]@{ folder=$output; status='move-review-draft-saved'; message=("Borrador guardado; lote no cerrado. Aprobadas: " + $report.counts.passed + " | Fallidas: " + $report.counts.failed + " | Pendientes: " + $report.counts.pending); moveSaved=$draftPath; moveSavedKind=$kind; moveSavedHash=(Get-FileHash -LiteralPath $draftPath -Algorithm SHA256).Hash }
    }
    'RoleCutover' {
        $mode=$InputData.mode
        if ($mode -cnotin @('Plan','Begin','Status','Observe','Template','Record','LoadDraft','SaveDraft')) { throw 'DMS_INPUT: Accion de corte no admitida.' }
        $runner=Join-Path $Root 'Start-RoleCutover.ps1'
        $parameters=@{ Mode=$mode }
        if ($mode -in @('Plan','Begin','Record')) {
            $expected=@{ Plan='PLANIFICAR CORTE AISLADO'; Begin='REGISTRAR CORTE AISLADO'; Record='REGISTRAR RESULTADO DE CORTE' }
            if ($InputData.confirmation -cne $expected[$mode]) { throw 'DMS_INPUT: Confirme exactamente la accion de corte.' }
            $parameters.Confirmation=$InputData.confirmation
        }
        if ($mode -in @('Plan','Begin','Observe','Record')) {
            $parameters.ProfileA=Get-DesktopLocalItem -Path $InputData.a -Kind File -Label 'el perfil A' -Extensions @('.json')
            $parameters.ProfileB=Get-DesktopLocalItem -Path $InputData.b -Kind File -Label 'el perfil B' -Extensions @('.json')
        }
        if ($mode -eq 'Plan') {
            $parameters.OutputRoot=Get-DesktopLocalItem -Path $InputData.workspace -Kind Folder -Label 'la carpeta de trabajo'
            $parameters.PackageFolder=Get-DesktopLocalItem -Path $InputData.package -Kind Folder -Label 'el respaldo'
            if ($InputData.manifest -notmatch '\A[A-Fa-f0-9]{64}\z') { throw 'DMS_INPUT: Indique el SHA-256 independiente del manifiesto.' }
            $parameters.ManifestHash=$InputData.manifest
            $old=[guid]::Empty
            if (-not [guid]::TryParse([string]$InputData.old,[ref]$old) -or $old -eq [guid]::Empty) { throw 'DMS_INPUT: Indique el GUID original del grabador B.' }
            $parameters.OldRecorder=$old
            $parameters.ManagementService=$InputData.management
            $parameters.RecordingService=$InputData.recording
        } else {
            $parameters.JournalFolder=Get-DesktopLocalItem -Path $InputData.folder -Kind Folder -Label 'el diario A/B'
            if ($InputData.hash -notmatch '\A[A-Fa-f0-9]{64}\z') { throw 'DMS_INPUT: Indique el hash original del diario A/B.' }
            $parameters.PlanHash=$InputData.hash
        }
        if ($mode -in @('Observe','Record')) {
            $new=[guid]::Empty
            if ($InputData.new -and -not [guid]::TryParse([string]$InputData.new,[ref]$new)) { throw 'DMS_INPUT: GUID nuevo no valido.' }
            if ($mode -eq 'Record' -and $new -eq [guid]::Empty) { throw 'DMS_INPUT: Indique el GUID del nuevo grabador A.' }
            $parameters.NewRecorder=$new
        }
        if ($mode -in @('LoadDraft','SaveDraft')) {
            Import-Module (Join-Path $Root 'src/FunctionalEvidence.psm1') -ErrorAction Stop
            $parameters.Mode='Template'
            $templateResult=& $runner @parameters
            $template=Get-Content -LiteralPath $templateResult.path -Raw -Encoding UTF8 | ConvertFrom-Json
            $evidence=Get-DesktopLocalItem -Path $InputData.evidence -Kind Folder -Label 'las evidencias de corte'
            if ($mode -eq 'LoadDraft') {
                $draft=$template
                if ($InputData.review) {
                    $file=Get-DesktopLocalItem -Path $InputData.review -Kind File -Label 'el borrador A/B' -Extensions @('.json')
                    if ((Get-Item -LiteralPath $file).Length -gt 32MB) { throw 'DMS_INPUT: Borrador demasiado grande.' }
                    $draft=Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-Json
                    $null=Test-LabFunctionalEvidence -Template $template -Results $draft -EvidenceFolder $evidence
                }
                return [pscustomobject]@{ folder=$null; status='cutover-draft-loaded'; message='Registre solo comprobaciones observadas.'; cutDraft=$draft }
            }
            if ($InputData.confirmation -cne 'GUARDAR REVISION DE CORTE') { throw 'DMS_INPUT: Confirme GUARDAR REVISION DE CORTE.' }
            $null=Test-LabFunctionalEvidence -Template $template -Results $InputData.draft -EvidenceFolder $evidence
            $output=New-MigrationWorkspace -Root $parameters.JournalFolder
            $path=Join-Path $output 'cutover-review-draft.json'
            Write-MigrationJson -Path $path -Data $InputData.draft
            return [pscustomobject]@{ folder=$output; status='cutover-draft-saved'; message='Borrador guardado; no cierra el corte.'; cutSaved=$path }
        }
        if ($mode -eq 'Record') {
            $parameters.ResultsFile=Get-DesktopLocalItem -Path $InputData.review -Kind File -Label 'la revision A/B' -Extensions @('.json')
            $parameters.EvidenceFolder=Get-DesktopLocalItem -Path $InputData.evidence -Kind Folder -Label 'las evidencias A/B'
        }
        $result=& $runner @parameters
        $folder=if ($mode -eq 'Plan') { $result.folder } else { $parameters.JournalFolder }
        $hash=if ($mode -eq 'Plan') { $result.planHash } else { $parameters.PlanHash }
        $summary=if ($mode -eq 'Status') { $result } else { & $runner -Mode Status -JournalFolder $folder -PlanHash $hash }
        $response=[ordered]@{ folder=$folder; status=$summary.status; message='Observacion de corte. No autoriza servicios, SQL, rollback ni retiro.'; cutSummary=$summary }
        if ($mode -eq 'Plan') { $response.cutPlanHash=$hash }
        if ($result.PSObject.Properties['path']) { $response.path=$result.path }
        if ($mode -eq 'Observe') { $response.cutObservation=$result.comparison }
        if ($mode -eq 'Template') { $response.cutTemplate=$result.path }
        return [pscustomobject]$response
    }
    'ApiPilot' {
        $mode=$InputData.mode
        if ($mode -cnotin @('SubmitApiPilot','ObserveApiPilot')) { throw 'DMS_INPUT: Accion de piloto no admitida.' }
        $confirmation=if ($mode -eq 'SubmitApiPilot') { 'EJECUTAR UN PILOTO API AISLADO' } else { 'CONSULTAR PILOTO API' }
        if ($InputData.confirmation -cne $confirmation) { throw 'DMS_INPUT: Confirme exactamente la accion de piloto.' }
        $journal=Get-DesktopLocalItem -Path $InputData.folder -Kind Folder -Label 'el diario de traslado'
        if ($InputData.hash -notmatch '\A[A-Fa-f0-9]{64}\z') { throw 'DMS_INPUT: Introduzca el SHA-256 original del plan.' }
        $lab=Get-DesktopLocalItem -Path $InputData.lab -Kind Folder -Label 'el coordinador de laboratorio'
        if ($InputData.token -isnot [securestring] -or $InputData.token.Length -eq 0) { throw 'DMS_INPUT: Introduzca un token temporal; no se guarda.' }
        Import-Module (Join-Path $Root 'src/XProtectInventory.psm1') -ErrorAction Stop
        $gateway=$null
        if (-not [uri]::TryCreate([string]$InputData.gateway,[UriKind]::Absolute,[ref]$gateway)) { throw 'DMS_INPUT: Introduzca el Gateway HTTPS local.' }
        $null=Get-XProtectApiBase -Gateway $gateway
        $runner=Join-Path $Root 'Start-RecorderTransition.ps1'
        $parameters=@{ Mode=$mode; JournalFolder=$journal; PlanHash=$InputData.hash; LabFolder=$lab; Gateway=$gateway; Token=$InputData.token; Confirmation=$confirmation }
        if ($mode -eq 'SubmitApiPilot') {
            if ($InputData.preflightHash -notmatch '\A[A-Fa-f0-9]{64}\z') { throw 'DMS_INPUT: Introduzca el hash independiente del preflight.' }
            $parameters.PreflightHash=$InputData.preflightHash
            $parameters.ResultsFile=Get-DesktopLocalItem -Path $InputData.review -Kind File -Label 'el preflight revisado' -Extensions @('.json')
            $parameters.EvidenceFolder=Get-DesktopLocalItem -Path $InputData.evidence -Kind Folder -Label 'las evidencias del preflight'
        }
        $result=& $runner @parameters
        $summary=& $runner -Mode Status -JournalFolder $journal -PlanHash $InputData.hash
        $progress=if ($result.PSObject.Properties['progress']) { $result.progress } else { $null }
        $path=if ($result.PSObject.Properties['path']) { $result.path } else { $null }
        return [pscustomobject]@{ folder=$journal; path=$path; status=$summary.status; message='Piloto experimental: no repetir. Verifique tarea y grabaciones.'; moveSummary=$summary; pilotObservation=[pscustomobject]@{ status=$result.status; taskId=$result.taskId; progress=$progress; path=$path } }
    }
    'MoveJournal' {
        $mode = $InputData.mode
        if ($mode -notin @('Plan','Status','Begin','Template','Record','Reconcile','HistoryPreAssess','HistoryAssess')) { throw 'DMS_INPUT: Accion de traslado no admitida.' }
        $runner = Join-Path $Root 'Start-RecorderTransition.ps1'
        $args = @{ Mode=$mode }
        if ($mode -in @('Plan','Begin','Record','HistoryPreAssess','HistoryAssess')) {
            $expected = @{ Plan='ENSAYO AISLADO'; Begin='REGISTRAR LOTE DE ENSAYO'; Record='REGISTRAR RESULTADO DE ENSAYO'; HistoryPreAssess='REGISTRAR HISTORICO PREVIO'; HistoryAssess='REGISTRAR MUESTREO HISTORICO' }
            if ($InputData.confirmation -cne $expected[$mode]) { throw 'DMS_INPUT: Confirme exactamente la accion de laboratorio indicada.' }
            $args.Confirmation = $InputData.confirmation
            $args.Profile = Get-DesktopLocalItem -Path $InputData.profile -Kind File -Label 'el perfil Destination' -Extensions @('.json')
        }
        if ($mode -eq 'Plan') {
            $args.OutputRoot = Get-DesktopLocalItem -Path $InputData.workspace -Kind Folder -Label 'la carpeta de trabajo'
            $sourceId = [guid]::Empty; $targetId = [guid]::Empty; $size = 0
            if (-not [guid]::TryParse($InputData.source,[ref]$sourceId) -or -not [guid]::TryParse($InputData.target,[ref]$targetId) -or $sourceId -eq $targetId -or $sourceId -eq [guid]::Empty -or $targetId -eq [guid]::Empty) { throw 'DMS_INPUT: Indique dos GUID de grabador distintos y validos.' }
            if (-not [int]::TryParse($InputData.size,[ref]$size) -or $size -lt 1 -or $size -gt 50) { throw 'DMS_INPUT: El tamano de lote debe ser de 1 a 50.' }
            $args.SourceRecorder = $sourceId; $args.TargetRecorder = $targetId; $args.BatchSize = $size
        }
        else {
            $args.JournalFolder = Get-DesktopLocalItem -Path $InputData.folder -Kind Folder -Label 'el diario de traslado'
            if ($InputData.hash -notmatch '\A[A-Fa-f0-9]{64}\z') { throw 'DMS_INPUT: Introduzca el SHA-256 original del plan.' }
            $args.PlanHash = $InputData.hash
        }
        if ($mode -eq 'Reconcile') { $args.Profile = Get-DesktopLocalItem -Path $InputData.profile -Kind File -Label 'el perfil Destination actual' -Extensions @('.json') }
        if ($mode -in @('Record','HistoryPreAssess','HistoryAssess')) {
            $args.ResultsFile = Get-DesktopLocalItem -Path $InputData.review -Kind File -Label 'la revision del lote' -Extensions @('.json')
            $args.EvidenceFolder = Get-DesktopLocalItem -Path $InputData.evidence -Kind Folder -Label 'las evidencias del lote'
        }
        $result = & $runner @args
        $folder = if ($mode -eq 'Plan') { $result.folder } else { $args.JournalFolder }
        $hash = if ($mode -eq 'Plan') { $result.planHash } else { $args.PlanHash }
        $summary = if ($mode -eq 'Status') { $result } else { & $runner -Mode Status -JournalFolder $folder -PlanHash $hash }
        $response = [ordered]@{ folder=$folder; status=$summary.status; message='Diario de observacion. No autoriza movimiento ni retiro.'; moveSummary=$summary }
        if ($mode -eq 'Plan') { $response.movePlanHash = $hash }
        if ($mode -in @('Begin','Template')) { $response.moveTemplate = $result.reviewTemplate }
        if ($mode -eq 'Reconcile') {
            $response.moveReconciliation=$result.reconciliation
            $response.folder=$result.folder
            $response.path=$result.path
            $response.message='Diagnostico solamente; no cambia el diario ni autoriza reintentos.'
        }
        if ($mode -in @('HistoryPreAssess','HistoryAssess')) {
            $response.folder=$result.folder
            $response.path=$result.path
            $response.historyAssessment=$result.historyAssessment
            $response.message=$result.status
        }
        return [pscustomobject]$response
    }
    'Inventory' {
        if ($InputData.role -notin @('Origin','Destination')) { throw 'DMS_INPUT: Seleccione el rol de inventario.' }
        $gateway = $null
        $token = $null
        if ($InputData.ContainsKey('token')) { $token = $InputData.token }
        if ($InputData.ContainsKey('gateway') -and $InputData.gateway) {
            Import-Module (Join-Path $Root 'src/XProtectInventory.psm1')
            try { $gateway = [uri]$InputData.gateway; $null = Get-XProtectApiBase -Gateway $gateway }
            catch { throw 'DMS_INPUT: Indique una URL HTTPS de Gateway valida, sin credenciales ni parametros.' }
            if ($token -isnot [securestring] -or $token.Length -eq 0) { throw 'DMS_INPUT: Introduzca el token para consultar el Gateway HTTPS.' }
        }
        elseif ($token -and $token.Length -gt 0) { throw 'DMS_INPUT: Indique la URL del Gateway antes de introducir el token.' }
        $report = Get-MigrationInventory -Role $InputData.role
        if ($InputData.sql -or $gateway) { $report = Add-AdvancedMigrationInventory -Profile $report -SqlServer $InputData.sql -Gateway $gateway -Token $token }
        $folder = New-MigrationWorkspace -Root $workspace
        $path = Join-Path $folder ('inventory-{0}.json' -f $InputData.role.ToLowerInvariant())
        Write-MigrationJson -Path $path -Data $report
        return [pscustomobject]@{ folder = $folder; path = $path; status = $report.status; message = "Roles observed: $($report.detectedRoles -join ', ')" }
    }
    'Plan' {
        $origin = Read-MigrationProfile -Path (Get-DesktopLocalItem -Path $InputData.origin -Kind File -Label 'el perfil A' -Extensions @('.json')) -Role Origin
        $destination = Read-MigrationProfile -Path (Get-DesktopLocalItem -Path $InputData.destination -Kind File -Label 'el perfil B' -Extensions @('.json')) -Role Destination
        $source = Get-InstallerEvidence -Path (Get-DesktopLocalItem -Path $InputData.source -Kind File -Label 'el instalador original' -Extensions @('.exe','.msi','.iso'))
        $target = $null
        if ($InputData.operation -in @('MigrateAndUpgrade','SwapAndUpgrade')) {
            $target = Get-InstallerEvidence -Path (Get-DesktopLocalItem -Path $InputData.target -Kind File -Label 'el instalador objetivo' -Extensions @('.exe','.msi','.iso'))
        }
        $report = New-MigrationPlan -Origin $origin -Destination $destination -Operation $InputData.operation -SourceInstaller $source -TargetInstaller $target
        $folder = New-MigrationWorkspace -Root $workspace
        $path = Join-Path $folder 'migration-plan.json'
        Write-MigrationJson -Path $path -Data $report
        return [pscustomobject]@{ folder = $folder; path = $path; status = $report.status; message = ($report.blockers -join [Environment]::NewLine) }
    }
    'LoadBackupDatabases' {
        Import-Module (Join-Path $Root 'src/SqlBackup.psm1') -ErrorAction Stop
        if ([string]::IsNullOrWhiteSpace($InputData.sql)) { throw 'DMS_INPUT: Indique el endpoint SQL local.' }
        $selection = Get-SqlBackupSelection -Server $InputData.sql
        $rows = @(foreach ($db in $selection.databases) {
            [pscustomobject]@{ name=[string]$db.name; state=[string]$db.state; encrypted=[bool]$db.isEncrypted; eligible=($db.state -eq 'ONLINE' -and $db.isEncrypted -eq $false) }
        })
        return [pscustomobject]@{ folder=$null; path=$null; status='databases-observed'; message='Seleccione manualmente todas las bases requeridas. No se presupone que Surveillance sea suficiente.'
            backupSelection=[pscustomobject]@{ serverName=$selection.serverName; physicalHost=$selection.physicalHost; endpoint=$InputData.sql; rows=$rows } }
    }
    'ReviewBackupInputs' {
        $origin = Get-DesktopLocalItem -Path $InputData.origin -Kind File -Label 'el perfil original A' -Extensions @('.json')
        $cnf = Get-DesktopLocalItem -Path $InputData.configuration -Kind File -Label 'el CNF exportado manualmente' -Extensions @('.cnf')
        $originHash = (Get-FileHash -LiteralPath $origin -Algorithm SHA256).Hash
        $profile = Read-MigrationProfile -Path $origin -Role Origin
        if ('ManagementServer' -notin $profile.detectedRoles) { throw 'DMS_INPUT: El perfil A debe identificar Management Server.' }
        if ((Get-FileHash -LiteralPath $origin -Algorithm SHA256).Hash -ne $originHash) { throw 'DMS_INPUT: El perfil cambio durante la lectura.' }
        $cnfHash = (Get-FileHash -LiteralPath $cnf -Algorithm SHA256).Hash
        return [pscustomobject]@{ folder=$null; path=$null; status='backup-inputs-reviewed'; message=('Perfil A: ' + $profile.computerName + '. Hashes calculados, no autentican origen.')
            backupInputs=[pscustomobject]@{ originHash=$originHash; configurationHash=$cnfHash; originHost=$profile.computerName } }
    }
    'CreateBackup' {
        if ($InputData.confirmation -cne 'CREAR RESPALDO SQL') { throw 'DMS_INPUT: Confirme CREAR RESPALDO SQL tras revisar seleccion, permisos, espacio y autorizacion.' }
        if ([string]::IsNullOrWhiteSpace($InputData.sql) -or [string]::IsNullOrWhiteSpace($InputData.serverName)) { throw 'DMS_INPUT: Consulte la instancia SQL antes de respaldar.' }
        $names = @($InputData.databases)
        if ($names.Count -lt 1 -or $names.Count -gt 100 -or @($names | Where-Object { [string]::IsNullOrWhiteSpace($_) }).Count) { throw 'DMS_INPUT: Seleccione de 1 a 100 bases de datos elegibles.' }
        if ($InputData.originHash -notmatch '\A[A-Fa-f0-9]{64}\z' -or $InputData.configurationHash -notmatch '\A[A-Fa-f0-9]{64}\z') { throw 'DMS_INPUT: Revise primero el perfil y el CNF.' }
        $origin = Get-DesktopLocalItem -Path $InputData.origin -Kind File -Label 'el perfil original A' -Extensions @('.json')
        $cnf = Get-DesktopLocalItem -Path $InputData.configuration -Kind File -Label 'el CNF exportado' -Extensions @('.cnf')
        if ((Get-FileHash -LiteralPath $origin -Algorithm SHA256).Hash -ne $InputData.originHash -or
            (Get-FileHash -LiteralPath $cnf -Algorithm SHA256).Hash -ne $InputData.configurationHash) { throw 'DMS_INPUT: Los archivos cambiaron. Revise de nuevo los datos del respaldo.' }
        $profile = Read-MigrationProfile -Path $origin -Role Origin
        if ('ManagementServer' -notin $profile.detectedRoles) { throw 'DMS_INPUT: Perfil A sin Management Server observado.' }
        # Existing engine validates the local physical SQL host and selected names
        # again, and creates only fresh COPY_ONLY backup files.
        $created = New-MigrationBackupPackage -Root $workspace -OriginProfile $origin -ConfigurationFile $cnf -SqlServer $InputData.sql -ExpectedServerName $InputData.serverName -Databases $names -ExpectedOriginHash $InputData.originHash -ExpectedConfigurationHash $InputData.configurationHash
        $manifest = Join-Path $created.folder 'manifest.json'
        $hash = (Get-FileHash -LiteralPath $manifest -Algorithm SHA256).Hash
        return [pscustomobject]@{ folder=$created.folder; path=$manifest; status=$created.verification.status; message=('Paquete verificado. SHA-256 del manifiesto: ' + $hash + '. Sin prueba de restauracion; video historico excluido.'); backupCreated=$true }
    }
    'Verify' {
        $package = Get-DesktopLocalItem -Path $InputData.package -Kind Folder -Label 'el paquete de migracion'
        $report = Test-MigrationBackupPackage -Folder $package
        return [pscustomobject]@{ folder = (Assert-PackageLocalPath -Path $InputData.package); path = $null; status = $report.status; message = "Artifacts: $($report.artifactCount); actual restore not tested." }
    }
    'Prepare' {
        $package = Get-DesktopLocalItem -Path $InputData.package -Kind Folder -Label 'el paquete de migracion'
        $verified = Test-MigrationBackupPackage -Folder $package
        $origin = Read-MigrationProfile -Path (Join-Path $package 'origin-profile.json') -Role Origin
        $destination = Read-MigrationProfile -Path (Get-DesktopLocalItem -Path $InputData.destination -Kind File -Label 'el perfil B' -Extensions @('.json')) -Role Destination
        $source = Get-InstallerEvidence -Path (Get-DesktopLocalItem -Path $InputData.source -Kind File -Label 'el instalador original' -Extensions @('.exe','.msi','.iso'))
        $report = New-DestinationPreparation -Origin $origin -Destination $destination -Installer $source -PackageVerification $verified
        $folder = New-MigrationWorkspace -Root $workspace
        $path = Join-Path $folder 'destination-preparation.json'
        Write-MigrationJson -Path $path -Data $report
        return [pscustomobject]@{ folder = $folder; path = $path; status = $report.status; message = ($report.blockers -join [Environment]::NewLine) }
    }
    'CreateWorkflow' {
        $plan = Get-DesktopLocalItem -Path $InputData.plan -Kind File -Label 'el plan de migracion' -Extensions @('.json')
        $created = New-MigrationWorkflow -Root $workspace -PlanPath $plan -Mode $InputData.mode
        $summary = Get-MigrationWorkflowSummary -State $created.state
        return [pscustomobject]@{ folder = $created.folder; path = $null; status = $summary.status; message = 'Workflow saved.'; summary = $summary }
    }
    'LoadWorkflow' {
        $folder = Get-DesktopLocalItem -Path $InputData.folder -Kind Folder -Label 'el flujo existente'
        $state = Get-MigrationWorkflow -Folder $folder
        $summary = Get-MigrationWorkflowSummary -State $state
        return [pscustomobject]@{ folder = (Assert-PackageLocalPath -Path $InputData.folder); path = $null; status = $summary.status; message = "Revision: $($summary.revision)"; summary = $summary }
    }
    'WorkflowAction' {
        $folder = Get-DesktopLocalItem -Path $InputData.folder -Kind Folder -Label 'el flujo existente'
        $current = Get-MigrationWorkflow -Folder $folder
        $summary = Get-MigrationWorkflowSummary -State $current
        if ($current.revision -ne $InputData.revision -or $current.workflowId -ne $InputData.workflowId -or
            $null -eq $summary.nextStep -or $summary.nextStep.id -ne $InputData.step) {
            throw 'DMS_INPUT: El flujo cambio. Consulte el progreso antes de registrar otra accion.'
        }
        if ($InputData.action -notin @('Begin','Approve','Fail','Reconcile','RecoverInterrupted')) { throw 'DMS_INPUT: Seleccione una accion valida.' }
        $parameters = @{ Folder=$folder; ExpectedRevision=$current.revision; StepId=$InputData.step; Action=$InputData.action }
        if ($current.mode -eq 'Preparation' -and $InputData.action -in @('Approve','Reconcile')) {
            if ($InputData.confirmation -cne 'REVISADO') { throw 'DMS_INPUT: Escriba REVISADO tras comprobar la evidencia.' }
            $evidence = Get-DesktopLocalItem -Path $InputData.evidence -Kind File -Label 'la evidencia revisada'
            $parameters.EvidenceSha256 = (Get-FileHash -LiteralPath $evidence -Algorithm SHA256).Hash
        }
        $updated = Update-MigrationWorkflow @parameters
        $summary = Get-MigrationWorkflowSummary -State $updated
        return [pscustomobject]@{ folder=$folder; path=$null; status=$summary.status; message='Accion registrada. No autoriza produccion.'; summary=$summary }
    }
    'UpgradePostReview' {
        if ($InputData.mode -cnotin @('Observe','Template','Assess')) { throw 'DMS_INPUT: Accion de revision no admitida.' }
        $rootOutput=Get-DesktopLocalItem -Path $InputData.workspace -Kind Folder -Label 'la carpeta de trabajo'
        $review=Get-DesktopLocalItem -Path $InputData.review -Kind File -Label 'la revision previa de componentes' -Extensions @('.json')
        $after=Get-DesktopLocalItem -Path $InputData.after -Kind File -Label 'el perfil Destination posterior' -Extensions @('.json')
        if ($InputData.hash -notmatch '\A[A-Fa-f0-9]{64}\z') { throw 'DMS_INPUT: Indique el SHA-256 original de la revision previa.' }
        $parameters=@{ Mode=$InputData.mode; ReviewFile=$review; ReviewHash=$InputData.hash; AfterProfile=$after; OutputRoot=$rootOutput }
        if ($InputData.mode -eq 'Assess') {
            if ($InputData.confirmation -cne 'REGISTRAR REVISION DE ACTUALIZACION') { throw 'DMS_INPUT: Confirme REGISTRAR REVISION DE ACTUALIZACION.' }
            $parameters.Confirmation=$InputData.confirmation
            $parameters.ResultsFile=Get-DesktopLocalItem -Path $InputData.results -Kind File -Label 'los resultados posteriores' -Extensions @('.json')
            $parameters.EvidenceFolder=Get-DesktopLocalItem -Path $InputData.evidence -Kind Folder -Label 'las evidencias posteriores'
        }
        $result=& (Join-Path $Root 'Start-UpgradeReview.ps1') @parameters
        return [pscustomobject]@{ folder=$result.folder; path=$result.path; status=$result.status; message='Revision de observaciones; no autoriza actualizacion, reintento o rollback.'; upgradePost=$result }
    }
    'AssessUpgrade' {
        Import-Module (Join-Path $Root 'src/UpgradeCompatibility.psm1') -ErrorAction Stop
        $edition = $InputData.edition.Trim()
        $from = $InputData.from.Trim()
        $to = $InputData.to.Trim()
        if (-not $edition -or $from -notmatch '\A20[0-9]{2} R[1-3]\z' -or $to -notmatch '\A20[0-9]{2} R[1-3]\z') { throw 'DMS_INPUT: Indique la edicion y releases con formato 2024 R2.' }
        $years = @()
        foreach ($year in @($InputData.windows,$InputData.sql)) {
            if ($year -and $year -notmatch '\A20[0-9]{2}\z') { throw 'DMS_INPUT: Indique un ano de Windows/SQL de cuatro digitos, o deje vacio.' }
            $years += [int]$year
        }
        $runtimes = @(if ($InputData.runtimes) {
            foreach ($value in $InputData.runtimes.Split(',')) {
                if ($value.Trim() -notmatch '\A[0-9]{1,2}\z') { throw 'DMS_INPUT: Indique versiones .NET separadas por coma.' }
                [int]$value.Trim()
            }
        })
        $installers = @(if ($InputData.source) {
            [pscustomobject]@{ release=$from; evidence=(Get-InstallerEvidence -Path (Get-DesktopLocalItem -Path $InputData.source -Kind File -Label 'el instalador original' -Extensions @('.exe','.msi','.iso'))) }
        }
        if ($InputData.target -and $to -ne $from) {
            [pscustomobject]@{ release=$to; evidence=(Get-InstallerEvidence -Path (Get-DesktopLocalItem -Path $InputData.target -Kind File -Label 'el instalador objetivo' -Extensions @('.exe','.msi','.iso'))) }
        })
        $catalogPath=Join-Path $Root 'config/compatibility/catalog.json'
        $catalogHash=(Get-FileHash -LiteralPath $catalogPath -Algorithm SHA256).Hash
        $report = New-UpgradeAssessment -Catalog (Read-UpgradeCatalog -Path $catalogPath) -Edition $edition -Source $from -Target $to -Installers $installers -WindowsServerYear $years[0] -SqlServerYear $years[1] -DotNetMajors $runtimes
        if ((Get-FileHash -LiteralPath $catalogPath -Algorithm SHA256).Hash -ne $catalogHash) { throw 'Catalog changed.' }
        $componentReview=$null
        if ($InputData.ContainsKey('upgradeProfile') -and $InputData.upgradeProfile) {
            $profilePath=Get-DesktopLocalItem -Path $InputData.upgradeProfile -Kind File -Label 'el perfil Destination de actualizacion' -Extensions @('.json')
            if ((Get-Item -LiteralPath $profilePath).Length -gt 32MB) { throw 'Profile too large.' }
            $bytes=[IO.File]::ReadAllBytes($profilePath)
            if ($bytes.Length -gt 32MB) { throw 'Profile too large.' }
            $sha=[Security.Cryptography.SHA256]::Create()
            try { $profileHash=[BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','') } finally { $sha.Dispose() }
            $profile=[Text.Encoding]::UTF8.GetString($bytes).TrimStart([char]0xFEFF) | ConvertFrom-Json
            $componentReview=New-UpgradeComponentReview -Assessment $report -Profile $profile -ProfileHash $profileHash -CatalogHash $catalogHash -SourceBuild $InputData.sourceBuild -TargetBuild $InputData.targetBuild
            $report | Add-Member -NotePropertyName componentReview -NotePropertyValue $componentReview
        }
        $folder = New-MigrationWorkspace -Root $workspace
        $path = Join-Path $folder 'upgrade-assessment.json'
        Write-MigrationJson -Path $path -Data $report
        if ($componentReview) {
            [IO.File]::WriteAllBytes((Join-Path $folder 'upgrade-destination-profile.json'),$bytes)
            Write-MigrationJson -Path (Join-Path $folder 'upgrade-component-review.json') -Data $componentReview
        }
        return [pscustomobject]@{ folder=$folder; path=$path; status=$report.status; message=("Ruta: " + $report.route.status + [Environment]::NewLine + ($report.blockers -join [Environment]::NewLine)); upgradeReview=$componentReview; upgradeReviewHash=if ($componentReview) { (Get-FileHash -LiteralPath (Join-Path $folder 'upgrade-component-review.json') -Algorithm SHA256).Hash } else { $null } }
    }
    'LoadSwapRecorders' {
        Import-Module (Join-Path $Root 'src/RoleSwap.psm1') -ErrorAction Stop
        $originPath = Get-DesktopLocalItem -Path $InputData.origin -Kind File -Label 'el perfil A avanzado' -Extensions @('.json')
        $originHash = (Get-FileHash -LiteralPath $originPath -Algorithm SHA256).Hash
        $origin = Read-MigrationProfile -Path $originPath -Role Origin
        $before = Get-RoleSwapTopology -Profile $origin
        if ((Get-FileHash -LiteralPath $originPath -Algorithm SHA256).Hash -ne $originHash) { throw 'DMS_INPUT: El perfil A cambio durante la lectura.' }
        $oldRows = @(foreach ($node in $before.recorders.Values) {
            $name = if ($node.recorder.PSObject.Properties['name']) { [string]$node.recorder.name } else { 'Grabador' }
            [pscustomobject]@{ id=[string]$node.recorder.id; label=($name + ' | ' + $node.recorder.id + ' | HW: ' + $node.hardwareCount) }
        })
        $newRows = @()
        $afterHash = $null
        if ($InputData.after) {
            $afterPath = Get-DesktopLocalItem -Path $InputData.after -Kind File -Label 'el perfil posterior B' -Extensions @('.json')
            $afterHash = (Get-FileHash -LiteralPath $afterPath -Algorithm SHA256).Hash
            $after = Read-MigrationProfile -Path $afterPath -Role Destination
            $topology = Get-RoleSwapTopology -Profile $after
            if ($before.siteId -ne $topology.siteId -or (Get-FileHash -LiteralPath $afterPath -Algorithm SHA256).Hash -ne $afterHash) { throw 'DMS_INPUT: El perfil posterior cambio o pertenece a otro sitio.' }
            $newRows = @(foreach ($node in $topology.recorders.Values) {
                $name = if ($node.recorder.PSObject.Properties['name']) { [string]$node.recorder.name } else { 'Grabador' }
                [pscustomobject]@{ id=[string]$node.recorder.id; label=($name + ' | ' + $node.recorder.id + ' | HW: ' + $node.hardwareCount) }
            })
        }
        return [pscustomobject]@{ folder=$null; path=$null; status='recorders-observed'; message='Seleccione identidades y confirme su correspondencia con los equipos fisicos.'; recorderSelection=[pscustomobject]@{ old=$oldRows; new=$newRows; originHash=$originHash; afterHash=$afterHash } }
    }
    'AssessSwap' {
        Import-Module (Join-Path $Root 'src/RoleSwap.psm1') -ErrorAction Stop
        $originPath = Get-DesktopLocalItem -Path $InputData.origin -Kind File -Label 'el perfil A avanzado' -Extensions @('.json')
        $destinationPath = Get-DesktopLocalItem -Path $InputData.destination -Kind File -Label 'el perfil original B' -Extensions @('.json')
        if ((Get-FileHash -LiteralPath $originPath -Algorithm SHA256).Hash -ne $InputData.originHash) { throw 'DMS_INPUT: El perfil A cambio. Cargue nuevamente los grabadores.' }
        $origin = Read-MigrationProfile -Path $originPath -Role Origin
        $destination = Read-MigrationProfile -Path $destinationPath -Role Destination
        if ((Get-FileHash -LiteralPath $originPath -Algorithm SHA256).Hash -ne $InputData.originHash) { throw 'DMS_INPUT: El perfil A cambio durante la lectura.' }
        $after = $null
        if ($InputData.after) {
            $afterPath = Get-DesktopLocalItem -Path $InputData.after -Kind File -Label 'el perfil posterior B' -Extensions @('.json')
            if ((Get-FileHash -LiteralPath $afterPath -Algorithm SHA256).Hash -ne $InputData.afterHash) { throw 'DMS_INPUT: El perfil posterior cambio. Cargue nuevamente los grabadores.' }
            $after = Read-MigrationProfile -Path $afterPath -Role Destination
            if ((Get-FileHash -LiteralPath $afterPath -Algorithm SHA256).Hash -ne $InputData.afterHash) { throw 'DMS_INPUT: El perfil posterior cambio durante la lectura.' }
        }
        elseif ($InputData.afterHash) { throw 'DMS_INPUT: El perfil posterior cambio. Cargue nuevamente los grabadores.' }
        $oldId = [guid]::Empty
        $newId = [guid]::Empty
        if (-not [guid]::TryParse($InputData.oldId,[ref]$oldId) -or $oldId -eq [guid]::Empty) { throw 'DMS_INPUT: Seleccione el grabador original B.' }
        if ($after -and (-not [guid]::TryParse($InputData.newId,[ref]$newId) -or $newId -eq [guid]::Empty)) { throw 'DMS_INPUT: Seleccione el grabador nuevo A observado.' }
        if ($InputData.confirmation -cne 'IDENTIDADES REVISADAS') { throw 'DMS_INPUT: Confirme IDENTIDADES REVISADAS antes de evaluar.' }
        $report = New-RoleSwapAssessment -Origin $origin -Destination $destination -OldRecorderId $oldId -NewRecorderId $newId -AfterProfile $after -HistoryStrategy $InputData.strategy
        $folder = New-MigrationWorkspace -Root $workspace
        $path = Join-Path $folder 'role-swap-assessment.json'
        Write-MigrationJson -Path $path -Data $report
        if ($report.cameraChecks.Count -gt 0) {
            $report.cameraChecks | Select-Object cameraId,hardwareId,baselineEnabled,baselineRecordingEnabled,expectedRecorderId,observedRecorderId,liveVideo,newRecordingPlayback,preMovePlayback,evidenceLocks,evidenceReference | Export-Csv -LiteralPath (Join-Path $folder 'camera-validation.csv') -NoTypeInformation -Encoding UTF8 -NoClobber
        }
        return [pscustomobject]@{ folder=$folder; path=$path; status=$report.status; message=("Hardware: " + $report.hardwareToMove.Count + " | Cameras: " + $report.cameraChecks.Count + " | " + $report.topologyComparison + [Environment]::NewLine + ($report.blockers -join [Environment]::NewLine)) }
    }
    { $_ -in @('CreateLabCoordinator','LoadLabCoordinator','LabReview','LabAbandon','LabPrepare','LabValidate','LabDiscover','LabInstall','LabRestorePreflight','LabRestore') } {
        Import-Module (Join-Path $Root 'src/LabCoordinator.psm1') -ErrorAction Stop
        if ($Task -eq 'CreateLabCoordinator') {
            if ($InputData.confirmation -cne 'ENSAYO AISLADO') { throw 'DMS_INPUT: Confirme ENSAYO AISLADO tras verificar la VM y su snapshot.' }
            foreach ($hash in @($InputData.manifestHash,$InputData.installerHash)) {
                if ($hash -notmatch '\A[A-Fa-f0-9]{64}\z') { throw 'DMS_INPUT: Introduzca ambos SHA-256 confiables de 64 caracteres.' }
            }
            $package = Get-DesktopLocalItem -Path $InputData.package -Kind Folder -Label 'el paquete original'
            $profile = Get-DesktopLocalItem -Path $InputData.destination -Kind File -Label 'el perfil B original' -Extensions @('.json')
            $installer = Get-DesktopLocalItem -Path $InputData.source -Kind File -Label 'el instalador original' -Extensions @('.exe')
            $folder = New-LabCoordinator -Root $workspace -PackageFolder $package -ManifestHash $InputData.manifestHash -DestinationProfile $profile -Installer $installer -InstallerHash $InputData.installerHash
        }
        else {
            $folder = Get-DesktopLocalItem -Path $InputData.folder -Kind Folder -Label 'el coordinador de laboratorio'
        }
        $preflight = $null
        if ($Task -notin @('CreateLabCoordinator','LoadLabCoordinator')) {
            $current = Get-LabCoordinatorStatus -Folder $folder
            if ($null -eq $current.nextStep -or $current.nextStep.id -ne $InputData.step -or $current.status -ne $InputData.expectedStatus) { throw 'DMS_INPUT: El ensayo cambio. Consulte nuevamente su estado.' }
            switch ($Task) {
                'LabReview' {
                    if ($InputData.confirmation -cne 'REVISADO' -or $current.status -ne 'awaiting-review') { throw 'DMS_INPUT: Compruebe el informe y confirme REVISADO.' }
                    $evidence = Get-DesktopLocalItem -Path $InputData.evidence -Kind File -Label 'la evidencia de revision'
                    Register-LabCoordinatorReview -Folder $folder -Step $InputData.step -ExpectedResultHash $InputData.resultHash -EvidenceFile $evidence
                }
                'LabAbandon' {
                    if ($InputData.confirmation -cne 'ABANDONAR') { throw 'DMS_INPUT: Confirme ABANDONAR solo tras reconciliar y comprobar que no hay operaciones activas.' }
                    $evidence = Get-DesktopLocalItem -Path $InputData.evidence -Kind File -Label 'la evidencia de reconciliacion'
                    Stop-LabCoordinatorRun -Folder $folder -EvidenceFile $evidence -ExpectedStep $InputData.step -ExpectedStatus $InputData.expectedStatus
                }
                'LabPrepare' {
                    if ($InputData.confirmation -cne 'EJECUTAR ENSAYO' -or $current.status -ne 'pending' -or $InputData.step -ne 'prepare') { throw 'DMS_INPUT: Confirme EJECUTAR ENSAYO para preparar el expediente.' }
                    $null = Invoke-LabCoordinatorStep -Folder $folder -Step prepare -Confirm:$false
                }
                'LabDiscover' {
                    if ($InputData.confirmation -cne 'GENERAR ARGUMENTOS' -or $current.status -ne 'pending' -or $InputData.step -ne 'discover') { throw 'DMS_INPUT: Confirme GENERAR ARGUMENTOS solo en la VM aislada limpia.' }
                    $null = Invoke-LabCoordinatorStep -Folder $folder -Step discover -Confirm:$false
                }
                'LabInstall' {
                    if ($InputData.confirmation -cne 'INSTALAR LABORATORIO' -or $current.status -ne 'pending' -or $InputData.step -ne 'install') { throw 'DMS_INPUT: Confirme INSTALAR LABORATORIO tras revisar XML, licencia y snapshot.' }
                    $xml = Get-DesktopLocalItem -Path $InputData.arguments -Kind File -Label 'el XML revisado' -Extensions @('.xml')
                    $license = Get-DesktopLocalItem -Path $InputData.license -Kind File -Label 'la licencia de ensayo' -Extensions @('.lic')
                    if ($InputData.argumentsHash -notmatch '\A[A-Fa-f0-9]{64}\z' -or (Get-FileHash -LiteralPath $xml -Algorithm SHA256).Hash -ne $InputData.argumentsHash) { throw 'DMS_INPUT: El SHA-256 del XML revisado no coincide.' }
                    $null = Invoke-LabCoordinatorStep -Folder $folder -Step install -ReviewedArguments $xml -ArgumentsHash $InputData.argumentsHash -License $license -Confirm:$false
                }
                'LabRestorePreflight' {
                    if ($InputData.confirmation -cne 'COMPROBAR SQL' -or $current.status -ne 'pending' -or $InputData.step -ne 'restore') { throw 'DMS_INPUT: Confirme COMPROBAR SQL tras detener servicios de la VM aislada.' }
                    if ([string]::IsNullOrWhiteSpace($InputData.sql) -or [string]::IsNullOrWhiteSpace($InputData.sqlName)) { throw 'DMS_INPUT: Indique el endpoint y nombre exacto de la instancia SQL local.' }
                    $preflight = Test-LabCoordinatorRestorePreflight -Folder $folder -SqlServer $InputData.sql -ExpectedSqlName $InputData.sqlName
                }
                'LabRestore' {
                    if ($InputData.confirmation -cne 'RESTAURAR LABORATORIO' -or $current.status -ne 'pending' -or $InputData.step -ne 'restore') { throw 'DMS_INPUT: Confirme RESTAURAR LABORATORIO solo en VM desechable tras revisar SQL y snapshot.' }
                    if ([string]::IsNullOrWhiteSpace($InputData.sql) -or [string]::IsNullOrWhiteSpace($InputData.sqlName)) { throw 'DMS_INPUT: Indique endpoint y nombre SQL local.' }
                    $report = Get-DesktopLocalItem -Path $InputData.preflight -Kind File -Label 'el informe SQL previo' -Extensions @('.json')
                    $evidence = Get-DesktopLocalItem -Path $InputData.binding -Kind File -Label 'la atestacion de vinculacion SQL'
                    if ($report -eq $evidence -or $InputData.preflightHash -notmatch '\A[A-Fa-f0-9]{64}\z' -or $InputData.bindingHash -notmatch '\A[A-Fa-f0-9]{64}\z' -or
                        (Get-FileHash -LiteralPath $report -Algorithm SHA256).Hash -ne $InputData.preflightHash -or (Get-FileHash -LiteralPath $evidence -Algorithm SHA256).Hash -ne $InputData.bindingHash) { throw 'DMS_INPUT: Revise ambos archivos y sus SHA-256; deben ser distintos.' }
                    $null = Invoke-LabCoordinatorStep -Folder $folder -Step restore -SqlServer $InputData.sql -ExpectedSqlName $InputData.sqlName -PreflightReport $report -PreflightHash $InputData.preflightHash -BindingEvidence $evidence -BindingEvidenceHash $InputData.bindingHash -Confirm:$false
                }
                'LabValidate' {
                    if ($InputData.confirmation -cne 'EJECUTAR ENSAYO' -or $current.status -ne 'pending' -or $InputData.step -ne 'validate') { throw 'DMS_INPUT: Confirme EJECUTAR ENSAYO tras comprobar servicios y aislamiento.' }
                    $after = Get-DesktopLocalItem -Path $InputData.after -Kind File -Label 'el perfil avanzado posterior de laboratorio' -Extensions @('.json')
                    $null = Invoke-LabCoordinatorStep -Folder $folder -Step validate -AfterProfile $after -Confirm:$false
                }
            }
        }
        $labSummary = Get-LabCoordinatorStatus -Folder $folder
        $message = @($labSummary.steps | ForEach-Object { "$($_.id): $($_.status)" }) -join [Environment]::NewLine
        if ($preflight) { $message += [Environment]::NewLine + 'Comprobaciones SQL previas superadas. No se restauro ni se creo checkpoint. Revise vinculacion SQL y el informe: ' + $preflight.path }
        return [pscustomobject]@{ folder=$labSummary.folder; path=$null; status=$labSummary.status; message=$message; labSummary=$labSummary; preflight=$preflight }
    }
    { $_ -in @('LoadFunctional','AttachFunctional','AttachMoveReview','AttachCutover','SaveFunctional') } {
        Import-Module (Join-Path $Root 'src/FunctionalEvidence.psm1') -ErrorAction Stop
        if ($Task -in @('AttachFunctional','AttachMoveReview','AttachCutover')) {
            $root = Get-DesktopLocalItem -Path $InputData.evidenceFolder -Kind Folder -Label 'la carpeta de evidencias'
            $file = Get-DesktopLocalItem -Path $InputData.file -Kind File -Label 'la evidencia seleccionada'
            $name = [IO.Path]::GetFileName($file)
            if ((Split-Path -Parent $file).TrimEnd('\') -ine $root.TrimEnd('\') -or
                $name -notmatch '\A[A-Za-z0-9][A-Za-z0-9_.-]{0,126}\.(txt|json|csv|png|jpg|jpeg|pdf|mp4)\z' -or (Get-Item -LiteralPath $file).Length -gt 1GB) { throw 'DMS_INPUT: Seleccione un archivo admitido dentro de la carpeta de evidencias (maximo 1 GB).' }
            $attachment = [pscustomobject]@{ evidenceFile=$name; evidenceSha256=(Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash }
            if ($Task -eq 'AttachCutover') {
                return [pscustomobject]@{ folder=$null; status='attachment-hashed'; message='Hash calculado. No certifica contenido.'; cutAttachment=$attachment; checkId=$InputData.checkId }
            }
            if ($Task -eq 'AttachMoveReview') {
                return [pscustomobject]@{ folder=$null; status='attachment-hashed'; message='Hash calculado. No certifica contenido.'; moveAttachment=$attachment; checkId=$InputData.checkId }
            }
            return [pscustomobject]@{ folder=$null; path=$null; status='attachment-hashed'; message='Hash calculado. No certifica contenido.'; attachment=$attachment; checkId=$InputData.checkId }
        }
        Import-Module (Join-Path $Root 'src/LabCoordinator.psm1') -ErrorAction Stop
        $folder = Get-DesktopLocalItem -Path $InputData.folder -Kind Folder -Label 'el coordinador de laboratorio'
        $basis = Get-LabFunctionalBasis -Folder $folder
        $template = New-LabFunctionalTemplate -Basis $basis
        if ($Task -eq 'LoadFunctional') {
            $draft = $template
            if ($InputData.resultsFile) {
                $path = Get-DesktopLocalItem -Path $InputData.resultsFile -Kind File -Label 'el borrador funcional' -Extensions @('.json')
                if ((Get-Item -LiteralPath $path).Length -gt 32MB) { throw 'DMS_INPUT: El borrador supera 32 MB.' }
                $hash = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash
                $draft = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
                if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $hash) { throw 'DMS_INPUT: El borrador cambio durante la lectura.' }
                $evidence = Get-DesktopLocalItem -Path $InputData.evidenceFolder -Kind Folder -Label 'la carpeta de evidencias'
                $null = Test-LabFunctionalEvidence -Template $template -Results $draft -EvidenceFolder $evidence
            }
            return [pscustomobject]@{ folder=$null; path=$null; status='functional-loaded'; message='Registre exclusivamente pruebas observadas. No se aprueba produccion.'; functionalDraft=$draft; functionalFolder=$folder }
        }
        if ($InputData.confirmation -cne 'REGISTRAR EVIDENCIAS') { throw 'DMS_INPUT: Confirme REGISTRAR EVIDENCIAS despues de revisar los resultados.' }
        $evidence = Get-DesktopLocalItem -Path $InputData.evidenceFolder -Kind Folder -Label 'la carpeta de evidencias'
        $draft = $InputData.draft
        $report = Test-LabFunctionalEvidence -Template $template -Results $draft -EvidenceFolder $evidence
        $after = Get-LabFunctionalBasis -Folder $folder
        if ($after.configSha256 -ne $basis.configSha256 -or $after.validationSha256 -ne $basis.validationSha256 -or $after.manifestSha256 -ne $basis.manifestSha256) { throw 'DMS_INPUT: El ensayo cambio durante la evaluacion.' }
        $output = New-MigrationWorkspace -Root $workspace
        $draftPath = Join-Path $output 'functional-results.json'
        Write-MigrationJson -Path $draftPath -Data $draft
        $report | Add-Member -NotePropertyName resultsSha256 -NotePropertyValue (Get-FileHash -LiteralPath $draftPath -Algorithm SHA256).Hash
        $reportPath = Join-Path $output 'functional-assessment.json'
        Write-MigrationJson -Path $reportPath -Data $report
        return [pscustomobject]@{ folder=$output; path=$reportPath; status=$report.status; message=("Aprobadas por operador: " + $report.counts.passed + " | Fallidas: " + $report.counts.failed + " | Pendientes: " + $report.counts.pending); functionalSaved=$draftPath }
    }
    default { throw 'Unsupported desktop task.' }
}
}
catch {
    $message = $_.Exception.Message
    if ($message -match '\ADMS_INPUT: ([^\r\n]{1,180})\z') { $safe = $Matches[1] }
    else { $safe = 'Operacion no completada. Revise los datos, permisos y requisitos. Tipo: ' + $_.Exception.GetType().Name }
    return [pscustomobject]@{ folder=$null; path=$null; status='desktop-error'; message=$safe }
}

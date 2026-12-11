# Assisted manual workflow. No changes to Milestone, SQL, services or network.
[CmdletBinding()]
param([Parameter(Mandatory)][ValidateSet('Plan','Status','Begin','Record','CopyPackage','VerifyReceivedPackage')][string]$Mode,
    [string]$OutputRoot,[string]$JournalFolder,[string]$PlanHash,[string]$HostA,[string]$HostB,[string]$Operator,
    [string]$StepId,[ValidateSet('Passed','Failed')][string]$Result,[string]$EvidenceFile,
    [string]$Confirmation,[string]$PackageFolder,[string]$ManifestHash)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'src/Workspace.psm1') -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'src/BackupPackage.psm1') -ErrorAction Stop
function Read-AssistJson([string]$Path) {
    $local=Assert-PackageLocalPath -Path $Path
    $item=Get-Item -LiteralPath $local -Force
    if ($item.PSIsContainer -or $item.Length -lt 1 -or $item.Length -gt 5MB) { throw 'Invalid journal JSON.' }
    $bytes=[IO.File]::ReadAllBytes($local)
    if ($bytes.Length -gt 5MB) { throw 'Journal JSON too large.' }
    $sha=[Security.Cryptography.SHA256]::Create()
    try { $hash=[BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','') } finally { $sha.Dispose() }
    [pscustomobject]@{ sha256=$hash; data=([Text.Encoding]::UTF8.GetString($bytes).TrimStart([char]0xFEFF) | ConvertFrom-Json) }
}
function Get-AssistDefinition {
    @(
        [pscustomobject]@{ id='inventory'; host='A / B'; title='Inventario y requisitos'; tab=1; instruction='Capture perfiles Origin en A y Destination en B. Compare build, SQL, servicios, cuentas, certificados, grabadores, dispositivos, almacenamiento y muestras historicas. Confirme ventana, licencia, contrasena de configuracion, capacidad y recuperacion.' }
        [pscustomobject]@{ id='backup'; host='A / SQL origen'; title='Respaldo y recuperacion'; tab=3; instruction='Management Client > File > Backup Configuration. Exporte CNF. Use Respaldos para bases autorizadas COPY_ONLY, o SSMS si SQL remoto/cifrado. Verifique restauracion de prueba, logs, claves y copia externa. Conserve SHA-256 del manifiesto aparte.' }
        [pscustomobject]@{ id='transfer'; host='A / B'; title='Transferir respaldo'; tab=3; instruction='Copie paquete por medio autorizado a disco fijo local de B. Verifique paquete y SHA-256 del manifiesto independiente. Copiar paquete crea copia local nueva; no autentica origen ni autoriza restaurar.' }
        [pscustomobject]@{ id='cut'; host='A / SQL origen'; title='Corte de gestion original'; tab=9; instruction='Con autorizacion externa, congele cambios. services.msc: detenga servicios de gestion identificados, Event Server e IIS cuando corresponda. Mantenga grabadores activos. Genere respaldo final y transfiera/verifique otra vez. Nunca active dos Management.' }
        [pscustomobject]@{ id='management'; host='B'; title='Instalar gestion y recuperar SQL'; tab=4; instruction='Instalador oficial mismo build > Custom > gestion, preservando Recording Server B. SQL local: SSMS > Databases > Restore Database > Device > archivo final; confirme destino, rutas y permisos. SQL remoto: conserve base segun fabricante. Detenga escritores antes de restaurar; valide DBCC CHECKDB, licencia y contrasena. No use adaptador de laboratorio en B.' }
        [pscustomobject]@{ id='reconnect'; host='Cada grabador / B'; title='Reconectar grabadores'; tab=9; instruction='Uno a uno: Recording Server > Stop Recording Server service > Change Settings > Management Address/Port de B > OK. Server Configurator > Registering servers > Register. Inicie servicio y verifique identidad, video y grabacion. Actualice clientes e integraciones.' }
        [pscustomobject]@{ id='new-recorder'; host='A / B'; title='Instalar nuevo grabador A'; tab=9; instruction='En A instale Recording Server mismo build, URL de B y Device Pack equivalente. Management Client en B > Servers > Recording Servers > A > Storage: configure rutas, capacidad, archivo y retencion. Verifique GUID nuevo, conectividad y B historico activo.' }
        [pscustomobject]@{ id='move'; host='B / A'; title='Traslado manual por lotes'; tab=8; instruction='Management Client > Servers > Recording Servers > B > hardware > Move Hardware. Seleccione A y almacenamiento. Piloto primero, luego lotes pequenos. Compruebe vivo, grabacion nueva, reproduccion anterior, estados y locks. No borrar/agregar hardware ni repetir operaciones inciertas.' }
        [pscustomobject]@{ id='history'; host='B / A'; title='Historico y estado final'; tab=8; instruction='Compare inventario y mismas muestras UTC; revise Evidence Locks, retencion, reglas, clientes, integraciones y RTO/RPO. Mantenga B historico mientras sea requerido. No retire servicio ni medios sin estrategia soportada y autorizacion independiente.' }
        [pscustomobject]@{ id='close'; host='B / A'; title='Respaldo final y entrega'; tab=3; instruction='Cree nuevo respaldo CNF/SQL e inventario final. Revise incidencias y evidencias con responsable independiente; documente retiro historico pendiente. No actualice release en la misma ventana ni retire B automaticamente.' }
    )
}
function Assert-AssistPlan($p) {
    if ($p.schemaVersion -ne 1 -or $p.mode -ne 'AssistedManualMigration' -or $p.productionApproved -ne $false -or $p.executionAllowed -ne $false -or $p.retirementAllowed -ne $false -or $p.hostA -eq $p.hostB) { throw 'Invalid assisted plan.' }
    foreach ($name in @($p.hostA,$p.hostB)) { if ($name -notmatch '\A[A-Za-z0-9][A-Za-z0-9.-]{0,127}\z') { throw 'Distinct valid hosts required.' } }
    if ([string]::IsNullOrWhiteSpace($p.operator) -or $p.operator.Length -gt 100 -or $p.operator -match '[\r\n]') { throw 'Operator required.' }
}
function Get-AssistEvidence([string]$Path) {
    $local=Assert-PackageLocalPath -Path $Path
    $item=Get-Item -LiteralPath $local -Force
    if ($item.PSIsContainer -or $item.Length -lt 1 -or $item.Length -gt 1GB -or $item.Extension -notin @('.txt','.json','.csv','.pdf','.png','.jpg','.jpeg','.mp4')) { throw 'Evidence file not allowed.' }
    [pscustomobject]@{ path=$local; extension=$item.Extension.ToLowerInvariant(); bytes=$item.Length; sha256=(Get-FileHash -LiteralPath $local -Algorithm SHA256).Hash }
}
if ($Mode -in @('CopyPackage','VerifyReceivedPackage')) {
    $expected=if ($Mode -eq 'CopyPackage') { 'COPIAR PAQUETE VERIFICADO' } else { 'VERIFICAR PAQUETE RECIBIDO' }
    if ($Confirmation -cne $expected -or $ManifestHash -notmatch '\A[A-Fa-f0-9]{64}\z') { throw 'Independent manifest hash and confirmation required.' }
    $source=Assert-PackageLocalPath -Path $PackageFolder
    $root=Assert-PackageLocalPath -Path $OutputRoot
    if (-not (Test-Path -LiteralPath $root -PathType Container) -or $root -eq $source -or $root.StartsWith($source.TrimEnd('\')+'\',[StringComparison]::OrdinalIgnoreCase)) { throw 'Separate existing local staging root required.' }
    $manifest=Read-AssistJson (Join-Path $source 'manifest.json')
    if ($manifest.sha256 -ne $ManifestHash) { throw 'Manifest hash differs.' }
    $null=Test-MigrationBackupPackage -Folder $source
    if ((Get-FileHash -LiteralPath (Join-Path $source 'manifest.json') -Algorithm SHA256).Hash -ne $ManifestHash) { throw 'Manifest changed.' }
    if ($Mode -eq 'VerifyReceivedPackage') {
        $folder=New-MigrationWorkspace -Root $root
        $path=Join-Path $folder 'received-package-verification.json'
        Write-MigrationJson -Path $path -Data ([pscustomobject]@{ schemaVersion=1; status='received-hashes-verified'; packageFolder=$source; manifestSha256=$ManifestHash; originHost=$manifest.data.originHost; verifiedOnHost=$env:COMPUTERNAME; atUtc=[DateTime]::UtcNow.ToString('o'); authenticityVerified=$false; restoreTested=$false; restoreApproved=$false; productionApproved=$false })
        [pscustomobject]@{ folder=$folder; path=$path; status='received-hashes-verified'; manifestSha256=$ManifestHash; productionApproved=$false; restoreApproved=$false }
        return
    }
    $total=[decimal]0
    foreach ($item in @($manifest.data.artifacts)) { $total += [decimal]$item.bytes }
    $drive=New-Object IO.DriveInfo([IO.Path]::GetPathRoot($root))
    if ([decimal]$drive.AvailableFreeSpace -lt ($total+10MB)) { throw 'Insufficient staging disk space.' }
    $folder=New-MigrationWorkspace -Root $root
    foreach ($item in @($manifest.data.artifacts)) {
        $src=Assert-PackageLocalPath -Path (Join-Path $source $item.name)
        $dst=Join-Path $folder $item.name
        [IO.File]::Copy($src,$dst,$false)
        if ((Get-FileHash -LiteralPath $dst -Algorithm SHA256).Hash -ne $item.sha256) { throw 'Copied artifact differs; retain incomplete folder.' }
    }
    [IO.File]::Copy((Join-Path $source 'manifest.json'),(Join-Path $folder 'manifest.json'),$false)
    if ((Get-FileHash -LiteralPath (Join-Path $folder 'manifest.json') -Algorithm SHA256).Hash -ne $ManifestHash) { throw 'Copied manifest differs.' }
    $null=Test-MigrationBackupPackage -Folder $folder
    [pscustomobject]@{ folder=$folder; status='copy-hashes-verified'; manifestSha256=$ManifestHash; productionApproved=$false; restoreApproved=$false }
    return
}
if ($Mode -eq 'Plan') {
    if ($Confirmation -cne 'CREAR GUIA ASISTIDA') { throw 'Explicit planning confirmation required.' }
    $root=Assert-PackageLocalPath -Path $OutputRoot
    if (-not (Test-Path -LiteralPath $root -PathType Container)) { throw 'Existing protected workspace required.' }
    $plan=[pscustomobject]@{ schemaVersion=1; mode='AssistedManualMigration'; hostA=$HostA; hostB=$HostB; operator=$Operator; createdAtUtc=[DateTime]::UtcNow.ToString('o'); productionApproved=$false; executionAllowed=$false; retirementAllowed=$false }
    Assert-AssistPlan $plan
    $folder=New-MigrationWorkspace -Root $root
    $path=Join-Path $folder 'assisted-plan.json'
    Write-MigrationJson -Path $path -Data $plan
    [pscustomobject]@{ folder=$folder; planHash=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash; status='planned'; productionApproved=$false }
    return
}
if ($PlanHash -notmatch '\A[A-Fa-f0-9]{64}\z') { throw 'Independent plan hash required.' }
$folder=Assert-PackageLocalPath -Path $JournalFolder
$lock=[IO.File]::Open((Assert-PackageLocalPath -Path (Join-Path $folder 'assisted.lock')),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
try {
    $plan=Read-AssistJson (Join-Path $folder 'assisted-plan.json')
    if ($plan.sha256 -ne $PlanHash) { throw 'Plan hash differs.' }
    Assert-AssistPlan $plan.data
    $rows=New-Object 'System.Collections.Generic.List[object]'
    $previous=$PlanHash; $next=$null; $open=$null; $blocked=$false
    foreach ($step in @(Get-AssistDefinition)) {
        $intentPath=Join-Path $folder ($step.id+'-intent.json')
        $resultPath=Join-Path $folder ($step.id+'-result.json')
        $hasIntent=Test-Path -LiteralPath $intentPath
        $hasResult=Test-Path -LiteralPath $resultPath
        $stepStatus='pending'
        if ($next -or $blocked) {
            if ($hasIntent -or $hasResult) { throw 'Out-of-order journal.' }
        } elseif ($hasIntent) {
            $intent=Read-AssistJson $intentPath
            if ($intent.data.step -cne $step.id -or $intent.data.planSha256 -ne $PlanHash -or $intent.data.previousSha256 -ne $previous -or $intent.data.productionApproved -ne $false) { throw 'Invalid assisted intent.' }
            if ($hasResult) {
                $record=Read-AssistJson $resultPath
                if ($record.data.intentSha256 -ne $intent.sha256 -or $record.data.step -cne $step.id -or $record.data.productionApproved -ne $false -or $record.data.result -cnotin @('Passed','Failed') -or $record.data.evidenceName -notmatch ('\A'+[regex]::Escape($step.id)+'-evidence\.(txt|json|csv|pdf|png|jpg|jpeg|mp4)\z')) { throw 'Invalid assisted result.' }
                $ev=Get-AssistEvidence (Join-Path $folder $record.data.evidenceName)
                if ($ev.sha256 -ne $record.data.evidenceSha256 -or $ev.bytes -ne $record.data.evidenceBytes) { throw 'Recorded evidence changed.' }
                $previous=$record.sha256
                if ($record.data.result -eq 'Failed') { $stepStatus='failed-stop'; $blocked=$true }
                else { $stepStatus='operator-reported-passed' }
            } else { $stepStatus='open-reconcile-before-action'; $next=$step; $open=$intent }
        } elseif ($hasResult) { throw 'Result without intent.' }
        else { $next=$step }
        $rows.Add([pscustomobject]@{ id=$step.id; host=$step.host; title=$step.title; status=$stepStatus; instruction=$step.instruction; tab=$step.tab })
    }
    $status=if ($blocked) { 'failed-stop' } elseif ($open) { 'open-reconcile-before-action' } elseif ($next) { 'pending' } else { 'operator-reported-complete-independent-review-required' }
    if ($Mode -eq 'Status') {
        [pscustomobject]@{ folder=$folder; status=$status; hostA=$plan.data.hostA; hostB=$plan.data.hostB; operator=$plan.data.operator; next=$next; rows=@($rows.ToArray()); productionApproved=$false; executionAllowed=$false; retirementAllowed=$false }
        return
    }
    if ($blocked -or -not $next -or $StepId -cne $next.id) { throw 'Next step mismatch or blocked journal.' }
    if ($Mode -eq 'Begin') {
        if ($open -or $Confirmation -cne 'REGISTRAR INTENCION') { throw 'Do not repeat an open action; reconcile first.' }
        Write-MigrationJson -Path (Join-Path $folder ($next.id+'-intent.json')) -Data ([pscustomobject]@{ step=$next.id; planSha256=$PlanHash; previousSha256=$previous; atUtc=[DateTime]::UtcNow.ToString('o'); productionApproved=$false })
        [pscustomobject]@{ folder=$folder; status='open-reconcile-before-action'; productionApproved=$false }
        return
    }
    if (-not $open -or $Confirmation -cne 'REGISTRAR RESULTADO' -or $Result -cnotin @('Passed','Failed')) { throw 'Open intent and explicit observed result required.' }
    $ev=Get-AssistEvidence $EvidenceFile
    $name=$next.id+'-evidence'+$ev.extension
    $target=Join-Path $folder $name
    # Resume a partially saved evidence copy only if exactly the same bytes.
    if (-not (Test-Path -LiteralPath $target)) { [IO.File]::Copy($ev.path,$target,$false) }
    $copy=Get-AssistEvidence $target
    if ($copy.sha256 -ne $ev.sha256 -or $copy.bytes -ne $ev.bytes) { throw 'Evidence copy differs.' }
    Write-MigrationJson -Path (Join-Path $folder ($next.id+'-result.json')) -Data ([pscustomobject]@{ step=$next.id; intentSha256=$open.sha256; result=$Result; evidenceName=$name; evidenceSha256=$copy.sha256; evidenceBytes=$copy.bytes; atUtc=[DateTime]::UtcNow.ToString('o'); productionApproved=$false })
    [pscustomobject]@{ folder=$folder; status='result-recorded'; productionApproved=$false }
} finally { $lock.Dispose() }

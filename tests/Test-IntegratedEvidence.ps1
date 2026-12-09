# Synthetic integration fixture. Never invokes real SQL, installer, services,
# or REST. Invoked by CI in a disposable Windows runner, not packaged.
[CmdletBinding()]
param()
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
foreach ($module in @('Workspace','BackupPackage','LabCoordinator','FunctionalEvidence','RecorderMoveSequence')) {
    Import-Module (Join-Path $root "src/$module.psm1") -ErrorAction Stop
}
function Assert-True([bool]$Condition,[string]$Message) { if (-not $Condition) { throw $Message } }
function Assert-Throws([scriptblock]$Action,[string]$Message) {
    $threw=$false
    try { & $Action | Out-Null } catch { $threw=$true }
    Assert-True $threw $Message
}
function Get-Hash([string]$Path) { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash }
function New-RecorderFixture([string]$Id,[object[]]$Units=@()) {
    [pscustomobject]@{ recorder=[pscustomobject]@{ id=$Id; name='Synthetic recorder' }; hardware=$Units; hardwareCount=$Units.Count; storage=@() }
}
function New-ProfileFixture([string]$HostName,[string]$Role,[object[]]$Recorders,[string]$SiteId) {
    [pscustomobject]@{
        schemaVersion=1; computerName=$HostName; operatorRole=$Role; detectedRoles=@('ManagementServer'); status='collected'; probes=@()
        advancedProbes=@([pscustomobject]@{ name='xprotectConfiguration'; status='observed'; data=[pscustomobject]@{
            status='observed'; sites=@([pscustomobject]@{ id=$SiteId }); recorders=$Recorders; recorderCount=$Recorders.Count
        } })
    }
}
function Complete-ReviewFixture($Template,[string]$EvidencePath) {
    $Template.operator='Synthetic CI fixture'
    $hash=Get-Hash $EvidencePath
    foreach ($row in $Template.checks) { $row.result='passed'; $row.evidenceFile=[IO.Path]::GetFileName($EvidencePath); $row.evidenceSha256=$hash }
    return $Template
}
function New-ReviewFixture([string]$TemplatePath,[string]$Output,[string]$EvidencePath) {
    $data=Get-Content -LiteralPath $TemplatePath -Raw -Encoding UTF8 | ConvertFrom-Json
    Write-MigrationJson -Path $Output -Data (Complete-ReviewFixture $data $EvidencePath)
}
$temp=Join-Path ([IO.Path]::GetTempPath()) ('DMS-integrated-CI-'+[guid]::NewGuid().ToString('N'))
try {
    $null=New-Item -ItemType Directory -Path $temp
    $package=New-MigrationWorkspace -Root $temp
    $lab=New-MigrationWorkspace -Root $temp
    $output=New-MigrationWorkspace -Root $temp
    $evidence=New-MigrationWorkspace -Root $temp
    $managementEvidence=Join-Path $evidence 'management.txt'
    $moveEvidence=Join-Path $evidence 'movement.txt'
    $historyEvidence=Join-Path $evidence 'history.txt'
    foreach ($file in @($managementEvidence,$moveEvidence,$historyEvidence)) { [IO.File]::WriteAllText($file,'Synthetic fixture; no real video, SQL, installer or approval.') }
    $site=[guid]::NewGuid().ToString()
    $source=[guid]::NewGuid().ToString()
    $target=[guid]::NewGuid().ToString()
    $other=[guid]::NewGuid().ToString()
    $unit=[pscustomobject]@{
        hardware=[pscustomobject]@{ id=[guid]::NewGuid().ToString(); enabled=$true }
        cameras=@([pscustomobject]@{ id=[guid]::NewGuid().ToString(); enabled=$true; recordingEnabled=$true })
        cameraCount=1
    }
    $originHost='FIX-A-'+[guid]::NewGuid().ToString('N')
    $destinationHost='FIX-B-'+[guid]::NewGuid().ToString('N')
    $origin=New-ProfileFixture $originHost Origin @((New-RecorderFixture $source @($unit)),(New-RecorderFixture $other)) $site
    $destination=New-ProfileFixture $destinationHost Destination @((New-RecorderFixture $source @($unit))) $site
    $before=New-ProfileFixture $env:COMPUTERNAME Destination @((New-RecorderFixture $source @($unit)),(New-RecorderFixture $other),(New-RecorderFixture $target)) $site
    $after=New-ProfileFixture $env:COMPUTERNAME Destination @((New-RecorderFixture $source),(New-RecorderFixture $other),(New-RecorderFixture $target @($unit))) $site
    $beforePath=Join-Path $temp 'before.json'; $afterPath=Join-Path $temp 'after.json'
    $destinationPath=Join-Path $temp 'destination.json'
    Write-MigrationJson -Path $beforePath -Data $before
    Write-MigrationJson -Path $afterPath -Data $after
    Write-MigrationJson -Path $destinationPath -Data $destination
    function Set-FixtureServices($p,[string]$m,[string]$rec) {
        $p.probes=@([pscustomobject]@{ name='services'; status='ok'; data=@([pscustomobject]@{Name='FixtureManagement';State=$m},[pscustomobject]@{Name='FixtureRecording';State=$rec}) })
    }
    Set-FixtureServices $origin 'Running' 'Stopped'
    Set-FixtureServices $destination 'Stopped' 'Running'
    $cutBInitial=Join-Path $temp 'cut-b-initial.json'
    Write-MigrationJson -Path $cutBInitial -Data $destination
    Write-MigrationJson -Path (Join-Path $package 'origin-profile.json') -Data $origin
    # Deliberately non-executable, non-database fixture bytes. Never dispatch adapters.
    $installer=Join-Path $temp 'installer-fixture.txt'
    [IO.File]::WriteAllText($installer,'Not an executable.')
    [IO.File]::WriteAllText((Join-Path $package 'configuration.cnf'),'Not a real CNF.')
    [IO.File]::WriteAllText((Join-Path $package 'database-0001.bak'),'Not a SQL backup.')
    $manifestPath=Join-Path $package 'manifest.json'
    Write-MigrationJson -Path $manifestPath -Data ([pscustomobject]@{
        schemaVersion=1; status='artifacts-created'; restoreApproved=$false; originHost=$originHost; sqlServer='FIX-SQL'
        artifacts=@(
            Get-PackageArtifact -Folder $package -Name 'origin-profile.json' -Kind 'origin-profile'
            Get-PackageArtifact -Folder $package -Name 'configuration.cnf' -Kind 'milestone-manual-configuration'
            Get-PackageArtifact -Folder $package -Name 'database-0001.bak' -Kind 'sql-full-copy-only'
        )
        sqlBackups=@([pscustomobject]@{ database='Surveillance'; serverName='FIX-SQL'; fileName='database-0001.bak'; verification='sql-verifyonly-checksum-passed'; copyOnly=$true })
    })
    $manifestHash=Get-Hash $manifestPath
    Write-Host 'INTEGRATION: A/B cutover journal and desktop worker'
    $cutWorker=Join-Path $root 'src/ui/DesktopTasks.ps1'
    $cutRunner=Join-Path $root 'Start-RoleCutover.ps1'
    $cutData=@{ mode='Plan'; workspace=$temp; package=$package; manifest=$manifestHash; a=(Join-Path $package 'origin-profile.json'); b=$cutBInitial; management='FixtureManagement'; recording='FixtureRecording'; old=$source; confirmation='PLANIFICAR CORTE AISLADO' }
    $cutPlan=& $cutWorker -Root $root -Task RoleCutover -InputData $cutData
    Assert-True ($cutPlan.status -eq 'pending' -and $cutPlan.cutPlanHash) 'Desktop cutover plan.'
    $cutCtx=@{ JournalFolder=$cutPlan.folder; PlanHash=$cutPlan.cutPlanHash }
    $cutData.folder=$cutPlan.folder; $cutData.hash=$cutPlan.cutPlanHash; $cutData.mode='Begin'; $cutData.confirmation='REGISTRAR CORTE AISLADO'
    $cutOpen=& $cutWorker -Root $root -Task RoleCutover -InputData $cutData
    if ($cutOpen.status -eq 'desktop-error') {
        # Synthetic fixture only: preserve exact diagnostic for CI, without
        # resubmitting a recorded intent or invoking external operations.
        Write-Host ("Cutover worker: "+$cutOpen.message)
        if (-not (Test-Path -LiteralPath (Join-Path $cutPlan.folder 'cutover-intent.json'))) {
            try { & $cutRunner -Mode Begin @cutCtx -ProfileA $cutData.a -ProfileB $cutData.b -Confirmation 'REGISTRAR CORTE AISLADO' | Out-Null }
            catch { Write-Host ("Synthetic cutover detail: "+$_.Exception.Message+" | "+$_.ScriptStackTrace) }
        } else {
            try { & $cutRunner -Mode Status @cutCtx | Out-Null }
            catch { Write-Host ("Synthetic cutover status detail: "+$_.Exception.Message+" | "+$_.ScriptStackTrace) }
        }
    }
    Assert-True ($cutOpen.status -eq 'cutover-open-reconcile-before-action') 'Desktop records cutover intent.'
    Assert-Throws { & $cutRunner -Mode Begin @cutCtx -ProfileA $cutData.a -ProfileB $cutData.b -Confirmation 'REGISTRAR CORTE AISLADO' } 'Cutover cannot repeat.'
    $cutAAfter=$origin | ConvertTo-Json -Depth 20 | ConvertFrom-Json
    Set-FixtureServices $cutAAfter 'Stopped' 'Running'
    $newNode=New-RecorderFixture $target
    $newNode.storage=@([pscustomobject]@{ id=[guid]::NewGuid().ToString() })
    $cutBAfter=New-ProfileFixture $destinationHost Destination @((New-RecorderFixture $source @($unit)),(New-RecorderFixture $other),$newNode) $site
    Set-FixtureServices $cutBAfter 'Running' 'Running'
    $cutData.a=Join-Path $temp 'cut-a-after.json'; $cutData.b=Join-Path $temp 'cut-b-after.json'
    Write-MigrationJson -Path $cutData.a -Data $cutAAfter
    Write-MigrationJson -Path $cutData.b -Data $cutBAfter
    $cutData.new=$target; $cutData.mode='Observe'
    $cutObserved=& $cutWorker -Root $root -Task RoleCutover -InputData $cutData
    Assert-True ($cutObserved.cutObservation.status -eq 'roles-observed-hardware-not-moved-review-required') 'A/B topology before hardware movement.'
    $cutData.mode='LoadDraft'; $cutData.evidence=$evidence; $cutData.review=''
    $cutDraft=& $cutWorker -Root $root -Task RoleCutover -InputData $cutData
    Assert-True ($cutDraft.cutDraft.checks.Count -eq 8) 'Cutover checklist loaded.'
    $cutData.mode='SaveDraft'; $cutData.confirmation='GUARDAR REVISION DE CORTE'; $cutData.draft=Complete-ReviewFixture $cutDraft.cutDraft $managementEvidence
    $cutSaved=& $cutWorker -Root $root -Task RoleCutover -InputData $cutData
    Assert-True ($cutSaved.status -eq 'cutover-draft-saved') 'Cutover draft saved.'
    $cutData.mode='Record'; $cutData.confirmation='REGISTRAR RESULTADO DE CORTE'; $cutData.review=$cutSaved.cutSaved
    $cutFinal=& $cutWorker -Root $root -Task RoleCutover -InputData $cutData
    Assert-True ($cutFinal.status -eq 'cutover-reported-review-required' -and -not $cutFinal.cutSummary.executionAllowed) 'Cutover final review never certifies execution.'
    $cutIntent=Get-Content -LiteralPath (Join-Path $cutPlan.folder 'cutover-intent.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    [IO.File]::AppendAllText((Join-Path (Join-Path $cutPlan.folder $cutIntent.capture) 'a.json'),' ')
    Assert-Throws { & $cutRunner -Mode Status @cutCtx } 'Changed initial snapshot invalidates cutover journal.'
    $configPath=Join-Path $lab 'lab-coordinator.json'
    Write-MigrationJson -Path $configPath -Data ([pscustomobject]@{
        schemaVersion=1; mode='IsolatedSameVersionLab'; host=$env:COMPUTERNAME; originHost=$originHost; destinationHost=$destinationHost
        packageFolder=$package; manifestSha256=$manifestHash; destinationProfile=$destinationPath; destinationSha256=(Get-Hash $destinationPath)
        installer=$installer; installerSha256=(Get-Hash $installer); productionApproved=$false
    })
    $configHash=Get-Hash $configPath
    # Build synthetic records, not actual adapter results. The real readers and
    # review API verify dependency chains and hashes.
    $stages=@(
        @('prepare','integration-dossier.json','correlated-preparation-only'),
        @('discover','installer-discovery-result.json','arguments-generated-review-required'),
        @('install','lab-install-result.json','installer-returned-success-validation-required'),
        @('restore','management-restore-result.json','lab-configuration-sql-restored'),
        @('validate','management-validation.json','observed-configuration-matches-review-required')
    )
    foreach ($stage in $stages) {
        $id=$stage[0]
        $intent=Join-Path $lab "stage-$id-intent.json"
        $result=Join-Path $lab "stage-$id-result.json"
        $artifact=Join-Path $lab $stage[1]
        Write-MigrationJson -Path $intent -Data ([pscustomobject]@{ step=$id; configSha256=$configHash; productionApproved=$false })
        Assert-True ((Get-LabCoordinatorStatus -Folder $lab).status -eq 'recovery-required') 'An intent without result must block progress.'
        $counts=[pscustomobject]@{ recorders=2; hardware=1; cameras=1 }
        Write-MigrationJson -Path $artifact -Data ([pscustomobject]@{
            status=$stage[2]; productionApproved=$false; host=$env:COMPUTERNAME; manifestSha256=$manifestHash
            issues=@(); baselineCounts=$counts; observedCounts=$counts
        })
        Write-MigrationJson -Path $result -Data ([pscustomobject]@{
            step=$id; intentSha256=(Get-Hash $intent); status='module-returned'; artifactPath=$artifact; artifactSha256=(Get-Hash $artifact); productionApproved=$false
        })
        Register-LabCoordinatorReview -Folder $lab -Step $id -ExpectedResultHash (Get-Hash $result) -EvidenceFile $managementEvidence
    }
    $basis=Get-LabFunctionalBasis -Folder $lab
    $functionalPath=Join-Path $temp 'functional.json'
    Write-MigrationJson -Path $functionalPath -Data (Complete-ReviewFixture (New-LabFunctionalTemplate -Basis $basis) $managementEvidence)
    $transition=Join-Path $root 'Start-RecorderTransition.ps1'
    $audit=Join-Path $root 'Start-IntegrationReview.ps1'
    $plan=& $transition -Mode Plan -OutputRoot $temp -Profile $beforePath -SourceRecorder $source -TargetRecorder $target -Confirmation 'ENSAYO AISLADO'
    $ctx=@{ JournalFolder=$plan.folder; PlanHash=$plan.planHash }
    $historyPath=Join-Path $temp 'history.json'
    $args=@{ LabFolder=$lab; FunctionalResults=$functionalPath; FunctionalEvidenceFolder=$evidence; JournalFolder=$plan.folder; PlanHash=$plan.planHash; CurrentProfile=$afterPath; HistoryResults=$historyPath; HistoryEvidenceFolder=$evidence; OutputRoot=$output }
    Write-Host 'INTEGRATION: pending journal must not assess history'
    $result=& $audit @args
    Assert-True ($result.status -eq 'integrated-evidence-incomplete-stop') 'Pending transition cannot pass.'
    $pre=& $transition -Mode HistoryPreTemplate @ctx -Profile $beforePath
    $prePath=Join-Path $temp 'pre.json'
    New-ReviewFixture $pre.path $prePath $historyEvidence
    $null=& $transition -Mode HistoryPreAssess @ctx -Profile $beforePath -ResultsFile $prePath -EvidenceFolder $evidence -Confirmation 'REGISTRAR HISTORICO PREVIO'
    $open=& $transition -Mode Begin @ctx -Profile $beforePath -Confirmation 'REGISTRAR LOTE DE ENSAYO'
    $result=& $audit @args
    Assert-True ($result.status -eq 'integrated-evidence-incomplete-stop') 'Interrupted intent cannot pass.'
    Assert-Throws { & $transition -Mode Begin @ctx -Profile $beforePath -Confirmation 'REGISTRAR LOTE DE ENSAYO' } 'No duplicate begin.'
    Assert-Throws { & $transition -Mode SubmitApiPilot @ctx -LabFolder $lab } 'No live pilot without gateway and confirmation.'
    $pilotTemplate=& $transition -Mode ApiPilotTemplate @ctx -LabFolder $lab
    Assert-True ($pilotTemplate.status -eq 'pilot-preflight-template-ready' -and (Test-Path -LiteralPath $pilotTemplate.path)) 'Isolated pilot template uses correlated journal.'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $plan.folder 'batch-000001-api-intent.json'))) 'Read-only preparation must not create submission intent.'
    $worker=Join-Path $root 'src/ui/DesktopTasks.ps1'
    $pilotDraft=& $worker -Root $root -Task LoadMoveReview -InputData @{ folder=$plan.folder; hash=$plan.planHash; review=''; evidence=$evidence; reviewKind='pilot'; lab=$lab }
    Assert-True ($pilotDraft.status -eq 'move-review-loaded' -and $pilotDraft.moveDraft.checks.Count -eq 8) 'Desktop loads pilot checklist.'
    $savedPilot=& $worker -Root $root -Task SaveMoveReview -InputData @{ folder=$plan.folder; hash=$plan.planHash; evidence=$evidence; reviewKind='pilot'; lab=$lab; workspace=$temp; draft=(Complete-ReviewFixture $pilotDraft.moveDraft $historyEvidence); confirmation='GUARDAR REVISION DE LOTE' }
    Assert-True ($savedPilot.moveSavedKind -eq 'pilot' -and $savedPilot.moveSavedHash -eq (Get-Hash $savedPilot.moveSaved)) 'Pilot draft and independent hash available.'
    $blockedPilot=& $worker -Root $root -Task ApiPilot -InputData @{ mode='SubmitApiPilot'; confirmation='incorrect' }
    Assert-True ($blockedPilot.status -eq 'desktop-error') 'Desktop blocks missing exact confirmation before any dispatch.'
    $blockedPilot=& $worker -Root $root -Task ApiPilot -InputData @{ mode='SubmitApiPilot'; confirmation='EJECUTAR UN PILOTO API AISLADO'; folder=$plan.folder; hash=$plan.planHash; lab=$lab; token=$null }
    Assert-True ($blockedPilot.status -eq 'desktop-error' -and -not (Test-Path -LiteralPath (Join-Path $plan.folder 'batch-000001-api-intent.json'))) 'Desktop blocks missing token without any submission.'
    $reviewPath=Join-Path $temp 'batch.json'
    New-ReviewFixture $open.reviewTemplate $reviewPath $moveEvidence
    $null=& $transition -Mode Record @ctx -Profile $afterPath -ResultsFile $reviewPath -EvidenceFolder $evidence -Confirmation 'REGISTRAR RESULTADO DE ENSAYO'
    $history=& $transition -Mode HistoryTemplate @ctx -Profile $afterPath
    New-ReviewFixture $history.path $historyPath $historyEvidence
    Write-Host 'INTEGRATION: full synthetic chain and desktop worker'
    $result=& $audit @args
    $report=Get-Content -LiteralPath $result.path -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-True ($result.status -eq 'integrated-evidence-reported-review-required' -and $result.sha256 -eq (Get-Hash $result.path)) 'Full synthetic chain must correlate.'
    Assert-True (-not $report.productionApproved -and -not $report.retirementAllowed -and -not $report.liveLabCertified -and -not $report.executionAllowed -and -not $report.upgradeApproved) 'No certification or execution from fixtures.'
    $worker=Join-Path $root 'src/ui/DesktopTasks.ps1'
    $desktop=& $worker -Root $root -Task IntegrationAudit -InputData @{ workspace=$output; lab=$lab; functional=$functionalPath; functionalEvidence=$evidence; move=$plan.folder; hash=$plan.planHash; profile=$afterPath; history=$historyPath; historyEvidence=$evidence }
    Assert-True ($desktop.status -eq $result.status -and @($desktop.integrationRows).Count -eq 6 -and $desktop.integrationReport -match 'SHA-256:') 'Desktop worker must expose verified audit.'
    Write-Host 'INTEGRATION: mismatched site, stale profile and altered evidence'
    $foreign=New-ProfileFixture $env:COMPUTERNAME Destination @((New-RecorderFixture $source @($unit)),(New-RecorderFixture $other),(New-RecorderFixture $target)) ([guid]::NewGuid().ToString())
    $foreignPath=Join-Path $temp 'foreign.json'
    Write-MigrationJson -Path $foreignPath -Data $foreign
    $foreignPlan=& $transition -Mode Plan -OutputRoot $temp -Profile $foreignPath -SourceRecorder $source -TargetRecorder $target -Confirmation 'ENSAYO AISLADO'
    $wrong=$args.Clone(); $wrong.JournalFolder=$foreignPlan.folder; $wrong.PlanHash=$foreignPlan.planHash
    $result=& $audit @wrong
    Assert-True ($result.status -eq 'integrated-evidence-incomplete-stop' -and 'Cross-stage identity differences.' -in $result.blockers) 'Different site must block.'
    $wrong=$args.Clone(); $wrong.CurrentProfile=$beforePath
    Assert-Throws { & $audit @wrong } 'Stale topology must block final review.'
    $wrong=$args.Clone(); $wrong.PlanHash=('F'*64)
    Assert-Throws { & $audit @wrong } 'Wrong original hash must fail.'
    [IO.File]::AppendAllText($historyEvidence,' tampered')
    Assert-Throws { & $audit @args } 'Altered pre/post historical evidence rejected.'
    [IO.File]::AppendAllText($managementEvidence,' tampered')
    Assert-Throws { & $audit @args } 'Altered functional evidence rejected.'
    [IO.File]::AppendAllText((Join-Path $package 'database-0001.bak'),' tampered')
    Assert-Throws { Get-LabFunctionalBasis -Folder $lab } 'Altered package rejected.'
    Write-Host 'Integrated synthetic evidence scenarios passed. No real laboratory operations performed.'
}
finally { if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force } }

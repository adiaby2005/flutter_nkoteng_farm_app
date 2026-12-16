param([switch]$Apply)
$ErrorActionPreference = 'Stop'
Set-Location (Split-Path -Parent $PSScriptRoot)
$project = 'nkoteng-farm-app'
$names = @('nkTrainingBuildingsState','nkArchiveTrainingBuilding','nkRealSubjectHistory','nkFreezeFarmForOpening','nkActivateFarm','nkCutoverState')
Write-Host "Projet : $project. Six fonctions ciblees, cinq nouvelles. Aucun appel de gel, d'archivage ou d'activation."
$names | Write-Host
if (-not $Apply) { Write-Host 'Dry run. Apres validation locale et emulateur, ajouter -Apply.'; return }
$only = ($names | ForEach-Object { "functions:default:$_" }) -join ','
firebase deploy --only $only --project $project
if ($LASTEXITCODE -ne 0) { throw 'Deploiement incomplet. Ne pas geler. Examiner le journal.' }
firebase functions:list --project $project
if ($LASTEXITCODE -ne 0) { throw 'Impossible de verifier les fonctions. Ne pas geler.' }

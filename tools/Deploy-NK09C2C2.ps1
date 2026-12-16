param([switch]$Apply)
$ErrorActionPreference = 'Stop'
$project = 'nkoteng-farm-app'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root
$names = @(
  'nkCutoverState',
  'nkCentralEggStockState','nkSaveCentralEggInventory',
  'nkFarmRealOpeningState','nkSaveFarmRealOpening',
  'nkDepotOpeningState','nkReconcileDepotOpening',
  'nkCommercialListDepots','nkCommercialState','nkCommercialList',
  'nkGetWholesaleTariff','nkSaveWholesaleTariff','nkSaveRetailTariff',
  'nkDispatchWholesale','nkReceiveWholesale','nkPayWholesale',
  'nkSaveRetailCustomer','nkSellRetail','nkRecoverRetail','nkAdjustDepotInventory',
  'nkDailyWorkspaceState','nkSaveZoneDailyReport','nkSaveDailyDeclaration',
  'nkCountCentralEggStock','nkRecordCentralEggLoss',
  'nkRealInputsState','nkRealAddPurchase','nkRealSaveItem','nkRealAdjustItemStock'
)
Write-Host "Projet : $project"
Write-Host "29 fonctions ciblees (dont nkCutoverState mise a jour). Aucun gel ni activation."
if (-not $Apply) { $names | Write-Host; Write-Host 'Dry run: ajouter -Apply pour deployer, apres validation locale et emulateur.'; return }
if (-not (Test-Path '.\functions\live_operations.js')) { throw 'Correctif absent.' }
firebase deploy --only firestore:rules --project $project
if ($LASTEXITCODE -ne 0) { throw 'Echec des regles. Aucun deploiement supplementaire.' }
for ($i=0; $i -lt $names.Count; $i+=7) {
  $end=[Math]::Min($i+6,$names.Count-1)
  $only=($names[$i..$end] | ForEach-Object { "functions:default:$_" }) -join ','
  firebase deploy --only $only --project $project
  if ($LASTEXITCODE -ne 0) { throw "Echec du groupe $i-$end. Le gel reste desactive. Arreter et examiner le journal." }
}
firebase functions:list --project $project
if ($LASTEXITCODE -ne 0) { throw 'Impossible de verifier la liste des fonctions.' }

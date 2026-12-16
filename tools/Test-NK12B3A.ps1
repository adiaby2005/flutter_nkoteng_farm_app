param([Parameter(Mandatory=$true)][string]$CopyUrl,[Parameter(Mandatory=$true)][string]$ProductionUrl)
$ErrorActionPreference = 'Stop'
$project = 'nkoteng-farm-app'
$sa = "nk-sheets-test@$project.iam.gserviceaccount.com"
try {
    $caller = (& gcloud auth print-access-token --project $project --quiet | Out-String).Trim()
    if ($LASTEXITCODE -ne 0 -or -not $caller) { throw 'Authentification gcloud impossible.' }
    $uri = "https://iamcredentials.googleapis.com/v1/projects/-/serviceAccounts/${sa}:generateAccessToken"
    $body = @{ scope = @('https://www.googleapis.com/auth/spreadsheets.readonly'); lifetime = '600s' } | ConvertTo-Json -Compress
    $credential = Invoke-RestMethod -Method Post -Uri $uri -Headers @{ Authorization = "Bearer $caller" } -ContentType 'application/json' -Body $body
    if (-not $credential.accessToken) { throw 'Jeton Sheets absent.' }
    $credential.accessToken | & node (Join-Path $PSScriptRoot 'Probe-NK12B3A.cjs') '--remote' $CopyUrl $ProductionUrl
    if ($LASTEXITCODE -ne 0) { throw 'Previsualisation interrompue.' }
} finally { Remove-Variable caller,credential -ErrorAction SilentlyContinue }

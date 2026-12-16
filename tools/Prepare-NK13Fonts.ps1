$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$pub = Join-Path $root 'pubspec.yaml'
$dir = Join-Path $root 'assets/fonts'
New-Item -ItemType Directory -Path $dir -Force | Out-Null
$base = 'https://raw.githubusercontent.com/notofonts/noto-fonts/main'
foreach ($name in @('NotoSans-Regular.ttf','NotoSans-Bold.ttf','LICENSE')) {
    $dest = Join-Path $dir $name
    $url = if ($name -eq 'LICENSE') { "$base/LICENSE" } else { "$base/hinted/ttf/NotoSans/$name" }
    if (-not (Test-Path $dest)) {
        Invoke-WebRequest -Uri $url -OutFile "$dest.download" -UseBasicParsing
        Move-Item -LiteralPath "$dest.download" -Destination $dest -Force
    }
    if ($name -ne 'LICENSE') {
        $bytes = [IO.File]::ReadAllBytes($dest)
        if ($bytes.Length -lt 10000 -or $bytes[0] -ne 0 -or $bytes[1] -ne 1 -or $bytes[2] -ne 0 -or $bytes[3] -ne 0) { throw "Invalid TTF: $name" }
    } elseif (-not ((Get-Content -LiteralPath $dest -Raw) -match 'SIL OPEN FONT LICENSE')) { throw 'Invalid font license' }
}
$yaml = [IO.File]::ReadAllText($pub)
if ($yaml -notmatch '(?m)^    - assets/fonts/\s*$') {
    if ($yaml -match '(?m)^  assets:[ \t]*\r?$') {
        $yaml = [regex]::new('(?m)^  assets:[ \t]*\r?$').Replace($yaml, "  assets:`n    - assets/fonts/", 1)
    } elseif ($yaml -match '(?m)^flutter:[ \t]*\r?$') {
        $yaml = [regex]::new('(?m)^flutter:[ \t]*\r?$').Replace($yaml, "flutter:`n  assets:`n    - assets/fonts/", 1)
    } else { throw 'Flutter section not found in pubspec.yaml' }
    [IO.File]::WriteAllText($pub,$yaml,[Text.UTF8Encoding]::new($false))
}
Write-Host 'Unicode fonts and license ready; pubspec updated.'

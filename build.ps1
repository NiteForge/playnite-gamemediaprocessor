param(
    [switch]$Pack,
    [switch]$NoSync
)

$ErrorActionPreference = "Stop"
$root = $PSScriptRoot

# 1. Validate PowerShell syntax
$psmPath = Join-Path $root "GameMediaProcessor.psm1"
$tokens = $null
$errors = $null
[System.Management.Automation.Language.Parser]::ParseFile($psmPath, [ref]$tokens, [ref]$errors) | Out-Null
if ($errors.Count -gt 0) {
    foreach ($e in $errors) { Write-Error $e.Message }
    exit 1
}
Write-Host "Syntax OK: GameMediaProcessor.psm1 ($($tokens.Count) tokens, 0 errors)"

# 2. Sync to local Playnite Extensions folder
if (-not $NoSync) {
    $dest = Join-Path $env:APPDATA "Playnite\Extensions\Game_Media_Processor"
    New-Item -ItemType Directory -Path $dest -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $root "GameMediaProcessor.psm1") -Destination $dest -Force
    Copy-Item -LiteralPath (Join-Path $root "extension.yaml") -Destination $dest -Force
    Copy-Item -LiteralPath (Join-Path $root "icon.png") -Destination $dest -Force
    Write-Host "Synced to $dest"
}

# 3. Pack .pext
if ($Pack) {
    $ver = (Select-String -Path (Join-Path $root "extension.yaml") -Pattern '^Version:\s*(.+)$').Matches[0].Groups[1].Value.Trim()
    $verSlug = $ver -replace '\.', '_'
    $distDir = Join-Path $root "dist"
    New-Item -ItemType Directory -Path $distDir -Force | Out-Null
    $zipPath = Join-Path $distDir "Game_Media_Processor_${verSlug}.zip"
    $pextPath = Join-Path $distDir "Game_Media_Processor_${verSlug}.pext"
    if (Test-Path $zipPath) { Remove-Item $zipPath -Force }
    if (Test-Path $pextPath) { Remove-Item $pextPath -Force }
    Compress-Archive -Path (Join-Path $root "extension.yaml"), $psmPath, (Join-Path $root "icon.png") -DestinationPath $zipPath -Force
    Move-Item -LiteralPath $zipPath -Destination $pextPath -Force
    Write-Host "Packed .pext: $pextPath"
}

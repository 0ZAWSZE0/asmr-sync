[CmdletBinding()]
param(
    [string]$Flutter = 'flutter'
)

$ErrorActionPreference = 'Stop'
if ([string]::IsNullOrWhiteSpace($env:PATHEXT) -or $env:PATHEXT -notmatch '\.EXE') {
    $env:PATHEXT = '.COM;.EXE;.BAT;.CMD;.VBS;.VBE;.JS;.JSE;.WSF;.WSH;.MSC;.CPL'
}

$repoRoot = [System.IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot))

$flutterCmd = Get-Command $Flutter -ErrorAction SilentlyContinue
if ($null -eq $flutterCmd -and (Test-Path -LiteralPath $Flutter)) {
    $flutterPath = [System.IO.Path]::GetFullPath($Flutter)
}
elseif ($null -ne $flutterCmd) {
    $flutterPath = $flutterCmd.Source
}
else {
    throw "Could not locate Flutter CLI ('$Flutter'). Pass -Flutter or add flutter/bin to PATH."
}

$flutterBinDir = Split-Path -Parent $flutterPath
$flutterRoot = Split-Path -Parent $flutterBinDir
$env:PATH = "$flutterBinDir;$env:PATH"
$env:FLUTTER_ROOT = $flutterRoot

Write-Host "==> Capturing real UI screenshots from AsmrSyncApp..."
Write-Host "    FLUTTER_ROOT=$flutterRoot"

Push-Location $repoRoot
try {
    & $flutterPath test --dart-define=CAPTURE_SCREENSHOTS=true test/readme_screenshots_test.dart
    if ($LASTEXITCODE -ne 0) {
        throw "Screenshot capture failed with exit code $LASTEXITCODE."
    }

    $screenshots = Get-ChildItem -LiteralPath (Join-Path $repoRoot 'docs\screenshots') -Filter '*.png' | Sort-Object Name
    if ($screenshots.Count -eq 0) {
        throw 'No screenshot PNG files were generated under docs/screenshots/.'
    }
    Write-Host "==> Captured $($screenshots.Count) screenshots:"
    foreach ($shot in $screenshots) {
        Write-Host ("    - docs/screenshots/{0} ({1:N1} KB)" -f $shot.Name, ($shot.Length / 1KB))
    }
}
finally {
    Pop-Location
}

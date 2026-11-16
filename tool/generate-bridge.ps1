param(
    [string]$Codegen = $env:FRB_CODEGEN,
    [string]$Flutter = 'flutter'
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($Codegen)) {
    throw 'Pass -Codegen or set FRB_CODEGEN to flutter_rust_bridge_codegen 2.13.0.'
}

$flutterDirectory = Split-Path -Parent $Flutter
if ($flutterDirectory -and (Test-Path $flutterDirectory)) {
    $env:PATH = "$flutterDirectory;$env:PATH"
}

Push-Location $repoRoot
try {
    & $Codegen generate
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
} finally {
    Pop-Location
}

param(
    [string]$Flutter = 'flutter',
    [string]$Cargo = 'cargo',
    [switch]$BuildWindows
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$flutterDirectory = Split-Path -Parent $Flutter
$cargoDirectory = Split-Path -Parent $Cargo
if ($flutterDirectory -and (Test-Path $flutterDirectory)) {
    $env:PATH = "$flutterDirectory;$env:PATH"
}
if ($cargoDirectory -and (Test-Path $cargoDirectory)) {
    $env:PATH = "$cargoDirectory;$env:PATH"
}

Push-Location $repoRoot
try {
    Write-Host '==> Rust tests'
    & $Cargo test --manifest-path rust/Cargo.toml --locked
    if ($LASTEXITCODE -ne 0) { throw "Rust tests failed with exit code $LASTEXITCODE" }

    Write-Host '==> Flutter widget tests'
    & $Flutter test
    if ($LASTEXITCODE -ne 0) { throw "Flutter tests failed with exit code $LASTEXITCODE" }

    Write-Host '==> Flutter analyzer'
    & $Flutter analyze
    if ($LASTEXITCODE -ne 0) { throw "Flutter analyze failed with exit code $LASTEXITCODE" }

    if ($BuildWindows) {
        Write-Host '==> Windows debug build'
        & $Flutter build windows --debug
        if ($LASTEXITCODE -ne 0) { throw "Windows build failed with exit code $LASTEXITCODE" }
    }
} finally {
    Pop-Location
}

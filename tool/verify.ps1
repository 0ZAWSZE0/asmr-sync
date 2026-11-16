param(
    [string]$Flutter = 'flutter',
    [string]$Cargo = 'cargo',
    [switch]$BuildWindows
)

$ErrorActionPreference = 'Stop'
if ([string]::IsNullOrWhiteSpace($env:PATHEXT) -or $env:PATHEXT -notmatch '\.EXE') {
    $env:PATHEXT = '.COM;.EXE;.BAT;.CMD;.VBS;.VBE;.JS;.JSE;.WSF;.WSH;.MSC;.CPL'
}
$repoRoot = Split-Path -Parent $PSScriptRoot
$flutterDirectory = Split-Path -Parent $Flutter
$cargoDirectory = Split-Path -Parent $Cargo
if ($flutterDirectory -and (Test-Path $flutterDirectory)) {
    $env:PATH = "$flutterDirectory;$env:PATH"
}
if ($cargoDirectory -and (Test-Path $cargoDirectory)) {
    $env:PATH = "$cargoDirectory;$env:PATH"
}

function Invoke-ExternalCommand {
    param(
        [string]$FilePath,
        [string]$Operation,
        [string[]]$CommandArguments
    )
    $process = Start-Process -FilePath $FilePath -ArgumentList $CommandArguments -WorkingDirectory $repoRoot -Wait -PassThru -NoNewWindow
    if ($process.ExitCode -ne 0) {
        throw "$Operation failed with exit code $($process.ExitCode)."
    }
}

Push-Location $repoRoot
try {
    Write-Host '==> Rust formatting'
    Invoke-ExternalCommand -FilePath $Cargo -Operation 'Rust formatting' -CommandArguments @('fmt', '--manifest-path', 'rust/Cargo.toml', '--', '--check')

    Write-Host '==> Rust check'
    Invoke-ExternalCommand -FilePath $Cargo -Operation 'Rust check' -CommandArguments @('check', '--manifest-path', 'rust/Cargo.toml', '--locked')

    Write-Host '==> Rust tests'
    Invoke-ExternalCommand -FilePath $Cargo -Operation 'Rust tests' -CommandArguments @('test', '--manifest-path', 'rust/Cargo.toml', '--locked')

    Write-Host '==> Flutter widget tests'
    Invoke-ExternalCommand -FilePath $Flutter -Operation 'Flutter tests' -CommandArguments @('test')

    Write-Host '==> Flutter analyzer'
    Invoke-ExternalCommand -FilePath $Flutter -Operation 'Flutter analyze' -CommandArguments @('analyze')

    if ($BuildWindows) {
        Write-Host '==> Windows debug build'
        Invoke-ExternalCommand -FilePath $Flutter -Operation 'Windows build' -CommandArguments @('build', 'windows', '--debug')
    }
} finally {
    Pop-Location
}

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$Version,
    [int]$BuildNumber = 0,
    [switch]$CreateTag
)

$ErrorActionPreference = 'Stop'
$repoRoot = [System.IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot))

$cleanVersion = $Version.Trim() -replace '^[vV]', ''
if ($cleanVersion -notmatch '^\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?$') {
    throw "Invalid semantic version '$Version'. Expected format: X.Y.Z or X.Y.Z-prerelease"
}

$pubspecPath = Join-Path $repoRoot 'pubspec.yaml'
$cargoTomlPath = Join-Path $repoRoot 'rust\Cargo.toml'
$appVersionPath = Join-Path $repoRoot 'lib\update\app_version.dart'
$changelogPath = Join-Path $repoRoot 'CHANGELOG.md'

$pubspecText = [System.IO.File]::ReadAllText($pubspecPath, [System.Text.UTF8Encoding]::new($false))
$pubspecMatch = [regex]::Match($pubspecText, '(?m)^version:\s*([^\s+]+)(?:\+(\d+))?\s*$')
if (-not $pubspecMatch.Success) {
    throw 'Could not locate version line in pubspec.yaml.'
}
$currentBuild = if ($pubspecMatch.Groups[2].Success) { [int]$pubspecMatch.Groups[2].Value } else { 0 }
$nextBuild = if ($BuildNumber -gt 0) { $BuildNumber } else { $currentBuild + 1 }

# 1. Update pubspec.yaml
$updatedPubspec = [regex]::Replace(
    $pubspecText,
    '(?m)^version:\s*[^\r\n]+',
    "version: $cleanVersion+$nextBuild",
    1
)
[System.IO.File]::WriteAllText($pubspecPath, $updatedPubspec, [System.Text.UTF8Encoding]::new($false))

# 2. Update rust/Cargo.toml
$cargoText = [System.IO.File]::ReadAllText($cargoTomlPath, [System.Text.UTF8Encoding]::new($false))
$updatedCargo = [regex]::Replace(
    $cargoText,
    '(?ms)(\[package\].*?^version\s*=\s*")[^"]+(")',
    "`${1}$cleanVersion`${2}",
    1
)
if ($updatedCargo -eq $cargoText -and $cargoText -notmatch "(?m)^version\s*=\s*`"$([regex]::Escape($cleanVersion))`"") {
    throw 'Failed to update [package] version in rust/Cargo.toml.'
}
[System.IO.File]::WriteAllText($cargoTomlPath, $updatedCargo, [System.Text.UTF8Encoding]::new($false))

# 3. Update lib/update/app_version.dart defaultValue
$appVersionText = [System.IO.File]::ReadAllText($appVersionPath, [System.Text.UTF8Encoding]::new($false))
$updatedAppVersion = [regex]::Replace(
    $appVersionText,
    "(const String kAppVersion = String\.fromEnvironment\(\s*'APP_VERSION',\s*defaultValue:\s*')[^']+(')",
    "`${1}$cleanVersion`${2}",
    1
)
if ($updatedAppVersion -eq $appVersionText -and $appVersionText -notmatch "defaultValue:\s*'$([regex]::Escape($cleanVersion))'") {
    throw 'Failed to update kAppVersion defaultValue in lib/update/app_version.dart.'
}
[System.IO.File]::WriteAllText($appVersionPath, $updatedAppVersion, [System.Text.UTF8Encoding]::new($false))

# 4. Update rust/Cargo.lock offline
Push-Location $repoRoot
try {
    & cargo update -p asmr_sync_core --offline --manifest-path rust/Cargo.toml
    if ($LASTEXITCODE -ne 0) {
        throw "cargo update failed with exit code $LASTEXITCODE"
    }
}
finally {
    Pop-Location
}

# 5. Prepend CHANGELOG.md section if missing
if (Test-Path -LiteralPath $changelogPath) {
    $changelogText = [System.IO.File]::ReadAllText($changelogPath, [System.Text.UTF8Encoding]::new($false))
    $headingPattern = "(?m)^## \[$([regex]::Escape($cleanVersion))\]"
    if ($changelogText -notmatch $headingPattern) {
        $today = (Get-Date).ToString('yyyy-MM-dd')
        $template = "## [$cleanVersion] - $today`r`n`r`n### Added`r`n- TBD`r`n`r`n"
        $firstHeading = [regex]::Match($changelogText, '(?m)^## \[')
        if ($firstHeading.Success) {
            $updatedChangelog = $changelogText.Insert($firstHeading.Index, $template)
        }
        else {
            $updatedChangelog = $changelogText.TrimEnd() + "`r`n`r`n" + $template
        }
        [System.IO.File]::WriteAllText($changelogPath, $updatedChangelog, [System.Text.UTF8Encoding]::new($false))
        Write-Host "Added template section for [$cleanVersion] in CHANGELOG.md"
    }
}

Write-Host "Updated version to $cleanVersion+$nextBuild across:"
Write-Host "  - pubspec.yaml"
Write-Host "  - rust/Cargo.toml (+ rust/Cargo.lock)"
Write-Host "  - lib/update/app_version.dart"

if ($CreateTag) {
    Write-Host "Note: Commit your changes and CHANGELOG.md first, then run:"
    Write-Host "  git tag -a v$cleanVersion -m `"Release v$cleanVersion`""
    Write-Host "  git push origin main feature/asmr-sync v$cleanVersion"
}

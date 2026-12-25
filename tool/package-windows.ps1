[CmdletBinding()]
param(
    [string]$Flutter = 'flutter',
    [string]$PackageRoot = '',
    [string]$ZipPath = '',
    [string]$Version = '',
    [int]$BuildNumber = 0,
    [switch]$SkipBuild
)

$ErrorActionPreference = 'Stop'
if ([string]::IsNullOrWhiteSpace($env:PATHEXT) -or $env:PATHEXT -notmatch '\.EXE') {
    $env:PATHEXT = '.COM;.EXE;.BAT;.CMD;.VBS;.VBE;.JS;.JSE;.WSF;.WSH;.MSC;.CPL'
}
$repoRoot = [System.IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot))
$releaseDirectory = Join-Path $repoRoot 'build\windows\x64\runner\Release'
$readmeTemplate = Join-Path $repoRoot 'tool\release\README-PORTABLE.txt'
$noticesTemplate = Join-Path $repoRoot 'tool\release\THIRD_PARTY_NOTICES.txt'

if ([string]::IsNullOrWhiteSpace($PackageRoot)) {
    $PackageRoot = Join-Path $repoRoot 'output\portable\asmr-sync'
}
$pubspecPath = Join-Path $repoRoot 'pubspec.yaml'
$pubspecVersionLine = Select-String -LiteralPath $pubspecPath -Pattern '^version:\s*([^\s+]+)(?:\+(\d+))?' | Select-Object -First 1
if ($null -eq $pubspecVersionLine -or $pubspecVersionLine.Matches.Count -eq 0) {
    throw 'Cannot read the application version from pubspec.yaml.'
}
if ([string]::IsNullOrWhiteSpace($Version)) {
    $resolvedVersion = $pubspecVersionLine.Matches[0].Groups[1].Value.Trim()
}
else {
    $resolvedVersion = $Version.Trim() -replace '^[vV]', ''
}
if ($resolvedVersion -notmatch '^(\d+\.\d+\.\d+)(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?$') {
    throw "Invalid semantic version: '$resolvedVersion'."
}
$numericBuildName = $Matches[1]
$version = ($resolvedVersion -split '\+', 2)[0]
$resolvedBuildNumber = if ($BuildNumber -gt 0) {
    $BuildNumber
}
elseif ($pubspecVersionLine.Matches[0].Groups[2].Success) {
    [int]$pubspecVersionLine.Matches[0].Groups[2].Value
}
else {
    1
}

if ([string]::IsNullOrWhiteSpace($ZipPath)) {
    $ZipPath = Join-Path $repoRoot ("output\release\asmr-sync-$version-windows-x64.zip")
}

$PackageRoot = [System.IO.Path]::GetFullPath($PackageRoot)
$ZipPath = [System.IO.Path]::GetFullPath($ZipPath)
$trimmedRepoRoot = $repoRoot.TrimEnd('\')
$trimmedPackageRoot = $PackageRoot.TrimEnd('\')

if ($trimmedPackageRoot.Equals($trimmedRepoRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
    throw 'PackageRoot must not be the repository root.'
}
if ($trimmedPackageRoot.Length -le 3) {
    throw 'PackageRoot must not be a drive root.'
}
if ($trimmedRepoRoot.StartsWith($trimmedPackageRoot + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
    throw 'PackageRoot must not contain the repository root.'
}
if ($trimmedPackageRoot.Equals($releaseDirectory.TrimEnd('\'), [System.StringComparison]::OrdinalIgnoreCase)) {
    throw 'PackageRoot must not be the Flutter Release output directory.'
}

function Invoke-ExternalCommand {
    param(
        [string]$FilePath,
        [string[]]$CommandArguments,
        [string]$Operation,
        [string]$WorkingDirectory
    )
    Push-Location $WorkingDirectory
    try {
        & $FilePath @CommandArguments
        if ($LASTEXITCODE -ne 0) {
            throw "$Operation failed with exit code $LASTEXITCODE."
        }
    }
    finally {
        Pop-Location
    }
}

function Find-VcRuntimeDirectory {
    param(
        [string]$BuildDirectory
    )

    $candidates = @()
    if (-not [string]::IsNullOrWhiteSpace($env:VCToolsRedistDir)) {
        $candidates += $env:VCToolsRedistDir
    }

    $cmakeCache = Join-Path $BuildDirectory 'CMakeCache.txt'
    if (Test-Path -LiteralPath $cmakeCache) {
        $generatorLine = Select-String -LiteralPath $cmakeCache -Pattern '^CMAKE_GENERATOR_INSTANCE:INTERNAL=(.+)$' | Select-Object -Last 1
        if ($null -ne $generatorLine -and $generatorLine.Matches.Count -gt 0) {
            $visualStudioRoot = $generatorLine.Matches[0].Groups[1].Value.Trim()
            $redistRoot = Join-Path $visualStudioRoot 'VC\Redist\MSVC'
            if (Test-Path -LiteralPath $redistRoot) {
                $versionDirectories = Get-ChildItem -LiteralPath $redistRoot -Directory -ErrorAction SilentlyContinue |
                    Sort-Object Name -Descending
                foreach ($versionDirectory in $versionDirectories) {
                    $runtimeDirectories = Get-ChildItem -LiteralPath (Join-Path $versionDirectory.FullName 'x64') -Directory -Filter 'Microsoft.VC*.CRT' -ErrorAction SilentlyContinue
                    foreach ($runtimeDirectory in $runtimeDirectories) {
                        $candidates += $runtimeDirectory.FullName
                    }
                }
            }
        }
    }

    $defaultRoots = @()
    foreach ($visualStudioYear in @('2022', '2019')) {
        foreach ($programFilesRoot in @(${env:ProgramFiles}, ${env:ProgramFiles(x86)})) {
            if (-not [string]::IsNullOrWhiteSpace($programFilesRoot)) {
                $defaultRoots += Join-Path $programFilesRoot "Microsoft Visual Studio\$visualStudioYear"
            }
        }
    }
    foreach ($defaultRoot in $defaultRoots) {
        if ([string]::IsNullOrWhiteSpace($defaultRoot) -or -not (Test-Path -LiteralPath $defaultRoot)) {
            continue
        }
        $editions = Get-ChildItem -LiteralPath $defaultRoot -Directory -ErrorAction SilentlyContinue
        foreach ($edition in $editions) {
            $redistRoot = Join-Path $edition.FullName 'VC\Redist\MSVC'
            if (-not (Test-Path -LiteralPath $redistRoot)) {
                continue
            }
            $versionDirectories = Get-ChildItem -LiteralPath $redistRoot -Directory -ErrorAction SilentlyContinue |
                Sort-Object Name -Descending
            foreach ($versionDirectory in $versionDirectories) {
                $runtimeDirectories = Get-ChildItem -LiteralPath (Join-Path $versionDirectory.FullName 'x64') -Directory -Filter 'Microsoft.VC*.CRT' -ErrorAction SilentlyContinue
                foreach ($runtimeDirectory in $runtimeDirectories) {
                    $candidates += $runtimeDirectory.FullName
                }
            }
        }
    }

    $runtimeFiles = @('msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll')
    foreach ($candidate in $candidates | Select-Object -Unique) {
        if ([string]::IsNullOrWhiteSpace($candidate) -or -not (Test-Path -LiteralPath $candidate)) {
            continue
        }
        $resolvedDirectory = $candidate
        if (Test-Path -LiteralPath (Join-Path $candidate 'x64') -PathType Container) {
            $resolvedDirectory = Join-Path $candidate 'x64'
        }
        $nestedRuntime = Get-ChildItem -LiteralPath $resolvedDirectory -Directory -Filter 'Microsoft.VC*.CRT' -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($null -ne $nestedRuntime) {
            $resolvedDirectory = $nestedRuntime.FullName
        }
        $hasEveryRuntimeFile = $true
        foreach ($runtimeFile in $runtimeFiles) {
            if (-not (Test-Path -LiteralPath (Join-Path $resolvedDirectory $runtimeFile) -PathType Leaf)) {
                $hasEveryRuntimeFile = $false
                break
            }
        }
        if ($hasEveryRuntimeFile) {
            return $resolvedDirectory
        }
    }
    return $null
}

function New-PortableZip {
    param(
        [string]$PackageDirectory,
        [string]$DestinationPath
    )

    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem

    $destinationParent = Split-Path -Parent $DestinationPath
    New-Item -ItemType Directory -Path $destinationParent -Force | Out-Null
    if (Test-Path -LiteralPath $DestinationPath) {
        Remove-Item -LiteralPath $DestinationPath -Force
    }

    $rootName = Split-Path -Leaf $PackageDirectory
    $packagePrefix = $PackageDirectory.TrimEnd('\') + '\'
    $fixedTimestamp = [DateTimeOffset]::Parse('1980-01-01T00:00:00Z')
    $archive = [System.IO.Compression.ZipFile]::Open($DestinationPath, [System.IO.Compression.ZipArchiveMode]::Create)
    try {
        $rootEntry = $archive.CreateEntry("$rootName/", [System.IO.Compression.CompressionLevel]::Optimal)
        $rootEntry.LastWriteTime = $fixedTimestamp

        $items = Get-ChildItem -LiteralPath $PackageDirectory -Recurse -Force | Sort-Object FullName
        foreach ($item in $items) {
            $relativePath = $item.FullName.Substring($packagePrefix.Length).Replace('\', '/')
            $entryName = "$rootName/$relativePath"
            if ($item.PSIsContainer) {
                $entryName += '/'
            }
            $entry = $archive.CreateEntry($entryName, [System.IO.Compression.CompressionLevel]::Optimal)
            $entry.LastWriteTime = $fixedTimestamp
            if (-not $item.PSIsContainer) {
                $input = [System.IO.File]::OpenRead($item.FullName)
                try {
                    $output = $entry.Open()
                    try {
                        $input.CopyTo($output)
                    }
                    finally {
                        $output.Dispose()
                    }
                }
                finally {
                    $input.Dispose()
                }
            }
        }
    }
    finally {
        $archive.Dispose()
    }
}

$flutterDirectory = Split-Path -Parent $Flutter
if (-not [string]::IsNullOrWhiteSpace($flutterDirectory) -and (Test-Path -LiteralPath $flutterDirectory)) {
    $env:PATH = "$flutterDirectory;$env:PATH"
}
$cargoDirectory = Join-Path $env:USERPROFILE '.cargo\bin'
if (Test-Path -LiteralPath $cargoDirectory) {
    $env:PATH = "$cargoDirectory;$env:PATH"
}

Push-Location $repoRoot
try {
    if (Test-Path -LiteralPath $PackageRoot) {
        Remove-Item -LiteralPath $PackageRoot -Recurse -Force
    }
    if (Test-Path -LiteralPath $ZipPath) {
        Remove-Item -LiteralPath $ZipPath -Force
    }
    $hashPath = "$ZipPath.sha256"
    if (Test-Path -LiteralPath $hashPath) {
        Remove-Item -LiteralPath $hashPath -Force
    }

    if (-not $SkipBuild) {
        Write-Host '==> Flutter dependencies'
        Invoke-ExternalCommand -FilePath $Flutter -CommandArguments @('pub', 'get') -Operation 'flutter pub get' -WorkingDirectory $repoRoot

        Write-Host "==> Flutter release build (version $version+$resolvedBuildNumber, build-name $numericBuildName)"
        Invoke-ExternalCommand -FilePath $Flutter -CommandArguments @(
            'build',
            'windows',
            '--release',
            "--build-name=$numericBuildName",
            "--build-number=$resolvedBuildNumber",
            "--dart-define=APP_VERSION=$version"
        ) -Operation 'flutter build windows --release' -WorkingDirectory $repoRoot
    }

    if (-not (Test-Path -LiteralPath $releaseDirectory)) {
        throw "Flutter Release output was not found at $releaseDirectory. Run without -SkipBuild first."
    }

    New-Item -ItemType Directory -Path $PackageRoot -Force | Out-Null
    Get-ChildItem -LiteralPath $releaseDirectory -Force | Copy-Item -Destination $PackageRoot -Recurse -Force

    Get-ChildItem -LiteralPath $PackageRoot -Recurse -Force -File |
        Where-Object {
            $_.Name -like '*.pdb' -or
            $_.Name -like '*.ilk' -or
            $_.Name -eq 'kernel_blob.bin'
        } |
        Remove-Item -Force

    $dataDirectory = Join-Path $PackageRoot 'data'
    if (Test-Path -LiteralPath $dataDirectory) {
        Get-ChildItem -LiteralPath $dataDirectory -Force -File |
            Where-Object {
                $_.Name -like 'asmr_sync.sqlite3*' -or
                $_.Name -eq 'update_preferences.json' -or
                $_.Name -eq 'ui_preferences.json'
            } |
            Remove-Item -Force
        $logsDirectory = Join-Path $dataDirectory 'logs'
        if (Test-Path -LiteralPath $logsDirectory) {
            Remove-Item -LiteralPath $logsDirectory -Recurse -Force
        }
    }

    $tempDirectory = Join-Path $PackageRoot 'temp'
    if (Test-Path -LiteralPath $tempDirectory) {
        Remove-Item -LiteralPath $tempDirectory -Recurse -Force
    }
    New-Item -ItemType Directory -Path $tempDirectory -Force | Out-Null

    $runtimeDirectory = Find-VcRuntimeDirectory -BuildDirectory (Join-Path $repoRoot 'build\windows\x64')
    $runtimeBundled = $false
    if ($null -ne $runtimeDirectory) {
        foreach ($runtimeFile in @('msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll')) {
            Copy-Item -LiteralPath (Join-Path $runtimeDirectory $runtimeFile) -Destination (Join-Path $PackageRoot $runtimeFile) -Force
        }
        $runtimeBundled = $true
        Write-Host "Bundled VC++ runtime from $runtimeDirectory"
    }
    else {
        Write-Warning 'VC++ redistributable DLLs were not found. README-PORTABLE.txt will require the Microsoft VC++ 2015-2022 x64 Redistributable.'
    }

    Copy-Item -LiteralPath $readmeTemplate -Destination (Join-Path $PackageRoot 'README-PORTABLE.txt') -Force
    Copy-Item -LiteralPath $noticesTemplate -Destination (Join-Path $PackageRoot 'THIRD_PARTY_NOTICES.txt') -Force

    $requiredFiles = @(
        'asmr_sync.exe',
        'flutter_windows.dll',
        'asmr_sync_core.dll',
        'cnativeapi.dll',
        'flutter_local_notifications_windows.dll',
        'data\app.so',
        'data\icudtl.dat',
        'data\flutter_assets\AssetManifest.bin',
        'data\flutter_assets\assets\app_icon.ico',
        'data\flutter_assets\assets\tray_icon.png',
        'README-PORTABLE.txt',
        'THIRD_PARTY_NOTICES.txt'
    )
    foreach ($requiredFile in $requiredFiles) {
        if (-not (Test-Path -LiteralPath (Join-Path $PackageRoot $requiredFile) -PathType Leaf)) {
            throw "Required portable file is missing: $requiredFile"
        }
    }
    if ($runtimeBundled) {
        foreach ($runtimeFile in @('msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll')) {
            if (-not (Test-Path -LiteralPath (Join-Path $PackageRoot $runtimeFile) -PathType Leaf)) {
                throw "Expected bundled VC++ runtime file is missing: $runtimeFile"
            }
        }
    }

    if ((Get-ChildItem -LiteralPath $tempDirectory -Force | Measure-Object).Count -ne 0) {
        throw 'The portable temp directory must be empty.'
    }
    $forbiddenFiles = Get-ChildItem -LiteralPath $PackageRoot -Recurse -Force -File |
        Where-Object {
            $_.Name -like '*.pdb' -or
            $_.Name -like 'asmr_sync.sqlite3*' -or
            $_.Name -eq 'update_preferences.json' -or
            $_.Name -eq 'ui_preferences.json' -or
            $_.Name -like '*.part' -or
            $_.Name -eq 'kernel_blob.bin'
        }
    if ($forbiddenFiles) {
        throw "Forbidden development or user-state files were found in the package: $($forbiddenFiles.FullName -join ', ')"
    }

    $buildInfoPath = Join-Path $PackageRoot 'BUILD-INFO.txt'
    $runtimeStatus = if ($runtimeBundled) { 'bundled' } else { 'not bundled; install Microsoft VC++ 2015-2022 x64 Redistributable' }
    $buildInfo = @(
        'ASMR Sync portable Windows package',
        "Version: $version+$resolvedBuildNumber",
        "Executable: asmr_sync.exe",
        "VC++ runtime: $runtimeStatus",
        'Runtime assets: data/flutter_assets',
        'Initial user data: none',
        'Initial staging: empty temp/'
    ) -join "`r`n"
    [System.IO.File]::WriteAllText($buildInfoPath, $buildInfo + "`r`n", [System.Text.UTF8Encoding]::new($false))

    New-PortableZip -PackageDirectory $PackageRoot -DestinationPath $ZipPath
    $hash = (Get-FileHash -LiteralPath $ZipPath -Algorithm SHA256).Hash.ToLowerInvariant()
    $hashFileName = Split-Path -Leaf $ZipPath
    [System.IO.File]::WriteAllText("$ZipPath.sha256", "$hash  $hashFileName`r`n", [System.Text.UTF8Encoding]::new($false))

    Write-Host '==> Portable package created'
    Write-Host "Package directory: $PackageRoot"
    Write-Host "ZIP: $ZipPath"
    Write-Host "SHA-256: $hash"
    Write-Host "SHA-256 file: $ZipPath.sha256"
}
finally {
    Pop-Location
}

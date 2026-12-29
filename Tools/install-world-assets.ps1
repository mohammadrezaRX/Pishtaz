$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$workspace = $env:GITHUB_WORKSPACE
if ([string]::IsNullOrWhiteSpace($workspace)) { throw 'GITHUB_WORKSPACE is not set.' }

$textureRoot = Join-Path $workspace 'Assets/Imported/Textures'
$modelRoot = Join-Path $workspace 'Assets/Imported/Models/PolyHaven'
New-Item -ItemType Directory -Force -Path $textureRoot, $modelRoot | Out-Null

function Get-FileNameFromUrl([string]$Url) {
    $clean = $Url.Split('?')[0]
    return [System.IO.Path]::GetFileName(([uri]$clean).AbsolutePath)
}

function Save-VerifiedDownload($Entry, [string]$Destination) {
    if ($null -eq $Entry -or [string]::IsNullOrWhiteSpace([string]$Entry.url)) {
        throw "A model file entry has no URL: $Destination"
    }
    $parent = Split-Path -Parent $Destination
    New-Item -ItemType Directory -Force -Path $parent | Out-Null
    Invoke-WebRequest -Uri ([string]$Entry.url) -OutFile $Destination -Headers @{ 'User-Agent' = 'PISHTAZ-GameAssetImporter/1.0 (Godot 4.8 game project)' }
    if (-not (Test-Path -LiteralPath $Destination) -or (Get-Item -LiteralPath $Destination).Length -lt 256) {
        throw "Downloaded file is missing or unexpectedly small: $Destination"
    }
    if (-not [string]::IsNullOrWhiteSpace([string]$Entry.md5)) {
        $actual = (Get-FileHash -LiteralPath $Destination -Algorithm MD5).Hash.ToLowerInvariant()
        if ($actual -ne ([string]$Entry.md5).ToLowerInvariant()) { throw "MD5 validation failed for $Destination" }
    }
}

$texturePacks = @(
    @{ Id = 'Ground109'; File = 'Ground109_1K-JPG.zip' },
    @{ Id = 'Ground106'; File = 'Ground106_1K-JPG.zip' },
    @{ Id = 'Rock058'; File = 'Rock058_1K-JPG.zip' },
    @{ Id = 'Grass003'; File = 'Grass003_1K-JPG.zip' }
)
foreach ($pack in $texturePacks) {
    $zip = Join-Path $env:RUNNER_TEMP $pack.File
    $expanded = Join-Path $env:RUNNER_TEMP ($pack.Id + '-expanded')
    $url = 'https://ambientcg.com/get?file=' + [uri]::EscapeDataString($pack.File)
    Invoke-WebRequest -Uri $url -OutFile $zip
    if (-not (Test-Path -LiteralPath $zip) -or (Get-Item -LiteralPath $zip).Length -lt 100000) {
        throw "ambientCG archive for $($pack.Id) is missing or unexpectedly small."
    }
    $signature = [System.IO.File]::ReadAllBytes($zip)
    if ($signature.Length -lt 4 -or [System.Text.Encoding]::ASCII.GetString($signature, 0, 2) -ne 'PK') {
        throw "ambientCG response for $($pack.Id) is not a ZIP archive."
    }
    if (Test-Path -LiteralPath $expanded) { Remove-Item -LiteralPath $expanded -Recurse -Force }
    Expand-Archive -LiteralPath $zip -DestinationPath $expanded -Force
    $maps = @(Get-ChildItem -LiteralPath $expanded -Recurse -File | Where-Object { $_.Extension -in @('.jpg', '.jpeg') })
    if ($maps.Count -eq 0) { throw "No JPG maps were found in $($pack.Id)." }
    $destination = Join-Path $textureRoot $pack.Id
    New-Item -ItemType Directory -Force -Path $destination | Out-Null
    foreach ($map in $maps) { Copy-Item -LiteralPath $map.FullName -Destination $destination -Force }
    Write-Host "Installed $($maps.Count) maps for ambientCG $($pack.Id)."
}

function Find-GltfEntry($Node) {
    if ($null -eq $Node) { return $null }
    if ($Node -is [System.Collections.IDictionary]) {
        if ($Node.Contains('url') -and ([string]$Node.url -match '\.(gltf|glb)(\?|$)')) { return $Node }
        foreach ($key in $Node.Keys) {
            $found = Find-GltfEntry $Node[$key]
            if ($null -ne $found) { return $found }
        }
        return $null
    }
    if ($Node -is [pscustomobject]) {
        if (($Node.PSObject.Properties.Name -contains 'url') -and ([string]$Node.url -match '\.(gltf|glb)(\?|$)')) { return $Node }
        foreach ($property in $Node.PSObject.Properties) {
            $found = Find-GltfEntry $property.Value
            if ($null -ne $found) { return $found }
        }
    }
    return $null
}

$modelIds = @(
    'shrub_03',
    'weed_plant_02',
    'quiver_tree_01',
    'pachira_aquatica_01',
    'jacaranda_tree',
    'moss_01',
    'rock_moss_set_01',
    'boulder_01',
    'modular_urban_apartments_facade',
    'modular_factory_facade',
    'modular_fire_escape',
    'modular_chainlink_fence'
)
$apiHeaders = @{ 'User-Agent' = 'PISHTAZ-GameAssetImporter/1.0 (Godot 4.8 game project)' }

foreach ($assetId in $modelIds) {
    Write-Host "Resolving Poly Haven model: $assetId"
    $files = Invoke-RestMethod -Uri "https://api.polyhaven.com/files/$assetId" -Headers $apiHeaders
    $gltfGroup = $files.gltf
    if ($null -eq $gltfGroup) { throw "Poly Haven has no glTF download group for $assetId." }
    $resolution = $gltfGroup.'1k'
    if ($null -eq $resolution) { $resolution = $gltfGroup.'2k' }
    if ($null -eq $resolution) { $resolution = $gltfGroup }
    $mainEntry = $null
    if (($resolution -is [pscustomobject]) -and ($resolution.PSObject.Properties.Name -contains 'gltf')) {
        $mainEntry = $resolution.gltf
    }
    if ($null -eq $mainEntry) { $mainEntry = Find-GltfEntry $resolution }
    if ($null -eq $mainEntry) { throw "Could not locate a glTF/GLB file for Poly Haven asset $assetId." }

    $destination = Join-Path $modelRoot $assetId
    New-Item -ItemType Directory -Force -Path $destination | Out-Null
    $mainName = Get-FileNameFromUrl ([string]$mainEntry.url)
    Save-VerifiedDownload $mainEntry (Join-Path $destination $mainName)

    # Poly Haven places external glTF dependencies (binary buffers and texture images)
    # inside the main file entry's include map, not beside the resolution group.
    if (($mainEntry -is [pscustomobject]) -and ($mainEntry.PSObject.Properties.Name -contains 'include')) {
        foreach ($dependency in $mainEntry.include.PSObject.Properties) {
            $relative = $dependency.Name.Replace('/', [System.IO.Path]::DirectorySeparatorChar)
            if ([System.IO.Path]::IsPathRooted($relative) -or $relative.StartsWith('..')) {
                throw "Unsafe external dependency path for $assetId."
            }
            Save-VerifiedDownload $dependency.Value (Join-Path $destination $relative)
        }
    }
    else {
        throw "Poly Haven returned no dependency manifest for glTF model $assetId."
    }
    @"
Asset: $assetId
Source: https://polyhaven.com/a/$assetId
License: CC0 1.0 Universal
Format: glTF/GLB, 1K delivery where available
"@ | Set-Content -LiteralPath (Join-Path $destination 'SOURCE.txt') -Encoding UTF8
    Write-Host "Installed Poly Haven model $assetId."
}

@'
WORLD ENVIRONMENT ASSETS

All downloaded assets in this collection are CC0 1.0 Universal.

ambientCG 1K JPG PBR texture sets:
- Ground 109 (dirt, dry mud, pebbles, soil): https://ambientcg.com/view?id=Ground109
- Ground 106 (earth, leaves, mud, forest ground): https://ambientcg.com/view?id=Ground106
- Rock 058 (rock/cliff surface): https://ambientcg.com/view?id=Rock058
- Grass 003 (vegetated ground): https://ambientcg.com/view?id=Grass003

Poly Haven glTF models:
- Shrub 03: https://polyhaven.com/a/shrub_03
- Weed Plant 02: https://polyhaven.com/a/weed_plant_02
- Quiver Tree 01: https://polyhaven.com/a/quiver_tree_01
- Modular Urban Apartments Facade: https://polyhaven.com/a/modular_urban_apartments_facade
- Modular Factory Facade: https://polyhaven.com/a/modular_factory_facade
- Modular Fire Escape: https://polyhaven.com/a/modular_fire_escape
- Modular Chainlink Fence: https://polyhaven.com/a/modular_chainlink_fence

Poly Haven's public files API is used to retrieve glTF files and their required dependencies.
The initial selection prioritizes lower-complexity greenery and 1K texture maps for mobile.
Large source textures/models are held in Git LFS. Scene placement, terrain collision and
Android performance are validated as separate steps.
'@ | Set-Content -LiteralPath (Join-Path $workspace 'ASSET_SOURCES_WORLD.md') -Encoding UTF8

Write-Host 'WORLD_ASSET_IMPORT_COMPLETE'

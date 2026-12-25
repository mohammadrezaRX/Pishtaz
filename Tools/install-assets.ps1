$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$root = Join-Path $env:GITHUB_WORKSPACE 'Assets/Imported'
$modelsRoot = Join-Path $root 'Models'
$texturesRoot = Join-Path $root 'Textures'
New-Item -ItemType Directory -Force -Path $modelsRoot, $texturesRoot | Out-Null

# These are the same CC0 model sources/catalogue used by WorldEngine's Pishtaz branch.
$models = @(
    @{ Path = 'Vehicles/race-car-red.glb'; Url = 'https://3d.verdagris.com/assets/race-car-red/model.glb'; Source = 'Kenney Racing Kit - Race Car Red' },
    @{ Path = 'Environment/tree-large.glb'; Url = 'https://3d.verdagris.com/assets/tree-large-racing-kit/model.glb'; Source = 'Kenney Racing Kit - Tree Large' },
    @{ Path = 'Environment/light-post-modern.glb'; Url = 'https://3d.verdagris.com/assets/light-post-modern/model.glb'; Source = 'Kenney Racing Kit - Light Post Modern' },
    @{ Path = 'Environment/billboard-low.glb'; Url = 'https://3d.verdagris.com/assets/billboard-low/model.glb'; Source = 'Kenney Racing Kit - Billboard Low' },
    @{ Path = 'Environment/grand-stand.glb'; Url = 'https://3d.verdagris.com/assets/grand-stand/model.glb'; Source = 'Kenney Racing Kit - Grand Stand' },
    @{ Path = 'Environment/pits-garage.glb'; Url = 'https://3d.verdagris.com/assets/pits-garage/model.glb'; Source = 'Kenney Racing Kit - Pits Garage' },
    @{ Path = 'Environment/banner-tower-green.glb'; Url = 'https://3d.verdagris.com/assets/banner-tower-green/model.glb'; Source = 'Kenney Racing Kit - Banner Tower Green' },
    @{ Path = 'Environment/banner-tower-red.glb'; Url = 'https://3d.verdagris.com/assets/banner-tower-red/model.glb'; Source = 'Kenney Racing Kit - Banner Tower Red' },
    @{ Path = 'Environment/barrier-wall.glb'; Url = 'https://3d.verdagris.com/assets/barrier-wall/model.glb'; Source = 'Kenney Racing Kit - Barrier Wall' },
    @{ Path = 'Environment/fence-straight.glb'; Url = 'https://3d.verdagris.com/assets/fence-straight/model.glb'; Source = 'Kenney Racing Kit - Fence Straight' },
    @{ Path = 'Environment/grand-stand-awning.glb'; Url = 'https://3d.verdagris.com/assets/grand-stand-awning/model.glb'; Source = 'Kenney Racing Kit - Grand Stand Awning' },
    @{ Path = 'Environment/grand-stand-covered.glb'; Url = 'https://3d.verdagris.com/assets/grand-stand-covered/model.glb'; Source = 'Kenney Racing Kit - Grand Stand Covered' },
    @{ Path = 'Environment/pits-office-roof.glb'; Url = 'https://3d.verdagris.com/assets/pits-office-roof/model.glb'; Source = 'Kenney Racing Kit - Pits Office Roof' },
    @{ Path = 'Environment/tent-long.glb'; Url = 'https://3d.verdagris.com/assets/tent-long/model.glb'; Source = 'Kenney Racing Kit - Tent Long' },
    @{ Path = 'Environment/tent.glb'; Url = 'https://3d.verdagris.com/assets/tent-racing-kit/model.glb'; Source = 'Kenney Racing Kit - Tent' },
    @{ Path = 'Environment/tree-pine.glb'; Url = 'https://3d.verdagris.com/assets/tree-pine/model.glb'; Source = 'Kenney Toy Car Kit - Tree Pine' },
    @{ Path = 'Environment/tree-small.glb'; Url = 'https://3d.verdagris.com/assets/tree-small-racing-kit/model.glb'; Source = 'Kenney Racing Kit - Tree Small' },
    @{ Path = 'Vehicles/GenericCC0/white-sedan.glb'; Url = 'https://cdn.mint.gg/owned-artifacts/56957640d078894edc7f75d9aa624ad19cdc2917ba0b2634a60c157ec0c35884'; Source = 'Mint - White Car (CC0 1.0)' },
    @{ Path = 'Vehicles/GenericCC0/beige-sedan.glb'; Url = 'https://cdn.mint.gg/owned-artifacts/87f2d52aeb9a6faae090e6f7262484f90f7bb3572e90dfbfe8fb4d60b31fd77d'; Source = 'Mint - Beige Sedan Car (CC0 1.0)' },
    @{ Path = 'Vehicles/GenericCC0/gray-station-wagon.glb'; Url = 'https://cdn.mint.gg/owned-artifacts/a59d09a355b4f8795de2553823af69845332dc06c9949f6e5d52093811ecf702'; Source = 'Mint - Gray Station Wagon (CC0 1.0)' },
    @{ Path = 'Vehicles/GenericCC0/red-sedan.glb'; Url = 'https://cdn.mint.gg/owned-artifacts/b3129206b0b55c25897905177871f56214f4cbbfef4bfd059ea48ee2820ef6ce'; Source = 'Mint - Red Sedan Car (CC0 1.0)' },
    @{ Path = 'Vehicles/GenericCC0/yellow-sedan.glb'; Url = 'https://cdn.mint.gg/owned-artifacts/90463f87d15abc1a8e7ff3ea481628ffe7874cf767db20fead9026de8da26ee3'; Source = 'Mint - Yellow Sedan Car (CC0 1.0)' },
    @{ Path = 'Vehicles/GenericCC0/orange-sedan.glb'; Url = 'https://cdn.mint.gg/owned-artifacts/d210d7d4b9da95c10ca6a9920d4c39f07fec19948acdf397dbb04a48fb282532'; Source = 'Mint - Orange Sedan Car (CC0 1.0)' }
)

foreach ($model in $models) {
    $destination = Join-Path $modelsRoot $model.Path
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $destination) | Out-Null
    Invoke-WebRequest -Uri $model.Url -OutFile $destination -Headers @{ 'User-Agent' = 'Pishtaz-Asset-Installer/1.0' }

    $bytes = [System.IO.File]::ReadAllBytes($destination)
    if ($bytes.Length -lt 24 -or [System.Text.Encoding]::ASCII.GetString($bytes, 0, 4) -ne 'glTF') {
        throw "Downloaded file is not a GLB: $($model.Path)"
    }
    $version = [BitConverter]::ToUInt32($bytes, 4)
    $declaredLength = [BitConverter]::ToUInt32($bytes, 8)
    $jsonLength = [BitConverter]::ToUInt32($bytes, 12)
    $jsonType = [BitConverter]::ToUInt32($bytes, 16)
    if ($version -ne 2 -or $declaredLength -ne $bytes.Length -or $jsonType -ne 0x4E4F534A -or
        $jsonLength -lt 2 -or 20 + $jsonLength -gt $bytes.Length) {
        throw "Invalid GLB 2.0 header: $($model.Path)"
    }
    $jsonText = [System.Text.Encoding]::UTF8.GetString($bytes, 20, $jsonLength).TrimEnd([char]0, [char]32)
    $document = $jsonText | ConvertFrom-Json
    if ($document.asset.version -ne '2.0' -or $null -eq $document.meshes -or $document.meshes.Count -lt 1) {
        throw "GLB has no valid mesh: $($model.Path)"
    }
    Write-Host "Validated $($model.Path) ($($bytes.Length) bytes) — $($model.Source)"
}

# Compact 1K PBR packs used by the original Pishtaz asset pipeline.
$packs = @(
    @{ Id = 'Asphalt033'; Url = 'https://ambientcg.com/get?file=Asphalt033_1K-JPG.zip' },
    @{ Id = 'RoadLines033A'; Url = 'https://ambientcg.com/get?file=RoadLines033A_1K-JPG.zip' },
    @{ Id = 'Grass001'; Url = 'https://ambientcg.com/get?file=Grass001_1K-JPG.zip' },
    @{ Id = 'Plaster001'; Url = 'https://ambientcg.com/get?file=Plaster001_1K-JPG.zip' },
    @{ Id = 'Concrete034'; Url = 'https://ambientcg.com/get?file=Concrete034_1K-JPG.zip' },
    @{ Id = 'PaintedMetal004'; Url = 'https://ambientcg.com/get?file=PaintedMetal004_1K-JPG.zip' }
)

foreach ($pack in $packs) {
    $zip = Join-Path $env:RUNNER_TEMP ($pack.Id + '.zip')
    $expanded = Join-Path $env:RUNNER_TEMP ($pack.Id + '-expanded')
    if (Test-Path $expanded) { Remove-Item $expanded -Recurse -Force }
    Invoke-WebRequest -Uri $pack.Url -OutFile $zip
    if (-not (Test-Path $zip) -or (Get-Item $zip).Length -lt 10000) {
        throw "The ambientCG archive for $($pack.Id) is missing or unexpectedly small."
    }
    $signature = [System.IO.File]::ReadAllBytes($zip)
    if ($signature.Length -lt 4 -or [System.Text.Encoding]::ASCII.GetString($signature, 0, 2) -ne 'PK') {
        throw "The ambientCG response for $($pack.Id) is not a ZIP archive."
    }
    Expand-Archive -LiteralPath $zip -DestinationPath $expanded -Force
    $maps = @(Get-ChildItem -LiteralPath $expanded -Recurse -File | Where-Object { $_.Extension -in @('.jpg', '.jpeg') })
    if ($maps.Count -eq 0) { throw "No JPG maps were found in $($pack.Id)." }
    $destination = Join-Path $texturesRoot $pack.Id
    New-Item -ItemType Directory -Force -Path $destination | Out-Null
    foreach ($map in $maps) { Copy-Item -LiteralPath $map.FullName -Destination $destination -Force }
    Write-Host "Installed $($maps.Count) PBR maps for $($pack.Id)."
}

@'
MODEL SOURCES
Kenney Racing Kit models: CC0 1.0.
Source: https://kenney.nl/assets/racing-kit
Catalogue: https://3d.verdagris.com/
Includes race-car-red and the racing environment props in Models/Environment.

Generic vehicle alternatives are original Mint models dedicated under CC0 1.0.
They are generic vehicle designs, not accurate reproductions of Peugeot, IKCO, or Saipa production cars.
Source pages:
- https://mint.gg/free-3d-models/white-car
- https://mint.gg/free-3d-models/beige-sedan-car
- https://mint.gg/free-3d-models/gray-station-wagon
- https://mint.gg/free-3d-models/red-sedan-car
- https://mint.gg/free-3d-models/yellow-sedan-car
- https://mint.gg/free-3d-models/orange-sedan-car
License: CC0 1.0 Universal.

PBR TEXTURES
All texture packs below are ambientCG, CC0 1.0 Universal, 1K JPG:
- Asphalt 033: https://ambientcg.com/view?id=Asphalt033
- Road Lines 033 A: https://ambientcg.com/view?id=RoadLines033A
- Grass 001: https://ambientcg.com/view?id=Grass001
- Plaster 001: https://ambientcg.com/view?id=Plaster001
- Concrete 034: https://ambientcg.com/view?id=Concrete034
- Painted Metal 004: https://ambientcg.com/view?id=PaintedMetal004
'@ | Set-Content -LiteralPath (Join-Path $root 'LICENSES.txt') -Encoding UTF8

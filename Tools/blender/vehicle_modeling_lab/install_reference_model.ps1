$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
$referenceRoot = Join-Path $repoRoot 'Workspace/VehicleModeling/Reference'
New-Item -ItemType Directory -Force -Path $referenceRoot | Out-Null

$modelName = 'four-door-saloon-car-silver-with-interior.glb'
$modelPath = Join-Path $referenceRoot $modelName
$downloadUrl = 'https://www.innerscene.com/api/library/four-door-saloon-car-silver-with-interior-0ee4e4ad/download'
$sourcePage = 'https://www.innerscene.com/tools/library/3d-parts/four-door-saloon-car-silver-with-interior-0ee4e4ad'

Write-Host 'Downloading the CC0 Innerscene saloon reference...'
Invoke-WebRequest -Uri $downloadUrl -OutFile $modelPath -Headers @{
    'User-Agent' = 'Pishtaz-Vehicle-Modeling-Lab/1.0'
}

$bytes = [System.IO.File]::ReadAllBytes($modelPath)
if ($bytes.Length -lt 1024) {
    throw "Downloaded GLB is unexpectedly small ($($bytes.Length) bytes)."
}
if ([System.Text.Encoding]::ASCII.GetString($bytes, 0, 4) -ne 'glTF') {
    throw 'The downloaded file does not have the GLB magic header.'
}

$version = [BitConverter]::ToUInt32($bytes, 4)
$declaredLength = [BitConverter]::ToUInt32($bytes, 8)
$jsonLength = [BitConverter]::ToUInt32($bytes, 12)
$jsonType = [BitConverter]::ToUInt32($bytes, 16)

if ($version -ne 2 -or $declaredLength -ne $bytes.Length -or
    $jsonType -ne 0x4E4F534A -or $jsonLength -lt 2 -or
    20 + $jsonLength -gt $bytes.Length) {
    throw 'Invalid GLB 2.0 header or JSON chunk.'
}

$jsonText = [System.Text.Encoding]::UTF8.GetString($bytes, 20, [int]$jsonLength).TrimEnd([char]0, [char]32)
$document = $jsonText | ConvertFrom-Json
if ($document.asset.version -ne '2.0' -or
    $null -eq $document.meshes -or $document.meshes.Count -lt 1) {
    throw 'The GLB does not contain a valid glTF 2.0 mesh scene.'
}

$hash = (Get-FileHash -LiteralPath $modelPath -Algorithm SHA256).Hash.ToLowerInvariant()
$manifest = [ordered]@{
    name = 'Four-door saloon car, silver, with interior'
    filename = $modelName
    source_page = $sourcePage
    source_download = $downloadUrl
    publisher = 'Innerscene'
    license = 'CC0 1.0 Universal (public-domain dedication; source page declaration)'
    intended_use = 'Reference-only asset in the isolated Pishtaz vehicle modeling workspace'
    format = 'GLB 2.0'
    dimensions_mm = [ordered]@{ width = 2130; depth = 4727; height = 1460 }
    file_size_bytes = $bytes.Length
    sha256 = $hash
    mesh_count = $document.meshes.Count
    downloaded_utc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
}
$manifestPath = Join-Path $referenceRoot 'reference_manifest.json'
$manifest | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $manifestPath -Encoding UTF8

Write-Host "Validated $modelName"
Write-Host "Bytes: $($bytes.Length)"
Write-Host "Meshes: $($document.meshes.Count)"
Write-Host "SHA256: $hash"

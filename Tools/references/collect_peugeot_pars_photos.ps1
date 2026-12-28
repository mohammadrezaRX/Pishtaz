$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$repoRoot = (Resolve-Path (Join-Path (Join-Path $PSScriptRoot "..") "..")).Path
$configPath = Join-Path $PSScriptRoot "peugeot_pars_photo_candidates.json"
$config = Get-Content -LiteralPath $configPath -Raw -Encoding UTF8 | ConvertFrom-Json

$referenceRoot = Join-Path $repoRoot "Workspace/VehicleModeling/Reference"
$archivePath = Join-Path $referenceRoot "PeugeotPars_Photo_Reference_Archive.zip"
$readmePath = Join-Path $referenceRoot "PeugeotPars_Photo_Reference_README.md"
$manifestPath = Join-Path $referenceRoot "PeugeotPars_Photo_Reference_Manifest.json"
$workRoot = Join-Path $env:RUNNER_TEMP "PishtazPeugeotParsPhotoPack"
$packageRoot = Join-Path $workRoot "PeugeotPars_Reference_Photos"

if (Test-Path $workRoot) { Remove-Item -LiteralPath $workRoot -Recurse -Force }
New-Item -ItemType Directory -Path $packageRoot -Force | Out-Null
New-Item -ItemType Directory -Path $referenceRoot -Force | Out-Null

$headers = @{
    "User-Agent" = "PishtazVehicleModelingLab/1.0 (licensed image reference collection)"
    "Accept" = "application/json"
}

function Get-PageValues($response) {
    if ($null -eq $response.query -or $null -eq $response.query.pages) { return @() }
    return @($response.query.pages.PSObject.Properties | ForEach-Object { $_.Value })
}

function Normalize-PageTitle([string]$value) {
    if ([string]::IsNullOrWhiteSpace($value)) { return "" }
    $normalized = $value.Replace("_", " ").Trim()
    $normalized = [regex]::Replace($normalized, "\s+", " ")
    return $normalized.ToLowerInvariant()
}

function Get-TextValue($metadata, [string]$key) {
    if ($null -eq $metadata) { return "" }
    $property = $metadata.PSObject.Properties[$key]
    if ($null -eq $property -or $null -eq $property.Value) { return "" }
    $value = [string]$property.Value.value
    $value = [regex]::Replace($value, "<[^>]+>", " ")
    $value = [System.Net.WebUtility]::HtmlDecode($value)
    return ($value -replace "\s+", " ").Trim()
}

function Test-RedistributableLicense([string]$license) {
    if ([string]::IsNullOrWhiteSpace($license)) { return $false }
    if ($license -match "(?i)Non.?Commercial|CC BY-NC") { return $false }
    return ($license -match "(?i)\bCC0\b|Creative Commons.*Zero|Public domain|GNU Free Documentation|GFDL|Free Art License|\bFAL\b|\bCC BY(?:-SA|-ND)?\b|Creative Commons Attribution")
}

function Get-WikimediaPages([string]$url) {
    Write-Host "Querying Wikimedia Commons..."
    $response = Invoke-RestMethod -Uri $url -Headers $headers -Method Get -TimeoutSec 90
    return (Get-PageValues $response)
}

$categoryEncoded = [Uri]::EscapeDataString([string]$config.category)
$categoryUrl = "https://commons.wikimedia.org/w/api.php?action=query&generator=categorymembers&gcmtitle=$categoryEncoded&gcmtype=file&gcmlimit=500&prop=imageinfo&iiprop=url%7Csize%7Cextmetadata&iiurlwidth=2560&format=json"
$pages = @{}
$categoryPages = @(Get-WikimediaPages $categoryUrl)
Write-Host ("Wikimedia Commons category returned {0} file pages." -f $categoryPages.Count)
foreach ($page in $categoryPages) {
    if ($null -ne $page.title) {
        $key = Normalize-PageTitle ([string]$page.title)
        $pages[$key] = $page
    }
}

$extraTitles = @($config.candidates | Where-Object { $_.group -eq "Peugeot 405 platform reference only" } | ForEach-Object { $_.title })
if ($extraTitles.Count -gt 0) {
    $titlesEncoded = [Uri]::EscapeDataString(($extraTitles -join "|"))
    $extraUrl = "https://commons.wikimedia.org/w/api.php?action=query&titles=$titlesEncoded&prop=imageinfo&iiprop=url%7Csize%7Cextmetadata&iiurlwidth=2560&format=json"
    foreach ($page in (Get-WikimediaPages $extraUrl)) {
        if ($null -ne $page.title) {
            $key = Normalize-PageTitle ([string]$page.title)
            $pages[$key] = $page
        }
    }
}
Write-Host ("Indexed {0} normalized Commons titles." -f $pages.Count)

$downloaded = [System.Collections.Generic.List[object]]::new()
$skipped = [System.Collections.Generic.List[object]]::new()
$counter = 0

foreach ($candidate in $config.candidates) {
    $title = [string]$candidate.title
    $titleKey = Normalize-PageTitle $title
    if (-not $pages.ContainsKey($titleKey)) {
        $skipped.Add([pscustomobject]@{ title=$title; reason="Not found in Wikimedia Commons response" })
        continue
    }

    $page = $pages[$titleKey]
    if ($null -eq $page.imageinfo -or $page.imageinfo.Count -lt 1) {
        $skipped.Add([pscustomobject]@{ title=$title; reason="No image file available" })
        continue
    }

    $image = $page.imageinfo[0]
    $meta = $image.extmetadata
    $license = Get-TextValue $meta "LicenseShortName"
    $licenseUrl = Get-TextValue $meta "LicenseUrl"
    if (-not (Test-RedistributableLicense $license)) {
        $skipped.Add([pscustomobject]@{ title=$title; reason=("No accepted free redistribution license: " + $license) })
        continue
    }
    $downloadUrl = [string]$image.thumburl
    if ([string]::IsNullOrWhiteSpace($downloadUrl)) {
        $skipped.Add([pscustomobject]@{ title=$title; reason="Commons did not provide a 2560px thumbnail URL" })
        continue
    }

    $bucket = [string]$candidate.bucket
    $bucketPath = Join-Path $packageRoot $bucket
    New-Item -ItemType Directory -Path $bucketPath -Force | Out-Null

    $originalName = [string]$title.Substring(5)
    $extension = [IO.Path]::GetExtension($originalName)
    if ([string]::IsNullOrWhiteSpace($extension)) { $extension = ".jpg" }
    $stem = [IO.Path]::GetFileNameWithoutExtension($originalName)
    $safeStem = $stem -replace '[<>:"/\\|?*]', '_'
    $safeStem = $safeStem.Trim().TrimEnd(".")
    $counter++
    $fileName = ("{0:D2}_{1}{2}" -f $counter, $safeStem, $extension.ToLowerInvariant())
    $destination = Join-Path $bucketPath $fileName

    # Wikimedia's thumbnail CDN is separate from the upload host. Prefer it,
    # then fall back to the API-provided URL and original file URL.
    $downloadCandidates = [System.Collections.Generic.List[string]]::new()
    if ($downloadUrl.StartsWith("https://upload.wikimedia.org/")) {
        $downloadCandidates.Add($downloadUrl.Replace("https://upload.wikimedia.org/", "https://thumb.wikimedia.org/"))
    }
    $downloadCandidates.Add($downloadUrl)
    $originalUrl = [string]$image.url
    if (-not [string]::IsNullOrWhiteSpace($originalUrl) -and -not $downloadCandidates.Contains($originalUrl)) {
        $downloadCandidates.Add($originalUrl)
    }

    $downloadSucceeded = $false
    $downloadError = ""
    foreach ($candidateUrl in $downloadCandidates) {
        for ($attempt = 1; $attempt -le 2; $attempt++) {
            try {
                Invoke-WebRequest -Uri $candidateUrl -OutFile $destination -Headers $headers -Method Get -TimeoutSec 90
                $file = Get-Item -LiteralPath $destination
                if ($file.Length -lt 1000) { throw "Downloaded file is unexpectedly small ($($file.Length) bytes)." }
                $signature = [IO.File]::ReadAllBytes($destination)
                $isJpeg = $signature.Length -ge 3 -and $signature[0] -eq 0xFF -and $signature[1] -eq 0xD8 -and $signature[2] -eq 0xFF
                $isPng = $signature.Length -ge 8 -and $signature[0] -eq 0x89 -and $signature[1] -eq 0x50 -and $signature[2] -eq 0x4E -and $signature[3] -eq 0x47
                $isWebp = $signature.Length -ge 12 -and [Text.Encoding]::ASCII.GetString($signature,0,4) -eq "RIFF" -and [Text.Encoding]::ASCII.GetString($signature,8,4) -eq "WEBP"
                if (-not ($isJpeg -or $isPng -or $isWebp)) { throw "Response is not a recognized JPEG, PNG or WebP image." }
                $downloadSucceeded = $true
                break
            }
            catch {
                $downloadError = $_.Exception.Message
                if (Test-Path $destination) { Remove-Item -LiteralPath $destination -Force }
                if ($downloadError -match "429|Too many requests" -and $attempt -eq 1) {
                    Write-Warning ("CDN throttled {0}; brief retry on the same host." -f $title)
                    Start-Sleep -Seconds 5
                } else {
                    break
                }
            }
        }
        if ($downloadSucceeded) { break }
    }
    if (-not $downloadSucceeded) {
        $skipped.Add([pscustomobject]@{ title=$title; reason=("All Wikimedia image hosts failed: " + $downloadError) })
        continue
    }
    Start-Sleep -Milliseconds 750

    $artist = Get-TextValue $meta "Artist"
    $credit = Get-TextValue $meta "Credit"
    $description = Get-TextValue $meta "ImageDescription"
    $sourcePage = "https://commons.wikimedia.org/wiki/" + ([string]$title -replace " ", "_")
    $record = [pscustomobject]@{
        title = $title
        filename = ($bucket + "/" + $fileName)
        group = [string]$candidate.group
        bucket = $bucket
        width = [int]$image.width
        height = [int]$image.height
        bytes = [long]$file.Length
        author = $artist
        credit = $credit
        description = $description
        license = $license
        license_url = $licenseUrl
        source_page = $sourcePage
        original_file_url = [string]$image.url
        downloaded_file_url = $downloadUrl
        downloaded_variant = "Wikimedia Commons thumbnail up to 2560px; original untouched"
        modified = $false
    }
    $downloaded.Add($record)
    Write-Host ("Downloaded: {0} ({1}x{2}, {3})" -f $title, $image.width, $image.height, $license)
}

Write-Host ("Matched and downloaded {0} candidates; {1} skipped. Breakdown:" -f $downloaded.Count, $skipped.Count)
$skipped | ForEach-Object { Write-Host ("SKIP: {0} -- {1}" -f $_.title, $_.reason) }
$minimum = [int]$config.minimum_downloads
if ($downloaded.Count -lt $minimum) {
    throw "Only $($downloaded.Count) redistributable images were downloaded; minimum required is $minimum. No incomplete ZIP will be published."
}

$licenseNotes = [System.Collections.Generic.List[string]]::new()
$licenseNotes.Add("# Image attribution and licenses")
$licenseNotes.Add("")
$licenseNotes.Add("All images are included unchanged. Individual file licenses remain applicable; this ZIP does not relicense third-party images.")
$licenseNotes.Add("")
foreach ($item in $downloaded) {
    $licenseNotes.Add(("## {0}" -f $item.title))
    $licenseNotes.Add(("- Local file: {0}" -f $item.filename))
    $licenseNotes.Add(("- Author / credit: {0}" -f $(if ($item.author) { $item.author } elseif ($item.credit) { $item.credit } else { "Not stated in Commons metadata" })))
    $licenseNotes.Add(("- License: {0}" -f $item.license))
    if ($item.license_url) { $licenseNotes.Add(("- License terms: {0}" -f $item.license_url)) }
    $licenseNotes.Add(("- Source: {0}" -f $item.source_page))
    $licenseNotes.Add(("- Original dimensions: {0} x {1}" -f $item.width, $item.height))
    $licenseNotes.Add("")
}
$attributionPath = Join-Path $packageRoot "ATTRIBUTION_AND_LICENSES.md"
Set-Content -LiteralPath $attributionPath -Value ($licenseNotes -join [Environment]::NewLine) -Encoding UTF8

$externalNotes = [System.Collections.Generic.List[string]]::new()
$externalNotes.Add("# Additional technical references (links only)")
$externalNotes.Add("")
$externalNotes.Add("These references are deliberately not copied into the ZIP because their pages/documents do not provide a clearly verified redistribution license for the embedded photographs or diagrams.")
$externalNotes.Add("")
foreach ($source in $config.external_references) {
    $externalNotes.Add(("## {0}" -f $source.title))
    $externalNotes.Add(("- {0}" -f $source.url))
    $externalNotes.Add(("- Modeling use: {0}" -f $source.use))
    $externalNotes.Add("")
}
Set-Content -LiteralPath (Join-Path $packageRoot "ADDITIONAL_REFERENCES_LINKS_ONLY.md") -Value ($externalNotes -join [Environment]::NewLine) -Encoding UTF8

$groups = @($downloaded | Group-Object bucket | Sort-Object Name | ForEach-Object {
    [pscustomobject]@{ bucket=$_.Name; count=$_.Count }
})
$manifest = [pscustomobject]@{
    project = "Pishtaz / Peugeot Pars photo reference collection"
    generated_utc = (Get-Date).ToUniversalTime().ToString("o")
    downloaded_count = $downloaded.Count
    skipped_count = $skipped.Count
    groups = $groups
    downloaded = @($downloaded)
    skipped = @($skipped)
    external_references = @($config.external_references)
    scope_notes = @(
        "Exact Pars photos are the primary exterior reference. Pars ELX and Pars Plus are kept in separate buckets because trim and body details can differ.",
        "Peugeot 405 photographs are labeled platform-only references. Do not copy 405-specific exterior styling onto the Pars.",
        "No clearly licensed direct underside photographs of the Pars were found in this collection. The 405 workshop manual and rear-suspension diagram are linked as platform-only technical references, not embedded.",
        "No third-party web photographs outside Wikimedia Commons have been mirrored. Links are provided for further visual inspection."
    )
}
$manifestJson = $manifest | ConvertTo-Json -Depth 12
$manifestFileInZip = Join-Path $packageRoot "SOURCE_MANIFEST.json"
Set-Content -LiteralPath $manifestFileInZip -Value $manifestJson -Encoding UTF8

$bucketSummary = ($groups | ForEach-Object { "- $($_.bucket): $($_.count) image(s)" }) -join [Environment]::NewLine
$readme = @"
# Peugeot Pars reference photo archive

Generated for the isolated Pishtaz Vehicle Modeling Lab.

- Downloaded, license-checked images: **$($downloaded.Count)**
- Skipped or unavailable candidates: **$($skipped.Count)**
- Every included image is unchanged and retains its own source license.
- Exact Pars, ELX detail, Pars Plus and Peugeot 405 platform photographs are separated into distinct folders.

## Collection breakdown

$bucketSummary

## Modeling cautions

1. Use the exact Pars exterior images for silhouette, fascia, lamps, bumpers, glass, door cuts, trims and wheel placement.
2. ELX and Pars Plus references are variant-specific. Do not merge their distinctive details into a standard Pars unless the selected target variant requires them.
3. Peugeot 405 images are platform-only references for shared underlying architecture and some interior lineage. They are not definitive Pars body references.
4. This archive does not contain a verified direct underside photo set of the Pars. It includes links to related 405 underbody and rear-suspension diagrams in ADDITIONAL_REFERENCES_LINKS_ONLY.md; validate all shared-platform assumptions before modeling.
5. Attribution and per-image license details are in ATTRIBUTION_AND_LICENSES.md. Machine-readable metadata is in SOURCE_MANIFEST.json.

## Source and redistribution policy

Only files from Wikimedia Commons with a recognized freely redistributable license are copied into this ZIP. Other useful web galleries and technical documents are linked, not mirrored. No image has been altered.
"@
Set-Content -LiteralPath (Join-Path $packageRoot "README.md") -Value $readme -Encoding UTF8

if (Test-Path $archivePath) { Remove-Item -LiteralPath $archivePath -Force }
Compress-Archive -Path (Join-Path $packageRoot "*") -DestinationPath $archivePath -CompressionLevel Optimal -Force

$publicReadme = @"
# Peugeot Pars photo reference archive

- Archive: PeugeotPars_Photo_Reference_Archive.zip
- Included photographs: $($downloaded.Count)
- Skipped candidates: $($skipped.Count)
- Branch: work/vehicle-modeling-lab-2026-12-27

This archive contains unchanged, attribution-documented Wikimedia Commons images whose metadata identifies a redistributable license. Exact Pars, ELX details, Pars Plus and Peugeot 405 platform references are placed in separate folders.

Important limitations: directly reusable Pars underbody photographs were not found in the selected public collection. The ZIP therefore includes linked-only technical references to Peugeot 405 underbody and rear-suspension diagrams, clearly labeled as platform references. Peugeot 405 images must not be used as if they were exact Pars exterior photos.

See the ZIP's ATTRIBUTION_AND_LICENSES.md and SOURCE_MANIFEST.json for per-image credits and license terms. Additional sources are linked only; their photos and PDFs are not redistributed.
"@
Set-Content -LiteralPath $readmePath -Value $publicReadme -Encoding UTF8
Set-Content -LiteralPath $manifestPath -Value $manifestJson -Encoding UTF8

Write-Host "Created archive: $archivePath"
Write-Host "Total images: $($downloaded.Count)"
Write-Host "Skipped: $($skipped.Count)"
Write-Host "Groups:"
$groups | Format-Table -AutoSize

<#
.SYNOPSIS
  Download VS Code VSIX packages listed in a JSON metadata file.

.DESCRIPTION
  Windows-first script, also works in PowerShell 7 on Linux/macOS.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\download-vsix.ps1

.EXAMPLE
  pwsh ./download-vsix.ps1 -MetadataPath ./metadata/microsate-20260703.json -OutDir ./vsix -Force

.EXAMPLE
  pwsh ./download-vsix.ps1 -TargetPlatform linux-x64 -OutDir ./vsix-linux-x64

.NOTES
  -TargetPlatform only overrides metadata items that already define targetPlatform.
#>
param(
  [string]$MetadataPath = "./metadata/microsate-20260703.json",
  [string]$OutDir,
  [switch]$Force,
  [string]$TargetPlatform,
  [switch]$DryRun
)

$ErrorActionPreference = "Stop"

function Normalize-LocalPath {
  param([string]$PathText, [string]$DefaultValue = "vsix")
  if ([string]::IsNullOrWhiteSpace($PathText)) { $PathText = $DefaultValue }
  $sep = [System.IO.Path]::DirectorySeparatorChar
  return (($PathText -replace "\\", [string]$sep) -replace "/", [string]$sep)
}

function Join-MarketplacePackageUrl {
  param(
    [Parameter(Mandatory = $true)][string]$Publisher,
    [Parameter(Mandatory = $true)][string]$Extension,
    [string]$Version = "latest",
    [AllowNull()][string]$MetadataTargetPlatform,
    [AllowNull()][string]$OverrideTargetPlatform
  )

  $base = "https://marketplace.visualstudio.com/_apis/public/gallery/publishers/$Publisher/vsextensions/$Extension/$Version/vspackage"
  $target = $MetadataTargetPlatform
  if (![string]::IsNullOrWhiteSpace($OverrideTargetPlatform) -and ![string]::IsNullOrWhiteSpace($MetadataTargetPlatform)) {
    $target = $OverrideTargetPlatform
  }
  if (![string]::IsNullOrWhiteSpace($target)) {
    return "$base?targetPlatform=$target"
  }
  return $base
}

function Invoke-DownloadFile {
  param(
    [Parameter(Mandatory = $true)][string]$Url,
    [Parameter(Mandatory = $true)][string]$Destination,
    [switch]$Force
  )

  if ((Test-Path -LiteralPath $Destination) -and !$Force) {
    $len = (Get-Item -LiteralPath $Destination).Length
    if ($len -gt 0) {
      Write-Host "[skip] $(Split-Path -Leaf $Destination) already exists. Use -Force to overwrite."
      return
    }
  }

  $parent = Split-Path -Parent $Destination
  if (![string]::IsNullOrWhiteSpace($parent)) {
    New-Item -ItemType Directory -Force -Path $parent | Out-Null
  }

  $tmp = "$Destination.tmp"
  if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force }

  $curl = Get-Command curl.exe -CommandType Application -ErrorAction SilentlyContinue
  if ($null -eq $curl) { $curl = Get-Command curl -CommandType Application -ErrorAction SilentlyContinue }

  if ($null -ne $curl) {
    & $curl.Source -L --fail --compressed --retry 3 --retry-delay 2 $Url -o $tmp
    if ($LASTEXITCODE -ne 0) {
      if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force }
      throw "curl download failed: $Url"
    }
  } else {
    try {
      if ($PSVersionTable.PSVersion.Major -lt 6) {
        Invoke-WebRequest -Uri $Url -OutFile $tmp -UseBasicParsing
      } else {
        Invoke-WebRequest -Uri $Url -OutFile $tmp
      }
    } catch {
      if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force }
      throw
    }
  }

  if (!(Test-Path -LiteralPath $tmp) -or ((Get-Item -LiteralPath $tmp).Length -le 0)) {
    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force }
    throw "Downloaded file is empty: $Url"
  }

  # Validate that the downloaded file is a valid zip/vsix
  try {
    [System.IO.Compression.ZipFile]::OpenRead($tmp).Dispose()
  } catch {
    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force }
    throw "Downloaded file is not a valid VSIX (zip) archive: $Url"
  }

  Move-Item -LiteralPath $tmp -Destination $Destination -Force
  $size = (Get-Item -LiteralPath $Destination).Length
  Write-Host "[ ok ] $(Split-Path -Leaf $Destination) ($size bytes)"
}

if (!(Test-Path -LiteralPath $MetadataPath)) {
  throw "Metadata file not found: $MetadataPath"
}

$meta = Get-Content -LiteralPath $MetadataPath -Raw -Encoding UTF8 | ConvertFrom-Json

if ([string]::IsNullOrWhiteSpace($OutDir)) {
  if (![string]::IsNullOrWhiteSpace($meta.downloadDirectory)) {
    $OutDir = $meta.downloadDirectory
  } else {
    $OutDir = "vsix"
  }
}
$OutDir = Normalize-LocalPath -PathText $OutDir -DefaultValue "vsix"
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

# Clean old .vsix files before downloading
Write-Host "Cleaning old .vsix files in $OutDir ..."
Get-ChildItem -LiteralPath $OutDir -Filter *.vsix -ErrorAction SilentlyContinue | Remove-Item -Force

$extensions = @($meta.extensions) | Where-Object { $_.enabled -ne $false }
if ($extensions.Count -eq 0) {
  throw "No enabled extensions in metadata file: $MetadataPath"
}

Write-Host "Metadata : $MetadataPath"
Write-Host "Out dir  : $OutDir"
if (![string]::IsNullOrWhiteSpace($TargetPlatform)) {
  Write-Host "Target override for platform-specific items: $TargetPlatform"
}

foreach ($ext in $extensions) {
  if ([string]::IsNullOrWhiteSpace($ext.publisher) -or [string]::IsNullOrWhiteSpace($ext.extension)) {
    Write-Warning "Skip invalid item: publisher/extension is empty."
    continue
  }

  $version = if ([string]::IsNullOrWhiteSpace($ext.version)) { "latest" } else { [string]$ext.version }
  $metadataTargetPlatform = if ($null -eq $ext.targetPlatform) { $null } else { [string]$ext.targetPlatform }
  $fileName = if (![string]::IsNullOrWhiteSpace($ext.fileName)) {
    [string]$ext.fileName
  } else {
    "$($ext.publisher).$($ext.extension)-$version.vsix"
  }

  $url = Join-MarketplacePackageUrl -Publisher $ext.publisher -Extension $ext.extension -Version $version -MetadataTargetPlatform $metadataTargetPlatform -OverrideTargetPlatform $TargetPlatform
  $dest = Join-Path $OutDir $fileName
  $extId = if (![string]::IsNullOrWhiteSpace($ext.id)) { [string]$ext.id } else { "$($ext.publisher).$($ext.extension)" }

  Write-Host "[down] $extId -> $fileName"
  Write-Host "       $url"
  if (!$DryRun) {
    Invoke-DownloadFile -Url $url -Destination $dest -Force:$Force
  }
}

Write-Host "Done. VSIX files are in: $OutDir"

[CmdletBinding()]
param(
    [string]$Fastboot = (Join-Path $PSScriptRoot '../tools/platform-tools/fastboot.exe'),
    [string]$ImageDirectory = (Join-Path $PSScriptRoot '../build/rootfs'),
    [string]$BootImage = (Join-Path $PSScriptRoot '../build/boot/polaris-steamos-system.img')
)
$ErrorActionPreference = 'Stop'
$Fastboot = (Resolve-Path -LiteralPath $Fastboot).Path
$ImageDirectory = (Resolve-Path -LiteralPath $ImageDirectory).Path
$BootImage = (Resolve-Path -LiteralPath $BootImage).Path
$ready = Get-Content -LiteralPath (Join-Path $ImageDirectory 'ready.json') -Raw | ConvertFrom-Json
if ($ready.device -ne 'polaris' -or $ready.file -ne 'polaris-steamos-system.img') { throw 'Unexpected image manifest.' }
$image = Join-Path $ImageDirectory $ready.file
if ((Get-Item -LiteralPath $image).Length -ne $ready.size) { throw 'System image size differs from manifest.' }
$measuredHash = (Get-FileHash -LiteralPath $image -Algorithm SHA256).Hash.ToLowerInvariant()
if ($measuredHash -ne $ready.sha256) { throw 'System image checksum mismatch.' }
$bootSize = (Get-Item -LiteralPath $BootImage).Length
if ($bootSize -le 4096 -or $bootSize -ge 64MB) { throw 'Unexpected boot image size.' }
$backup = Get-Content -LiteralPath (Join-Path $PSScriptRoot '../reports/backup-verification.json') -Raw | ConvertFrom-Json
if ($backup.verified_files -lt 32 -or @($backup.gpt | Where-Object { -not $_.both_headers_crc_valid -or -not $_.both_arrays_match }).Count) {
    throw 'Verified local recovery backups are required.'
}
$rollback = Get-Content -LiteralPath (Join-Path $PSScriptRoot '../reports/chromeos-rollback-source.json') -Raw | ConvertFrom-Json
if (-not $rollback.ChromeOSImageMatchesOriginalBootManifest) { throw 'Original system rollback image is not verified.' }
$devices = @(& $Fastboot devices | Where-Object { $_ -match '^\S+\s+fastboot\s*$' })
if ($devices.Count -ne 1) { throw 'Exactly one Fastboot device must be connected.' }
function Read-Variable([string]$Name) {
    $text = (& $Fastboot getvar $Name 2>&1 | Out-String)
    if ($text -match 'FAILED') { throw "Unable to read required Fastboot variable: $Name" }
    return $text
}
if ((Read-Variable 'product') -notmatch 'product:\s*polaris') { throw 'Device is not polaris.' }
if ((Read-Variable 'unlocked') -notmatch 'unlocked:\s*yes') { throw 'Bootloader is locked.' }
$capacityText = Read-Variable 'partition-size:system'
if ($capacityText -notmatch 'partition-size:system:\s*(0x[0-9a-fA-F]+)') { throw 'Unable to parse system capacity.' }
$capacity = [Convert]::ToUInt64($Matches[1].Substring(2),16)
if ([uint64]$ready.expanded_size -gt $capacity) { throw 'Expanded image does not fit the system partition.' }
Write-Output "Writing SteamOS prototype to system ($($ready.expanded_size) bytes expanded; capacity $capacity)."
& $Fastboot -S 512M flash system $image 2>&1 | Tee-Object -FilePath (Join-Path $PSScriptRoot '../reports/system-flash.log')
if ($LASTEXITCODE -ne 0) { throw 'System flash failed. Recovery remains available.' }
& $Fastboot boot $BootImage 2>&1 | Tee-Object -FilePath (Join-Path $PSScriptRoot '../reports/system-first-boot.log')
if ($LASTEXITCODE -ne 0) { throw 'Temporary system boot failed.' }
Write-Output 'System written; boot image started from RAM. Permanent boot installation awaits device validation.'

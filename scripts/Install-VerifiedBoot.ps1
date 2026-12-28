[CmdletBinding()]
param([Parameter(Mandatory)][string]$Image,[string]$Serial,[switch]$ResumeAfterFlash)
$ErrorActionPreference='Stop'
$root=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$tool=Join-Path $root 'tools/platform-tools/fastboot.exe'
$deviceReport=Get-Content -Raw -LiteralPath (Join-Path $root 'reports/device-recovery.json') | ConvertFrom-Json
if(-not $Serial){$Serial=[string]$deviceReport.serial}
if(-not $Serial -or $Serial -notmatch '^[A-Za-z0-9_-]+$' -or $Serial -ne $deviceReport.serial){
    throw 'The selected device must match the local recovery and backup report.'
}
$path=(Resolve-Path -LiteralPath $Image).Path
$bytes=[IO.File]::ReadAllBytes($path)
if ($bytes.Length -ge 67108864 -or [Text.Encoding]::ASCII.GetString($bytes,0,8) -ne 'ANDROID!') {
    throw 'Invalid or oversized Polaris boot image.'
}
$size=[BitConverter]::ToUInt32($bytes,8)
$page=[BitConverter]::ToUInt32($bytes,36)
if($page -ne 4096 -or $size -gt $bytes.Length-$page){throw 'Invalid boot layout.'}
$kernelBytes=[byte[]]::new($size)
[Buffer]::BlockCopy($bytes,$page,$kernelBytes,0,$size)
$kernelHash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($kernelBytes)).ToLowerInvariant()
$verifiedPayloads=@(
    '45b15c471c335c117a8603d43d97fc83343479f5f5528926bac7009c77b5f93d',
    'd9bd87382b4b2af776abe4bc5897b13ca697b939128512f3498a12509be7f845'
)
if($kernelHash -notin $verifiedPayloads) {
    throw 'Installation is restricted to the kernel and DTB verified on this phone.'
}
$backupDir=Join-Path $root 'reports/private/recovery-backup'
$manifest=Get-Content -Raw -LiteralPath (Join-Path $backupDir 'backup-manifest.json') | ConvertFrom-Json
$entry=$manifest | Where-Object file -eq 'boot.img'
if(-not $entry -or (Get-FileHash -LiteralPath (Join-Path $backupDir 'boot.img') -Algorithm SHA256).Hash.ToLowerInvariant() -ne $entry.sha256) {
    throw 'The original boot backup is missing or does not match its verified manifest.'
}
function Invoke-Fastboot([string[]]$Arguments) {
    $result=(& $tool -s $serial @Arguments 2>&1 | Out-String)
    Write-Output $result
    if($LASTEXITCODE -ne 0) { throw 'Fastboot operation failed.' }
    return
}
$devices=@(& $tool devices | Where-Object {$_ -match '^\S+\s+fastboot\s*$'})
if($devices.Count -ne 1 -or $devices[0] -notmatch ('^'+[regex]::Escape($Serial)+'\s+fastboot\s*$')){
    throw 'Expected exactly the Polaris device identified by the local backup report.'
}
$product=Invoke-Fastboot -Arguments @('getvar','product')
if($product -notmatch 'product:\s*polaris'){throw 'Device product mismatch.'}
$partition=Invoke-Fastboot -Arguments @('getvar','partition-size:boot')
if($partition -notmatch 'partition-size:boot:\s*0x0*4000000'){throw 'Boot partition size mismatch.'}
if(-not $ResumeAfterFlash) {
    $flash=Invoke-Fastboot -Arguments @('flash','boot',$path)
    Write-Output $flash
    # Current platform-tools probes super on legacy devices. That optional
    # probe can fail before an otherwise successful boot-partition write.
    if($flash -notmatch "Writing 'boot'\s+OKAY") {throw 'No successful boot write was reported.'}
}
$receipt=@{device='polaris';partition='boot';image=[IO.Path]::GetFileName($path);
    sha256=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant();
    kernel_dtb_sha256=$kernelHash;installed_utc=[DateTimeOffset]::UtcNow.ToString('o');
    original_backup_verified=$true;startup_validation='pending';boot_readback_validation='pending'}
$receipt | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $root 'reports/installed-boot.json') -Encoding utf8
Invoke-Fastboot -Arguments @('reboot')

[CmdletBinding()]
param([switch]$Install, [switch]$WipeUserdata, [switch]$BackupOnly)
$ErrorActionPreference='Stop'
$root=$PSScriptRoot
$fastboot=Join-Path $root 'platform-tools/fastboot.exe'
$adb=Join-Path $root 'platform-tools/adb.exe'

function Quote-NativeArgument([string]$Value) {
    if($Value -notmatch '[\s"]' -and $Value.Length){return $Value}
    return '"'+([regex]::Replace([regex]::Replace($Value,'(\\*)"','$1$1\"'),'(\\+)$','$1$1'))+'"'
}
function Invoke-Tool([string]$Tool,[string[]]$Arguments,[switch]$AllowFailure,[int]$Timeout=30) {
    $info=New-Object Diagnostics.ProcessStartInfo
    $info.FileName=$Tool
    $info.WorkingDirectory=$root
    $info.Arguments=($Arguments | ForEach-Object { Quote-NativeArgument $_ }) -join ' '
    $info.UseShellExecute=$false
    $info.CreateNoWindow=$true
    $info.RedirectStandardOutput=$true
    $info.RedirectStandardError=$true
    $info.EnvironmentVariables['ADB_LIBUSB']='0'
    $process=New-Object Diagnostics.Process
    $process.StartInfo=$info
    try {
        [void]$process.Start()
        $out=$process.StandardOutput.ReadToEndAsync()
        $err=$process.StandardError.ReadToEndAsync()
        if(-not $process.WaitForExit($Timeout*1000)){$process.Kill();throw 'Device operation timed out.'}
        $text=$out.Result+$err.Result
        if($process.ExitCode -ne 0 -and -not $AllowFailure){throw $text}
        return $text
    } finally {$process.Dispose()}
}
function Read-FastbootVariable([string]$Serial,[string]$Name) {
    $text=Invoke-Tool $fastboot @('-s',$Serial,'getvar',$Name)
    if($text -notmatch ('(?m)(?:\(bootloader\)\s*)?'+[regex]::Escape($Name)+':\s*([^\r\n]+)')){
        throw "Missing Fastboot variable: $Name"
    }
    return $Matches[1].Trim()
}
function Read-HexSize([string]$Value) {
    if($Value -notmatch '^0x[0-9a-fA-F]+$'){throw 'Invalid partition capacity.'}
    return [Convert]::ToUInt64($Value.Substring(2),16)
}
function Get-FastbootSerial {
    $text=Invoke-Tool $fastboot @('devices')
    $devices=@([regex]::Matches($text,'(?m)^([A-Za-z0-9_-]+)\s+fastboot\s*$'))
    if($devices.Count -gt 1){throw 'Connect only one phone.'}
    if($devices.Count -eq 1){return $devices[0].Groups[1].Value}
    return $null
}
function Get-RecoverySerial {
    $text=Invoke-Tool $adb @('devices')
    $devices=@([regex]::Matches($text,'(?m)^([A-Za-z0-9_-]+)\s+(recovery|device|unauthorized|offline)\s*$'))
    if($devices.Count -gt 1){throw 'Connect only one phone.'}
    if($devices.Count -ne 1){throw 'No phone detected. Temporarily boot a polaris TWRP/OrangeFox recovery, then allow ADB.'}
    $serial=$devices[0].Groups[1].Value
    $device=(Invoke-Tool $adb @('-s',$serial,'shell','getprop ro.product.device')).Trim()
    $uid=(Invoke-Tool $adb @('-s',$serial,'shell','id -u')).Trim()
    $twrp=(Invoke-Tool $adb @('-s',$serial,'shell','getprop ro.twrp.version')).Trim()
    if($device -ne 'polaris' -or $uid -ne '0' -or -not $twrp){throw 'A polaris TWRP/OrangeFox root recovery is required.'}
    return $serial
}
function Backup-Partition([string]$Serial,[string]$Name,[string]$Directory) {
    if($Name -notin @('boot','recovery')){throw 'Invalid backup partition.'}
    $block='/dev/block/bootdevice/by-name/'+$Name
    $size=[uint64](Invoke-Tool $adb @('-s',$Serial,'shell',"blockdev --getsize64 $block")).Trim()
    if($size -lt 1MB -or $size -gt 128MB){throw "Unexpected backup capacity: $Name"}
    $path=Join-Path $Directory ($Name+'.img')
    if(Test-Path -LiteralPath $path){throw 'Refusing to replace a previous backup.'}
    $partial=$path+'.partial'
    $info=New-Object Diagnostics.ProcessStartInfo
    $info.FileName=$adb
    $info.WorkingDirectory=$root
    $info.Arguments=(@('-s',$Serial,'exec-out',"dd if=$block bs=1048576 2>/dev/null") | ForEach-Object { Quote-NativeArgument $_ }) -join ' '
    $info.UseShellExecute=$false
    $info.CreateNoWindow=$true
    $info.RedirectStandardOutput=$true
    $info.RedirectStandardError=$true
    $info.EnvironmentVariables['ADB_LIBUSB']='0'
    $process=New-Object Diagnostics.Process
    $process.StartInfo=$info
    $stream=[IO.File]::Open($partial,[IO.FileMode]::CreateNew)
    try {
        [void]$process.Start()
        $err=$process.StandardError.ReadToEndAsync()
        $copy=$process.StandardOutput.BaseStream.CopyToAsync($stream)
        if(-not $copy.Wait(300000)){$process.Kill();throw 'Backup timed out.'}
        if(-not $process.WaitForExit(10000)){$process.Kill();throw 'Backup process did not exit.'}
        if($process.ExitCode -ne 0){throw $err.Result}
    } finally {$stream.Dispose();$process.Dispose()}
    if((Get-Item -LiteralPath $partial).Length -ne $size){throw 'Incomplete backup.'}
    $hash=(Get-FileHash -LiteralPath $partial -Algorithm SHA256).Hash.ToLowerInvariant()
    $remote=Invoke-Tool $adb @('-s',$Serial,'shell',"sha256sum $block")
    if($remote -notmatch '^([a-f0-9]{64})\s' -or $Matches[1] -ne $hash){throw 'Backup checksum differs from phone.'}
    Move-Item -LiteralPath $partial -Destination $path
    Write-Host "Backed up and verified $Name."
    return @{file=($Name+'.img');size=$size;sha256=$hash}
}
function Find-Backup([string]$Serial) {
    $backups=Join-Path $root 'backups'
    if(-not (Test-Path -LiteralPath $backups)){return $null}
    foreach($directory in @(Get-ChildItem -LiteralPath $backups -Directory | Sort-Object Name -Descending)){
        $manifest=Join-Path $directory.FullName 'backup.json'
        if(-not (Test-Path -LiteralPath $manifest)){continue}
        $record=Get-Content -Raw -LiteralPath $manifest | ConvertFrom-Json
        if($record.device -ne 'polaris' -or $record.serial -ne $Serial){continue}
        $boot=@($record.partitions | Where-Object file -eq 'boot.img')
        if($boot.Count -ne 1 -or $boot[0].size -ne 64MB){continue}
        $path=Join-Path $directory.FullName 'boot.img'
        if((Test-Path -LiteralPath $path) -and (Get-Item -LiteralPath $path).Length -eq $boot[0].size -and
           (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant() -eq $boot[0].sha256){return $directory.FullName}
    }
    return $null
}

if($WipeUserdata -and -not $Install){throw '-WipeUserdata requires -Install.'}
if($BackupOnly -and $Install){throw 'Choose backup or installation.'}
$manifest=Get-Content -Raw -LiteralPath (Join-Path $root 'manifest.json') | ConvertFrom-Json
if($manifest.schema -ne 1 -or $manifest.device -ne 'polaris' -or $manifest.layout -ne 'userdata-root'){
    throw 'Unsupported installation manifest.'
}
foreach($entry in $manifest.files){
    if($entry.path -notmatch '^(boot\.img|userdata\.img|platform-tools/[A-Za-z0-9_.-]+)$'){throw 'Unexpected package path.'}
    $path=Join-Path $root $entry.path
    if(-not (Test-Path -LiteralPath $path) -or (Get-Item -LiteralPath $path).Length -ne $entry.size -or
       (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant() -ne $entry.sha256){
        throw "Package file damaged or missing: $($entry.path)"
    }
}
foreach($required in @('boot.img','userdata.img','platform-tools/fastboot.exe','platform-tools/adb.exe',
                       'platform-tools/AdbWinApi.dll','platform-tools/AdbWinUsbApi.dll')){
    if(@($manifest.files | Where-Object path -eq $required).Count -ne 1){throw "Missing manifest entry: $required"}
}
if([uint64]$manifest.expanded_bytes -lt 8GB -or [uint64]$manifest.expanded_bytes -gt 32GB){throw 'Unexpected root image capacity.'}
Write-Host 'MIX 2S SteamOS first installation (userdata-root preview)'
Write-Host 'Only boot and userdata will be written. Android user data will be erased.'
$serial=Get-FastbootSerial
$recovery=$false
if(-not $serial -or $BackupOnly){$serial=Get-RecoverySerial;$recovery=$true}
if($recovery){
    $dataSize=[uint64](Invoke-Tool $adb @('-s',$serial,'shell','blockdev --getsize64 /dev/block/bootdevice/by-name/userdata')).Trim()
    $bootSize=[uint64](Invoke-Tool $adb @('-s',$serial,'shell','blockdev --getsize64 /dev/block/bootdevice/by-name/boot')).Trim()
} else {
    if((Read-FastbootVariable $serial 'product') -ne 'polaris'){throw 'This package supports MIX 2S / polaris only.'}
    if((Read-FastbootVariable $serial 'unlocked') -ne 'yes'){throw 'Bootloader is locked.'}
    $dataSize=Read-HexSize (Read-FastbootVariable $serial 'partition-size:userdata')
    $bootSize=Read-HexSize (Read-FastbootVariable $serial 'partition-size:boot')
}
if($bootSize -ne 64MB -or $dataSize -lt ([uint64]$manifest.expanded_bytes+4GB)){
    throw 'Unsupported boot capacity or insufficient userdata capacity.'
}
Write-Host ('Detected polaris, userdata {0:N1} GiB.' -f ($dataSize/1GB))
if(-not $Install -and -not $BackupOnly){
    Write-Host 'Inspection complete; nothing written. Run Install.cmd to install, or Backup.cmd in recovery.'
    return
}
if($Install -and -not $WipeUserdata){
    Write-Host 'ALL photos, apps, accounts and other userdata on the TARGET PHONE will be lost.' -ForegroundColor Yellow
    if((Read-Host 'Type ERASE to install SteamOS') -cne 'ERASE'){throw 'Installation cancelled.'}
}
if($recovery){
    $directory=Join-Path $root ('backups/'+$serial+'-'+[DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss'))
    [void](New-Item -ItemType Directory -Path $directory)
    $partitions=@(Backup-Partition $serial 'boot' $directory; Backup-Partition $serial 'recovery' $directory)
    @{device='polaris';serial=$serial;partitions=$partitions} | ConvertTo-Json -Depth 5 |
        Set-Content -LiteralPath (Join-Path $directory 'backup.json') -Encoding UTF8
    if($BackupOnly){Write-Host "Backup complete: $directory";return}
    Write-Host 'Backups complete. Returning to Fastboot...'
    [void](Invoke-Tool $adb @('-s',$serial,'reboot','bootloader'))
    $deadline=[DateTime]::UtcNow.AddSeconds(90)
    do {
        Start-Sleep -Seconds 2
        $found=Get-FastbootSerial
    } until($found -or [DateTime]::UtcNow -ge $deadline)
    if($found -ne $serial){throw 'The same phone did not return to Fastboot.'}
}
# Recheck the target immediately before any destructive operation.
if((Get-FastbootSerial) -ne $serial -or (Read-FastbootVariable $serial 'product') -ne 'polaris' -or
   (Read-FastbootVariable $serial 'unlocked') -ne 'yes'){throw 'Target identity or unlock status changed.'}
if((Read-HexSize (Read-FastbootVariable $serial 'partition-size:userdata')) -ne $dataSize -or
   (Read-HexSize (Read-FastbootVariable $serial 'partition-size:boot')) -ne 64MB){throw 'Target partition capacity changed.'}
$backup=Find-Backup $serial
if(-not $backup){throw 'No verified boot backup for this phone. Temporarily boot TWRP/OrangeFox, then run Backup.cmd or Install.cmd.'}
Write-Host "Original boot backup: $backup"
# Flash root first; an interrupted root write leaves the old boot and recovery intact.
Write-Host 'Writing userdata; keep USB connected...'
$text=Invoke-Tool $fastboot @('-s',$serial,'-S','256M','flash','userdata',(Join-Path $root 'userdata.img')) -Timeout 3600
Write-Host $text
if($text -notmatch "Writing 'userdata(?:'|\s)"){throw 'No userdata write was reported. Boot was left unchanged.'}
Write-Host 'Writing boot...'
$text=Invoke-Tool $fastboot @('-s',$serial,'flash','boot',(Join-Path $root 'boot.img')) -Timeout 180
Write-Host $text
if($text -notmatch "Writing 'boot'\s+OKAY"){throw 'No successful boot write was reported. Keep the phone in Fastboot.'}
[void](Invoke-Tool $fastboot @('-s',$serial,'reboot'))
Write-Host 'Installation complete. First boot expands the filesystem. Wait for Steam and sign in with YOUR account.'
Write-Host 'Keep the backups folder. Restoring Android also requires formatting userdata from recovery.'

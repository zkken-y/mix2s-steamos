[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Source,
    [Parameter(Mandatory)][ValidatePattern('^/[A-Za-z0-9_./+-]+$')][string]$Target,
    [string]$Mode = '755'
)
$ErrorActionPreference = 'Stop'
if ($Target.Contains('/../') -or $Mode -notmatch '^[0-7]{3,4}$') { throw 'Invalid device path or mode.' }
$sourcePath = (Resolve-Path -LiteralPath $Source).Path
$bytes = [IO.File]::ReadAllBytes($sourcePath)
$digest = (Get-FileHash -LiteralPath $sourcePath -Algorithm SHA256).Hash.ToLowerInvariant()
$temporary = '/run/polaris-upload-'+[guid]::NewGuid().ToString('N')
& (Join-Path $PSScriptRoot 'Invoke-Device.ps1') -Command (': > '+$temporary)
for ($offset=0; $offset -lt $bytes.Length; $offset+=16384) {
    $count = [Math]::Min(16384,$bytes.Length-$offset)
    $payload = [Convert]::ToBase64String($bytes,$offset,$count)
    $command = "printf '%s' '$payload' | base64 -d >> $temporary"
    & (Join-Path $PSScriptRoot 'Invoke-Device.ps1') -Command $command
}
$command = "echo '$digest  $temporary' | sha256sum -c - && install -m$Mode $temporary $Target && rm -f $temporary"
& (Join-Path $PSScriptRoot 'Invoke-Device.ps1') -Command $command
Write-Output "Installed verified file: $Target"

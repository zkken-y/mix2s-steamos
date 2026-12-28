[CmdletBinding()]
param(
    [string]$Fastboot = (Join-Path $PSScriptRoot '../tools/platform-tools/fastboot.exe'),
    [string]$Output = (Join-Path $PSScriptRoot '../reports/device-fastboot.json')
)
$ErrorActionPreference = 'Stop'
$Fastboot = (Resolve-Path -LiteralPath $Fastboot).Path

function Invoke-ReadOnlyFastboot([string[]]$Arguments) {
    $info = [Diagnostics.ProcessStartInfo]::new()
    $info.FileName = $Fastboot
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    foreach ($arg in $Arguments) { $info.ArgumentList.Add($arg) }
    $process = [Diagnostics.Process]::Start($info)
    $stdout = $process.StandardOutput.ReadToEndAsync()
    $stderr = $process.StandardError.ReadToEndAsync()
    if (-not $process.WaitForExit(15000)) {
        $process.Kill()
        $process.Dispose()
        throw 'Fastboot query timed out; no further queries sent.'
    }
    $combined = ($stdout.Result + $stderr.Result).Trim()
    $result = @{ exit_code = $process.ExitCode; supported = ($process.ExitCode -eq 0 -and $combined -notmatch 'FAILED|Variable Not found'); output = $combined }
    $process.Dispose()
    return $result
}

$devices = Invoke-ReadOnlyFastboot @('devices')
$rows = @($devices.output -split '\r?\n' | Where-Object { $_ -match '^\S+\s+fastboot\s*$' })
if ($devices.exit_code -ne 0 -or $rows.Count -ne 1) { throw 'Exactly one Fastboot device must be connected.' }
$deviceId = ($rows[0] -split '\s+')[0]
$product = Invoke-ReadOnlyFastboot @('getvar', 'product')
if ($product.exit_code -ne 0 -or $product.output -notmatch '(?m)^product:\s*polaris\s*$') {
    throw 'Connected device is not confirmed as polaris. Stopped.'
}
$queries = @(
    'product', 'unlocked', 'secure', 'version-bootloader', 'version-baseband',
    'battery-voltage', 'battery-soc-ok', 'max-download-size',
    'current-slot', 'slot-count', 'has-slot:boot', 'has-slot:system', 'is-userspace',
    'partition-size:boot', 'partition-size:recovery', 'partition-size:system',
    'partition-size:vendor', 'partition-size:userdata', 'partition-size:dtbo',
    'partition-size:vbmeta', 'partition-size:persist', 'partition-size:misc',
    'partition-size:modem', 'partition-size:modemst1', 'partition-size:modemst2',
    'partition-size:fsg', 'partition-size:fsc', 'partition-type:boot',
    'partition-type:recovery', 'partition-type:system', 'partition-type:userdata'
)
$facts = [ordered]@{}
foreach ($query in $queries) {
    $result = Invoke-ReadOnlyFastboot @('getvar', $query)
    $result.output = $result.output.Replace($deviceId, '[REDACTED]')
    $facts[$query] = $result
}
$deviceInfo = Invoke-ReadOnlyFastboot @('oem', 'device-info')
$deviceInfo.output = $deviceInfo.output.Replace($deviceId, '[REDACTED]')
$report = [ordered]@{
    collected_at = [DateTimeOffset]::Now.ToString('o')
    mode = 'read-only fastboot queries'
    device_count = 1
    serial = '[REDACTED]'
    facts = $facts
    oem_device_info = $deviceInfo
    limitations = @(
        'Fastboot variables are not a complete GPT backup.',
        'An unsupported query is unknown, not evidence that a partition is absent.',
        'No original partition images have been backed up by this script.'
    )
}
$parent = Split-Path -Parent $Output
New-Item -ItemType Directory -Force -Path $parent | Out-Null
$report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $Output -Encoding utf8
Write-Output "Saved read-only polaris report: $Output"

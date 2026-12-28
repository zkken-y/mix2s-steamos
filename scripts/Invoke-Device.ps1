[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Command,
    [int]$TimeoutSeconds = 40,
    [string]$Output = (Join-Path $PSScriptRoot '../reports/private/device-command.log')
)
$ErrorActionPreference = 'Stop'
$ports = @(Get-PnpDevice -PresentOnly -Class Ports -ErrorAction SilentlyContinue | Where-Object {
    $_.InstanceId -match '^USB\\VID_0525&PID_A4A7' -and $_.FriendlyName -match '\(COM\d+\)'
})
if ($ports.Count -ne 1) { throw 'Exactly one polaris ACM serial device is required.' }
$name = [regex]::Match($ports[0].FriendlyName, 'COM\d+').Value
$token = (Get-Content -LiteralPath (Join-Path $PSScriptRoot '../reports/private/maintenance-token') -Raw).Trim()
$request = [guid]::NewGuid().ToString('N')
$payload = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($Command))
if ($payload.Length -gt 131072) { throw 'Command is too large for this debug channel.' }
$serial = [IO.Ports.SerialPort]::new($name,115200)
$serial.Encoding = [Text.UTF8Encoding]::new($false)
$serial.ReadBufferSize = 4194304
$serial.ReadTimeout = 1000
$serial.WriteTimeout = 10000
$serial.DtrEnable = $true
$serial.RtsEnable = $true
$complete = $false
$pending = ''
$log = [IO.StreamWriter]::new([IO.Path]::GetFullPath($Output), $true, [Text.UTF8Encoding]::new($false))
try {
    $serial.Open()
    $serial.WriteLine("RUN $token $request $payload")
    $until = (Get-Date).AddSeconds($TimeoutSeconds)
    :receive while ((Get-Date) -lt $until) {
        if ($serial.BytesToRead -eq 0) { Start-Sleep -Milliseconds 25; continue }
        $pending += $serial.ReadExisting()
        if ($pending.Length -gt 4194304) { throw 'Device response line exceeds 4 MiB.' }
        while (($end = $pending.IndexOf("`n")) -ge 0) {
            $line = $pending.Substring(0, $end).TrimEnd("`r")
            $pending = $pending.Substring($end + 1)
            if ($line -match "^POLARIS_COMMAND_DONE $request (\d+)$") {
                $exitCode = [int]$Matches[1]
                $complete = $true
                break receive
            }
            $log.WriteLine($line)
            Write-Output $line
        }
    }
} finally { $log.Dispose(); $serial.Dispose() }
if (-not $complete) { throw 'Device command timed out or maintenance authorization was rejected.' }
if ($exitCode -ne 0) { throw "Device command exited with status $exitCode" }

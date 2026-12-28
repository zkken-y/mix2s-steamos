param(
    [int]$Seconds = 35,
    [ValidateSet('STATUS','DMESG','ARMTEST','VKTEST','GSINFO','JOURNAL','STEAMLOG','RESTARTUI','BOOTLOADER')][string]$Request = 'STATUS',
    [string]$Output = (Join-Path $PSScriptRoot '../reports/probe-serial.log')
)
$ErrorActionPreference = 'Stop'
$deadline = (Get-Date).AddSeconds(30)
do {
    $ports = @(Get-PnpDevice -PresentOnly -Class Ports -ErrorAction SilentlyContinue | Where-Object {
        $_.InstanceId -match '^USB\\VID_0525&PID_A4A7' -and $_.FriendlyName -match '\(COM\d+\)'
    })
    if ($ports.Count -gt 0) { break }
    Start-Sleep -Milliseconds 500
} while ((Get-Date) -lt $deadline)
if ($ports.Count -ne 1) { throw 'Exactly one polaris ACM serial device is required.' }
$name = [regex]::Match($ports[0].FriendlyName, 'COM\d+').Value
$serial = [IO.Ports.SerialPort]::new($name,115200)
$serial.Encoding = [Text.UTF8Encoding]::new($false)
$serial.ReadBufferSize = 4194304
$serial.ReadBufferSize = 262144
$serial.ReadTimeout = 1000
$serial.DtrEnable = $true
$serial.RtsEnable = $true
$log = [IO.StreamWriter]::new([IO.Path]::GetFullPath($Output), $true, [Text.UTF8Encoding]::new($false))
try {
    $serial.Open()
    $serial.WriteLine('TIME '+[DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
    $serial.WriteLine($Request)
    $until = (Get-Date).AddSeconds($Seconds)
    $pending = ''
    while ((Get-Date) -lt $until) {
        try {
            if ($serial.BytesToRead -eq 0) { Start-Sleep -Milliseconds 25; continue }
            $pending += $serial.ReadExisting()
        } catch {
            if ($Request -eq 'BOOTLOADER') { break }
            throw
        }
        if ($pending.Length -gt 4194304) { throw 'Device response line exceeds 4 MiB.' }
        while (($end = $pending.IndexOf("`n")) -ge 0) {
            $line = $pending.Substring(0, $end).TrimEnd("`r")
            $pending = $pending.Substring($end + 1)
            $log.WriteLine($line)
            Write-Output $line
        }
    }
} finally { $log.Dispose(); $serial.Dispose() }

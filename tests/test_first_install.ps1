# Run with Windows PowerShell 5.1. All tools below are offline simulators.
$ErrorActionPreference='Stop'
$project=Split-Path $PSScriptRoot
$temp=Join-Path ([IO.Path]::GetTempPath()) ('mix2s installer '+[Guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path (Join-Path $temp 'platform-tools') -Force)
Copy-Item (Join-Path $project 'installer/Install.ps1') (Join-Path $temp 'Install.ps1')
$compiler=Join-Path $env:WINDIR 'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
& $compiler /nologo /target:exe (('/out:'+(Join-Path $temp 'platform-tools/fastboot.exe'))) (Join-Path $PSScriptRoot 'fake_install_tool.cs')
if($LASTEXITCODE -ne 0){throw 'Simulator compilation failed.'}
Copy-Item (Join-Path $temp 'platform-tools/fastboot.exe') (Join-Path $temp 'platform-tools/adb.exe')
foreach($name in @('boot.img','userdata.img','platform-tools/AdbWinApi.dll','platform-tools/AdbWinUsbApi.dll')){
    [IO.File]::WriteAllBytes((Join-Path $temp $name),[byte[]](1,2,3,4))
}
$files=@(Get-ChildItem -LiteralPath (Join-Path $temp 'platform-tools') -File)+@(Get-Item (Join-Path $temp 'boot.img'),(Join-Path $temp 'userdata.img'))
$entries=@($files | ForEach-Object {@{path=$_.FullName.Substring($temp.Length+1).Replace('\','/');size=$_.Length;sha256=(Get-FileHash $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant()}})
@{schema=1;device='polaris';layout='userdata-root';expanded_bytes=14GB;files=$entries} | ConvertTo-Json -Depth 4 |
    Set-Content -LiteralPath (Join-Path $temp 'manifest.json') -Encoding UTF8
$shell=Join-Path $env:WINDIR 'System32/WindowsPowerShell/v1.0/powershell.exe'
function Run-Case([string]$Mode,[bool]$Success,[string[]]$Arguments,[string]$ExpectedWrites=''){
    Set-Content -LiteralPath (Join-Path $temp 'mode.txt') -Value $Mode
    foreach($name in @('writes.txt','fastboot-ready')){Remove-Item -LiteralPath (Join-Path $temp $name) -ErrorAction SilentlyContinue}
    $ErrorActionPreference='Continue'
    $output=& $shell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $temp 'Install.ps1') @Arguments 2>&1 | Out-String
    $code=$LASTEXITCODE
    $ErrorActionPreference='Stop'
    $actual=''
    if(Test-Path (Join-Path $temp 'writes.txt')){$actual=(Get-Content -Raw (Join-Path $temp 'writes.txt')).Trim()}
    if(($code -eq 0) -ne $Success -or $actual -ne $ExpectedWrites){throw "Case failed: $Mode (exit $code, writes $actual)`n$output"}
    Write-Host "PASS $Mode $($Arguments -join ' ')"
}
Run-Case 'normal' $true @()
foreach($mode in @('wrong','locked','small','multiple')){Run-Case $mode $false @('-Install','-WipeUserdata')}
Run-Case 'normal' $false @('-Install','-WipeUserdata')
Run-Case 'recovery' $true @('-BackupOnly')
Run-Case 'fail-userdata' $false @('-Install','-WipeUserdata') 'userdata'
Run-Case 'fail-boot' $false @('-Install','-WipeUserdata') "userdata`nboot"
Run-Case 'normal' $true @('-Install','-WipeUserdata') "userdata`nboot`nreboot"
Run-Case 'swap' $false @('-Install','-WipeUserdata')
[IO.File]::WriteAllBytes((Join-Path $temp 'userdata.img'),[byte[]](9,9,9,9))
Run-Case 'normal' $false @('-Install','-WipeUserdata')
Write-Host 'All installer simulations passed. No USB hardware was accessed.'
# Intentionally retain the isolated fixture for local diagnosis; never package it.

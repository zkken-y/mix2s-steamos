[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Source,
    [Parameter(Mandatory)][string]$Destination
)
$ErrorActionPreference='Stop'
if ($Source -notmatch '^/[A-Za-z0-9_./-]+$') { throw 'Unsupported device path.' }
$statCmd="python3 -c 'import pathlib,hashlib,json; p=pathlib.Path(""$Source""); print(json.dumps(dict(size=p.stat().st_size,sha256=hashlib.file_digest(p.open(""rb""),""sha256"").hexdigest())))'"
$rows=@(& "$PSScriptRoot/Invoke-Device.ps1" -Command $statCmd -TimeoutSeconds 12)
$info=($rows | Where-Object { $_.StartsWith('{') } | Select-Object -Last 1) | ConvertFrom-Json
if (-not $info -or $info.size -gt 16777216) { throw 'Missing or oversized source file.' }
$temporary=[IO.Path]::GetFullPath($Destination)+'.partial'
$stream=[IO.File]::Create($temporary)
try {
    for ($start=0; $start -lt $info.size; $start+=262144) {
        $offsets=@()
        for($offset=$start;$offset -lt [Math]::Min($start+262144,$info.size);$offset+=8192){$offsets+=$offset}
        $blocks=@{}
        for ($attempt=0;$attempt -lt 3;$attempt++) {
            $missing=@($offsets | Where-Object {-not $blocks.ContainsKey([long]$_)})
            if(-not $missing.Count){break}
            $indices='['+($missing -join ',')+']'
            $cmd="python3 - <<'PY'`nimport pathlib,hashlib,json,base64,time`nf=pathlib.Path(""$Source"").open(""rb"")`nfor offset in $indices`:`n f.seek(offset)`n b=f.read(8192)`n print(json.dumps(dict(offset=offset,data=base64.b64encode(b).decode(),sha256=hashlib.sha256(b).hexdigest())),flush=True)`n time.sleep(.03)`nPY"
            $rows=@(& "$PSScriptRoot/Invoke-Device.ps1" -Command $cmd -TimeoutSeconds 15)
            foreach($row in $rows){
                if(-not $row.StartsWith('{')){continue}
                try {
                    $block=$row|ConvertFrom-Json
                    if($missing -notcontains [long]$block.offset){continue}
                    $bytes=[Convert]::FromBase64String($block.data)
                    $digest=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)).ToLowerInvariant()
                    if($digest -eq $block.sha256){$blocks[[long]$block.offset]=$bytes}
                }catch{continue}
            }
        }
        foreach($offset in $offsets){
            if(-not $blocks.ContainsKey([long]$offset)){throw "Device chunk at $offset failed checksum verification."}
            $bytes=$blocks[[long]$offset]
            $stream.Write($bytes,0,$bytes.Length)
        }
    }
} finally { $stream.Dispose() }
if ((Get-FileHash -LiteralPath $temporary -Algorithm SHA256).Hash.ToLowerInvariant() -ne $info.sha256) {
    throw 'File checksum mismatch.'
}
Move-Item -LiteralPath $temporary -Destination $Destination -Force
Write-Output "Downloaded and verified $($info.size) bytes: $Destination"

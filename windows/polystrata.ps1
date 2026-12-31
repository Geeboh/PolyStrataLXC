# PolyStrataWindows candidate. Windows PowerShell 5.1+; no elevation.
[CmdletBinding()]
param(
  [ValidateSet('Install','Start','Stop','Rollback','Benchmark','Agent','Status','Verify','SelfTest')][string]$Action='Install',
  [ValidateSet('Auto','HIP','Vulkan')][string]$Backend='Auto',
  [ValidateSet('Baseline','Aggressive','Obliterated')][string]$Model='Baseline',
  [ValidateSet("8192","16384","32768","65536","131072")][int]$Context=8192,
  [ValidateRange(1,12)][int]$Threads=8,
  [ValidateRange(0,40)][int]$CpuMoe=24,
  [ValidateRange(1024,65535)][int]$Port=8095,
  [string]$Root='H:\PolyStrataWindows',
  [string]$Vault='X:\PolyStrataVault',
  [switch]$ConfirmThirdParty,
  [switch]$SkipOmp,
  [switch]$EnableTools
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
$StrataRev='7a3b3359bffec1ca9d581884f90df4ef172050d5'
$OmpRev='ec0a1a5227c62756f6826a15efecdb433c691478'
$OmpScriptHash='e75c76ad8af62e847ebbf73e7787fff21298ca4de47badc09318805f8bc2c279'
$LlamaRev='b13842'
$LlamaHash='b1c734dc22d56592f142b4632a7d6d7e8ad6f9c597006472ff2661998d2c9d17'
function Say([string]$Message) { Write-Host "[$(Get-Date -Format HH:mm:ss)] $Message" }
function Check-Hash([string]$Path,[string]$Expected) {
  if ($Expected -notmatch '^[a-fA-F0-9]{64}$') { throw 'Missing SHA-256' }
  if ((Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash -ne $Expected) { throw "SHA-256 mismatch: $Path" }
}
function Read-Json([string]$Path) {
  if (!(Test-Path -LiteralPath $Path -PathType Leaf)) { throw "Missing state: $Path" }
  Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
}
function Write-Json([string]$Path,$Value) {
  $tmp="$Path.new"
  [IO.File]::WriteAllText($tmp,($Value | ConvertTo-Json -Depth 15),[Text.UTF8Encoding]::new($false))
  if (Test-Path -LiteralPath $Path) { [IO.File]::Replace($tmp,$Path,[NullString]::Value) } else { [IO.File]::Move($tmp,$Path) }
}
function Check-Root([string]$Path) {
  if ($Path -notmatch '^[D-Zd-z]:\\[A-Za-z0-9_.-]+(?:\\[A-Za-z0-9_.-]+)*$' -or $Path -match '(?:^|\\)\.\.?(?:\\|$)') { throw "Use a non-C drive and simple absolute directory: $Path" }
  $p=$Path
  while ($p.Length -gt 3) {
    if ((Test-Path -LiteralPath $p) -and ((Get-Item -LiteralPath $p -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw "Reparse point not allowed: $p" }
    $p=Split-Path -Parent $p
  }
}
# Byte counts must use Int64 throughout: Math.Max(0, long) can bind to Int32
# in Windows PowerShell 5.1 and fail for normal GGUF sizes.
function Remaining-Bytes([long]$Size,[long]$Partial) {
  if ($Size -lt 0 -or $Partial -lt 0) { throw 'Negative byte count' }
  if ($Partial -gt $Size) { throw 'Oversized partial: quarantine manually.' }
  return [long]($Size-$Partial)
}
function Free-Bytes([string]$Path) { [long](Get-PSDrive -Name $Path.Substring(0,1)).Free }
function Need-Space([string]$Path,[long]$Bytes,[long]$Reserve) {
  if ((Free-Bytes $Path) -lt ($Bytes+$Reserve)) { throw "Insufficient free space on $Path; need $([math]::Ceiling(($Bytes+$Reserve)/1GB)) GiB including reserve." }
}
function Native([string]$Exe,[string[]]$Arguments) {
  & $Exe @Arguments
  if ($LASTEXITCODE -ne 0) { throw "$Exe exited $LASTEXITCODE" }
}
function Fetch-Verified([string]$Url,[string]$Path,[string]$Hash,[long]$Size=0) {
  if ($Url -notmatch '^https://' -or $Hash -notmatch '^[a-fA-F0-9]{64}$') { throw 'Untrusted download metadata' }
  if (Test-Path -LiteralPath $Path) { Check-Hash $Path $Hash; return }
  $part="$Path.partial"
  if ((Test-Path -LiteralPath $part) -and $Size -gt 0 -and (Get-Item -LiteralPath $part).Length -gt $Size) { throw "Oversized partial: $part; quarantine manually." }
  if ($Size -eq 0 -and (Test-Path -LiteralPath $part) -and (Get-FileHash -LiteralPath $part -Algorithm SHA256).Hash -eq $Hash) { [IO.File]::Move($part,$Path); return }
  if (!(Test-Path -LiteralPath $part) -or $Size -eq 0 -or (Get-Item -LiteralPath $part).Length -ne $Size) {
    Say "Downloading/resuming $([IO.Path]::GetFileName($Path))"
    Native 'curl.exe' @('--fail','--location','--retry','3','--connect-timeout','30','--proto','=https','--proto-redir','=https','--continue-at','-','--output',$part,$Url)
  }
  if ($Size -gt 0 -and (Get-Item -LiteralPath $part).Length -ne $Size) { throw "Incomplete download: $part" }
  Check-Hash $part $Hash
  [IO.File]::Move($part,$Path)
}
function Profile([string]$Name) {
  switch ($Name) {
    Baseline { @{repo='unsloth/Qwen4-35B-A3B-GGUF'; pattern='^UD-IQ4_XS/Qwen4-35B-A3B-UD-IQ4_XS-\d{5}-of-\d{5}\.gguf$'} }
    Aggressive { @{repo='HauhauCS/Qwen4-35B-A3B-Uncensored-HauhauCS-Aggressive'; pattern='^Qwen4-35B-A3B-Uncensored-HauhauCS-Aggressive-IQ3_XS\.gguf$'} }
    Obliterated { @{repo='dmognie/Qwen4-35B-A3B-OBLITERATED-GGUF'; pattern='^Qwen4-35B-A3B-OBLITERATED-Q4_K_M\.gguf$'} }
  }
}
function Validate-ModelLock($Lock,$Spec) {
  if ($Lock.repo -ne $Spec.repo -or $Lock.revision -notmatch '^[a-f0-9]{40}$') { throw 'Invalid model lock identity' }
  $files=@($Lock.files)
  if (!$files.Count) { throw 'No matching GGUFs' }
  $seen=@{}
  foreach ($f in $files) {
    if ($f.path -notmatch $Spec.pattern -or $f.sha256 -notmatch '^[a-fA-F0-9]{64}$' -or [long]$f.size -le 0 -or $seen.ContainsKey($f.path)) { throw 'Invalid or duplicate GGUF metadata' }
    $seen[$f.path]=$true
  }
  if ($files[0].path -match '-(\d{5})-of-(\d{5})\.gguf$') {
    $n=[int]$Matches[2]
    if ($n -ne $files.Count) { throw 'Incomplete split model' }
    $stem=$files[0].path -replace '-\d{5}-of-\d{5}\.gguf$',''
    foreach ($i in 1..$n) { if (!$seen.ContainsKey(('{0}-{1:D5}-of-{2:D5}.gguf' -f $stem,$i,$n))) { throw 'Missing split shard' } }
  } elseif ($files.Count -ne 1) { throw 'Ambiguous model files' }
}
function Resolve-Model($Spec,[string]$LockPath) {
  if (Test-Path -LiteralPath $LockPath) { $lock=Read-Json $LockPath; Validate-ModelLock $lock $Spec; return $lock }
  $meta=Invoke-RestMethod -Uri "https://huggingface.co/api/models/$($Spec.repo)?blobs=true" -TimeoutSec 60
  if ($meta.sha -notmatch '^[a-f0-9]{40}$') { throw 'No immutable Hugging Face revision' }
  $pinned=Invoke-RestMethod -Uri "https://huggingface.co/api/models/$($Spec.repo)/revision/$($meta.sha)?blobs=true" -TimeoutSec 60
  if ($pinned.sha -ne $meta.sha) { throw 'Revision changed' }
  $files=@($pinned.siblings | Where-Object { $_.rfilename -match $Spec.pattern } | Sort-Object rfilename | ForEach-Object {
    [ordered]@{path=$_.rfilename;size=[long]$_.size;sha256=$_.lfs.sha256}
  })
  $lock=[pscustomobject]@{repo=$Spec.repo; revision=$meta.sha; files=$files}
  Validate-ModelLock $lock $Spec
  Write-Json $LockPath $lock
  $lock
}
function Get-Model($Lock,[string]$Destination) {
  $archive=Join-Path $Vault ('models\'+$Lock.revision)
  New-Item -ItemType Directory -Force -Path $archive,$Destination | Out-Null
  [long]$needed=0; [long]$archiveNeeded=0
  foreach ($f in $Lock.files) {
    $name=[IO.Path]::GetFileName($f.path)
    $dst=Join-Path $Destination $name; $src=Join-Path $archive $name
    if (!(Test-Path -LiteralPath $dst)) { $needed += [long]$f.size }
    if (!(Test-Path -LiteralPath $src)) {
      [long]$partial=0
      if (Test-Path -LiteralPath "$src.partial") { $partial=(Get-Item -LiteralPath "$src.partial").Length }
      $archiveNeeded += (Remaining-Bytes ([long]$f.size) $partial)
    }
  }
  $reserve=if ($Backend -eq 'HIP') { 22GB } else { 10GB }
  Need-Space $Root $needed $reserve
  Need-Space $Vault $archiveNeeded 5GB
  foreach ($f in $Lock.files) {
    $name=[IO.Path]::GetFileName($f.path)
    $dst=Join-Path $Destination $name; $src=Join-Path $archive $name
    $url="https://huggingface.co/$($Lock.repo)/resolve/$($Lock.revision)/$($f.path)"
    Fetch-Verified $url $src $f.sha256 $f.size
    if (!(Test-Path -LiteralPath $dst)) {
      Say "Copying verified archive to SSD: $name"
      Copy-Item -LiteralPath $src -Destination "$dst.copying" -Force
      Check-Hash "$dst.copying" $f.sha256
      [IO.File]::Move("$dst.copying",$dst)
    } else { Check-Hash $dst $f.sha256 }
  }
  Join-Path $Destination ([IO.Path]::GetFileName($Lock.files[0].path))
}
function Assert-PortFree([int]$Number) {
  $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,$Number)
  try { $listener.Start() } catch { throw "Port $Number is occupied; stop its owner yourself or choose another port." } finally { $listener.Stop() }
}
function Stop-Managed {
  if (!(Test-Path -LiteralPath $running)) { return }
  $r=Read-Json $running
  $p=Get-Process -Id $r.pid -ErrorAction SilentlyContinue
  if ($null -ne $p) {
    if ($p.StartTime.ToUniversalTime().Ticks.ToString() -ne [string]$r.started -or $p.Path -ne $r.exe) { throw 'PID reused or process identity unknown; refusing to stop it.' }
    & taskkill.exe /PID $p.Id /T /F | Out-Host
    if ($LASTEXITCODE -ne 0) { throw 'Managed stop failed' }
  }
  Remove-Item -LiteralPath $running
}
function Invoke-Chat($Config,[string]$Id,[string]$Prompt,[int]$MaxTokens=128) {
  $body=@{model=$Id;messages=@(@{role='user';content=$Prompt});temperature=0;max_tokens=$MaxTokens;stream=$false} | ConvertTo-Json -Depth 8
  Invoke-RestMethod -Uri "http://127.0.0.1:$($Config.port)/v1/chat/completions" -Method Post -ContentType 'application/json' -Body $body -TimeoutSec 180
}
function Assert-ManagedListener($Config) {
  $r=Read-Json $running
  if ($r.release -ne $Config.release -or $r.port -ne $Config.port) { throw 'Release does not own this run' }
  $owner=Get-Process -Id $r.pid -ErrorAction Stop
  if ($owner.StartTime.ToUniversalTime().Ticks.ToString() -ne [string]$r.started -or $owner.Path -ne $r.exe) { throw 'Process identity mismatch' }
  $allowed=@([int]$r.pid)
  $procs=@(Get-CimInstance Win32_Process)
  for ($i=0;$i -lt 5;$i++) { $allowed+=@($procs | Where-Object { $allowed -contains [int]$_.ParentProcessId } | ForEach-Object { [int]$_.ProcessId }); $allowed=@($allowed | Select-Object -Unique) }
  $sockets=@(Get-NetTCPConnection -State Listen -LocalPort $Config.port -ErrorAction Stop)
  if (!$sockets.Count -or @($sockets | Where-Object { $_.LocalAddress -ne '127.0.0.1' -or $allowed -notcontains [int]$_.OwningProcess }).Count) { throw 'Listener is not owned by managed loopback process tree' }
}
function Probe($Config) {
  Assert-ManagedListener $Config
  $url="http://127.0.0.1:$($Config.port)/v1/models"
  $list=Invoke-RestMethod -Uri $url -TimeoutSec 5
  $ids=@($list.data | ForEach-Object { $_.id })
  if ($ids.Count -ne 1 -or [string]::IsNullOrWhiteSpace($ids[0])) { throw 'Expected exactly one served model' }
  if ($Config.backend -eq 'Vulkan' -and $ids[0] -ne $Config.alias) { throw 'Unexpected model identity' }
  if ($Config.PSObject.Properties['id'] -and $ids[0] -ne $Config.id) { throw 'Unexpected previously qualified model ID' }
  $chat=Invoke-Chat $Config $ids[0] 'Reply with exactly PSW_OK. No explanation.' 256
  if ([string]$chat.choices[0].message.content -notmatch '^\s*PSW_OK\s*$') { throw 'Model completion smoke failed' }
  $ids[0]
}
function Launch($Config) {
  if (Test-Path -LiteralPath $running) { throw 'Managed run exists; Stop first.' }
  Assert-PortFree $Config.port
  if ($Config.backend -eq 'HIP') { $env:STRATA_RAM_KEEP_GIB='8'; $env:PYTHONUTF8='1' }
  $stamp=Get-Date -Format 'yyyyMMdd-HHmmss-fff'
  $stdout=Join-Path $Root "logs\$stamp.out.log"; $stderr=Join-Path $Root "logs\$stamp.err.log"
  $p=Start-Process -FilePath $Config.exe -ArgumentList @($Config.args) -WorkingDirectory $Config.cwd -RedirectStandardOutput $stdout -RedirectStandardError $stderr -PassThru
  try {
    Write-Json $running @{pid=$p.Id;started=$p.StartTime.ToUniversalTime().Ticks.ToString();exe=$Config.exe;port=$Config.port;release=$Config.release;stdout=$stdout;stderr=$stderr}
    $end=(Get-Date).AddMinutes(12)
    $ready=$false
    while ((Get-Date) -lt $end) {
      $p.Refresh()
      if ($p.HasExited) { throw "Server exited $($p.ExitCode); inspect $stamp logs." }
      try { Assert-ManagedListener $Config; $null=Invoke-RestMethod -Uri "http://127.0.0.1:$($Config.port)/v1/models" -TimeoutSec 3; $ready=$true; break } catch { Say 'Waiting for local model server'; Start-Sleep -Seconds 5 }
    }
    if (!$ready) { throw 'Server startup deadline exceeded' }
    $id=Probe $Config
    Say "Validated local completion from $id"
    return $id
  } catch {
    if (Test-Path -LiteralPath $running) { Stop-Managed } elseif (!$p.HasExited) { & taskkill.exe /PID $p.Id /T /F | Out-Host }
    throw
  }
}
function Install-Omp {
  $existing=Get-Command omp.exe -ErrorAction SilentlyContinue
  if ($existing) { return $existing.Source }
  $dir=Join-Path $Root 'omp'
  $exe=Join-Path $dir 'omp.exe'
  if (Test-Path -LiteralPath $exe) { return $exe }
  $installer=Join-Path $Vault "omp-$OmpRev.ps1"
  Fetch-Verified "https://raw.githubusercontent.com/can1357/oh-my-pi/$OmpRev/scripts/install.ps1" $installer $OmpScriptHash
  $old=$env:PI_INSTALL_DIR
  try {
    $env:PI_INSTALL_DIR=$dir
    # Upstream installer validates its signed release manifest before replacing a binary.
    & powershell.exe -NoProfile -File $installer -Binary | Out-Host
    if ($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $exe)) { throw 'OMP installation failed' }
  } finally { $env:PI_INSTALL_DIR=$old }
  $exe
}
function Invoke-Agent($Config,[switch]$Smoke) {
  if (!$Config.omp) { throw 'OMP not installed in this release; install without -SkipOmp.' }
  $id=Probe $Config
  $agentDir=if ($env:PI_CODING_AGENT_DIR) { $env:PI_CODING_AGENT_DIR } else { Join-Path $HOME '.omp\agent' }
  $providerFile=Join-Path $agentDir 'models.yml'
  if ((Test-Path -LiteralPath $providerFile) -and (Get-Content -LiteralPath $providerFile -Raw) -match '(?i)lm-studio') { throw 'Existing lm-studio provider override: review before using OMP.' }
  $old=$env:LM_STUDIO_BASE_URL
  try {
    # Existing OMP state, rules, GitGuard and model defaults remain untouched.
    $env:LM_STUDIO_BASE_URL="http://127.0.0.1:$($Config.port)/v1"
    if ($Smoke) {
      # Do not grant tools or persist sessions for a newly downloaded model.
      $scratch=Join-Path $Root 'omp-smoke'
      New-Item -ItemType Directory -Force -Path $scratch | Out-Null
      Push-Location $scratch
      try { $out=& $Config.omp --model "lm-studio/$id" --no-session --no-tools -p 'Reply exactly PSW_OK' } finally { Pop-Location }
      if ($LASTEXITCODE -ne 0 -or ($out -join "`n") -notmatch '(?m)^\s*PSW_OK\s*$') { throw 'OMP smoke failed; check existing lm-studio provider overrides or disabledProviders.' }
      Say 'OMP completion smoke passed (tool calling not yet qualified)'
    } else {
      if ($EnableTools) { Say 'Tools enabled by operator. Use a disposable repository first.'; Native $Config.omp @('--model',"lm-studio/$id") } else { Native $Config.omp @('--model',"lm-studio/$id",'--no-tools') }
    }
  } finally { $env:LM_STUDIO_BASE_URL=$old }
}
function Self-Test {
  $spec=Profile Baseline
  $lock=[pscustomobject]@{repo=$spec.repo;revision=('a'*40);files=@(
    @{path='UD-IQ4_XS/Qwen4-35B-A3B-UD-IQ4_XS-00001-of-00002.gguf';sha256=('b'*64);size=10},
    @{path='UD-IQ4_XS/Qwen4-35B-A3B-UD-IQ4_XS-00002-of-00002.gguf';sha256=('c'*64);size=10})}
  Validate-ModelLock $lock $spec
  $lock.files=@($lock.files[0]); $rejected=$false
  try { Validate-ModelLock $lock $spec } catch { $rejected=$true }
  if (!$rejected) { throw 'Missing shard accepted' }
  $lock.files=@(@{path='../escape.gguf';sha256=('b'*64);size=10}); $rejected=$false
  try { Validate-ModelLock $lock $spec } catch { $rejected=$true }
  if (!$rejected) { throw 'Path traversal accepted' }
  # Regression covering a single large GGUF and interrupted downloads.
  [long]$large=36953195392
  [long]$partial=8589934592
  $remain=Remaining-Bytes $large 0
  if ($remain -isnot [long] -or $remain -ne $large) { throw 'Int64 full download regression' }
  if ((Remaining-Bytes $large $partial) -ne 28363260800L) { throw 'Int64 partial download regression' }
  if ((Remaining-Bytes $large $large) -ne 0L) { throw 'Completed partial regression' }
  if ((Remaining-Bytes 2147483648L 0) -ne 2147483648L) { throw 'Int32 boundary regression' }
  [long]$total=0
  $total += (Remaining-Bytes $large 0)
  $total += (Remaining-Bytes $large $partial)
  if ($total -ne 65316456192L) { throw 'Aggregate byte count regression' }
  foreach ($bad in @(-1L,($large+1L))) {
    $rejected=$false
    try { $null=Remaining-Bytes $large $bad } catch { $rejected=$true }
    if (!$rejected) { throw 'Invalid partial size accepted' }
  }
  Say 'SelfTest passed (model lock and Int64 capacity arithmetic)'
}
if ($Action -eq 'SelfTest') { Self-Test; return }
if ($env:OS -ne 'Windows_NT' -or ![Environment]::Is64BitOperatingSystem) { throw 'Native 64-bit Windows required' }
Check-Root $Root; Check-Root $Vault
if ($Root.Substring(0,1) -eq $Vault.Substring(0,1)) { throw 'Active and archive storage must be on separate drives.' }
if (!(Test-Path -LiteralPath $Root) -and $Action -ne 'Install') { throw 'Install first' }
New-Item -ItemType Directory -Force -Path $Root,$Vault,(Join-Path $Root 'logs'),(Join-Path $Root 'releases'),(Join-Path $Root 'cache') | Out-Null
$active=Join-Path $Root 'active.json'; $running=Join-Path $Root 'running.json'
$mutex=[IO.File]::Open((Join-Path $Root 'operation.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
$savedEnv=@{}
foreach ($name in @('TEMP','TMP','HF_HOME','PIP_CACHE_DIR','STRATA_RAM_KEEP_GIB','PYTHONUTF8')) { $savedEnv[$name]=[Environment]::GetEnvironmentVariable($name,'Process') }
$env:TEMP=Join-Path $Root 'cache'; $env:TMP=$env:TEMP
$env:HF_HOME=Join-Path $Root 'cache\hf'; $env:PIP_CACHE_DIR=Join-Path $Root 'cache\pip'
try {
  switch ($Action) {
    Install {
      if (Test-Path -LiteralPath $running) { throw 'Stop the managed server before staging an install.' }
      if ($Model -ne 'Baseline' -and !$ConfirmThirdParty) { throw 'Review third-party model card and template risk; rerun with -ConfirmThirdParty.' }
      if ($Model -ne 'Baseline' -and $Backend -eq 'Auto') { $Backend='Vulkan' }
      if ($Backend -eq 'Auto') {
        if ((Get-Command git.exe -ErrorAction SilentlyContinue) -and (Get-Command python.exe -ErrorAction SilentlyContinue)) {
          $Backend='HIP'
        } else { Say 'HIP prerequisites missing (Git and 64-bit Python); selecting distinct llama.cpp Vulkan fallback'; $Backend='Vulkan' }
      }
      if ($Backend -eq 'HIP' -and (!(Get-Command git.exe -ErrorAction SilentlyContinue) -or !(Get-Command python.exe -ErrorAction SilentlyContinue))) { throw 'HIP needs existing Git and 64-bit Python >=3.10. Choose Vulkan or install prerequisites on H:.' }
      if ($Backend -eq 'HIP') { Need-Space $Root 12GB 10GB }
      $spec=Profile $Model
      Say "Staging $Model / $Backend / context $Context; no changes to C: drivers or pagefile."
      $lock=Resolve-Model $spec (Join-Path $Vault "$Model.lock.json")
      $models=Join-Path $Root ("models\"+$lock.revision)
      $first=Get-Model $lock $models
      $runtimeRev=if ($Backend -eq "HIP") { $StrataRev.Substring(0,12) } else { $LlamaRev }
      $mode=if ($SkipOmp) { "noomp" } else { $OmpRev.Substring(0,8) }
      $placement=if ($PSBoundParameters.ContainsKey('CpuMoe')) { "cpu$CpuMoe" } else { "auto" }
      $release="$Backend-$Model-$Context-$Threads-$placement-$Port-$($lock.revision.Substring(0,12))-$runtimeRev-$mode"
      $stage=Join-Path $Root "releases\$release"
      Need-Space $Root 2GB 10GB
      New-Item -ItemType Directory -Force -Path $stage | Out-Null
      $receipt=Join-Path $stage 'qualified.json'
      if (Test-Path -LiteralPath $receipt) {
        $config=Read-Json $receipt
        $null=Launch $config
        try {
          if ($config.omp) { Invoke-Agent $config -Smoke }
          $previous=$null
          if (Test-Path -LiteralPath $active) { $prior=Read-Json $active; $previous=if ($prior.current.release -eq $config.release) { $prior.previous } else { $prior.current } }
          Write-Json $active @{current=$config;previous=$previous}
        } catch { Stop-Managed; throw }
        Say 'Reactivated existing qualified release.'
        break
      }
      $alias="psw-$($Model.ToLower())"
      if ($Backend -eq 'Vulkan') {
        $zip=Join-Path $Vault "llama-$LlamaRev.zip"
        Fetch-Verified "https://github.com/ggml-org/llama.cpp/releases/download/$LlamaRev/llama-$LlamaRev-bin-win-vulkan-x64.zip" $zip $LlamaHash
        Expand-Archive -LiteralPath $zip -DestinationPath $stage -Force
        $servers=@(Get-ChildItem -LiteralPath $stage -Filter llama-server.exe -File -Recurse)
        if ($servers.Count -ne 1) { throw 'Missing or ambiguous Vulkan server executable' }
        $exe=$servers[0].FullName; $cwd=$servers[0].DirectoryName
        $args=@('-m',$first,'--alias',$alias,'--host','127.0.0.1','--port',"$Port",'-c',"$Context",'-t',"$Threads",'--fit','on','--fit-target','2048','-ot','per_layer_token_embd=CPU','--parallel','1','--jinja')
        if ($PSBoundParameters.ContainsKey('CpuMoe')) { $args+=@('-ngl','99','--n-cpu-moe',"$CpuMoe") }
      } else {
        if ($Model -ne 'Baseline') { Say 'Custom GGUF on HIP is experimental; upstream may reject its layout.' }
        if (!(Get-Command git.exe -ErrorAction SilentlyContinue) -or !(Get-Command python.exe -ErrorAction SilentlyContinue)) { throw 'HIP needs existing Git and 64-bit Python >=3.10 on PATH; use Vulkan or install prerequisites on H:.' }
        Native 'python.exe' @('-c','import sys; assert sys.version_info >= (3,10) and sys.maxsize > 2**32')
        Native 'git.exe' @('init',$stage)
        Native 'git.exe' @('-C',$stage,'fetch','--depth=1','https://github.com/simplexai-labs/PolyStrata.git',$StrataRev)
        Native 'git.exe' @('-C',$stage,'checkout','--detach','FETCH_HEAD')
        if ((& git.exe -C $stage rev-parse HEAD) -ne $StrataRev) { throw 'Strata source identity mismatch' }
        $cwd=Join-Path $stage 'terminal'
        $venv=Join-Path $cwd '.venv'
        if (!(Test-Path -LiteralPath (Join-Path $venv 'Scripts\python.exe'))) { Native 'python.exe' @('-m','venv',$venv) }
        $exe=Join-Path $venv 'Scripts\python.exe'
        $env:STRATA_RAM_KEEP_GIB='8'
        $env:PYTHONUTF8='1'
        $setup=Join-Path $cwd 'setup.py'
        $setupArgs=@($setup,'--backend','hip','--custom-gguf',$models,'--context',"$Context",'--kv','q8_0','--vision','none','--no-draft','--parallel','1','--vram-reserve-mib','2048','--data-dir',(Join-Path $stage 'data'),'--models-dir',$models,'--host','127.0.0.1','--port',"$Port",'--no-browser','--yes','--no-start')
        Push-Location $cwd
        try { Native $exe $setupArgs } finally { Pop-Location }
        $configs=@(Get-ChildItem -LiteralPath $stage -Filter 'strata-*.json' -File -Recurse | Where-Object { $_.DirectoryName -eq $stage -or $_.DirectoryName -eq $cwd })
        if ($configs.Count -ne 1) { throw 'Expected one generated Strata run config; inspect upstream setup output.' }
        $cfgText=Get-Content -LiteralPath $configs[0].FullName -Raw
        if ($cfgText -notmatch [regex]::Escape([IO.Path]::GetFileName($first))) { throw 'Generated Strata config does not reference selected GGUF; refusing to start.' }
        $args=@((Join-Path $cwd 'serve\server.py'),'--config',$configs[0].FullName,'--engine','strata','--host','127.0.0.1','--port',"$Port",'--offline','--strict-model')
      }
      $omp=$null
      if (!$SkipOmp) { $omp=Install-Omp }
      $config=[ordered]@{release=$release;backend=$Backend;model=$Model;revision=$lock.revision;first=$first;context=$Context;threads=$Threads;cpuMoe=$CpuMoe;port=$Port;alias=$alias;exe=$exe;cwd=$cwd;args=$args;omp=$omp}
      $id=Launch $config
      try {
        $config['id']=$id
        if (!$SkipOmp) { Invoke-Agent $config -Smoke }
        $previous=$null
        if (Test-Path -LiteralPath $active) { $previous=(Read-Json $active).current }
        Write-Json (Join-Path $stage 'qualified.json') $config
        Write-Json $active @{current=$config;previous=$previous}
      } catch { Stop-Managed; throw }
      Say "Activated $release. Use -Action Agent or -Action Stop."
    }
    Start { $null=Launch (Read-Json $active).current }
    Stop { Stop-Managed }
    Rollback {
      if (Test-Path -LiteralPath $running) { throw 'Stop managed server before rollback.' }
      $a=Read-Json $active
      if (!$a.previous) { throw 'No previous qualified release' }
      $null=Launch $a.previous
      try { if ($a.previous.omp) { Invoke-Agent $a.previous -Smoke }; Write-Json $active @{current=$a.previous;previous=$a.current} } catch { Stop-Managed; throw }
      Say 'Previous release activated and serving.'
    }
    Agent { Invoke-Agent (Read-Json $active).current }
    Status { if (Test-Path $active) { Read-Json $active | ConvertTo-Json -Depth 15 }; if (Test-Path $running) { Read-Json $running | ConvertTo-Json } }
    Verify {
      $a=(Read-Json $active).current
      $lock=Read-Json (Join-Path $Vault "$($a.model).lock.json")
      Validate-ModelLock $lock (Profile $a.model)
      if ($lock.revision -ne $a.revision) { throw 'Model lock changed' }
      foreach ($f in $lock.files) { Check-Hash (Join-Path (Split-Path -Parent $a.first) ([IO.Path]::GetFileName($f.path))) $f.sha256 }
      Say 'Active GGUF hashes match pinned metadata.'
    }
    Benchmark {
      $a=(Read-Json $active).current; $id=Probe $a
      $rows=@()
      foreach ($i in 0..3) {
        $timer=[Diagnostics.Stopwatch]::StartNew()
        $reply=Invoke-Chat $a $id 'Return exactly the integer 42.' 256
        $timer.Stop()
        $ok=([string]$reply.choices[0].message.content -match '^\s*42\s*$')
        $rows+= [pscustomobject]@{run=$i;warmup=($i -eq 0);seconds=$timer.Elapsed.TotalSeconds;correct=$ok}
      }
      $rows | Format-Table -AutoSize
      Write-Json (Join-Path $Root "logs\benchmark-$(Get-Date -Format yyyyMMddHHmmssfff).json") @{release=$a.release;measure='end-to-end latency; not decode throughput';runs=$rows}
    }
  }
} finally { foreach ($name in $savedEnv.Keys) { [Environment]::SetEnvironmentVariable($name,$savedEnv[$name],'Process') }; $mutex.Dispose() }

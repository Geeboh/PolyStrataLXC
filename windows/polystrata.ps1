# PolyStrataWindows candidate. Windows PowerShell 5.1+; no elevation.
[CmdletBinding()]
param(
  [ValidateSet('Install','Start','Stop','Rollback','Benchmark','Qualify','Tools','Tune','Agent','Status','Verify','SelfTest')][string]$Action='Install',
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
  [switch]$EnableTools,
  [switch]$Trial,
  [switch]$ReusePrepared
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
  Say "Verifying SHA-256: $([IO.Path]::GetFileName($Path)) (large files can take minutes)"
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
    if ($Trial -and (Test-Path -LiteralPath $dst) -and (Test-Path -LiteralPath $src)) { Check-Hash $dst $f.sha256; continue }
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
function Select-TrialPort([int]$BaselinePort,[int]$RequestedPort,[bool]$Explicit) {
  if ($Explicit -and $RequestedPort -ne $BaselinePort) { return $RequestedPort }
  if ($BaselinePort -lt 65535) { return ($BaselinePort+1) }
  return ($BaselinePort-1)
}
function Assert-PortFree([int]$Number) {
  # TCP teardown is asynchronous on Windows. A failed bind without a listener
  # can be TIME_WAIT rather than an unrelated running process.
  $deadline=(Get-Date).AddSeconds(300)
  do {
    $owners=@(Get-NetTCPConnection -State Listen -LocalPort $Number -ErrorAction SilentlyContinue)
    if ($owners.Count) { throw "Port $Number has a listening process (PID $($owners.OwningProcess -join ',')); refusing to stop it." }
    $listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,$Number)
    $available=$false
    try { $listener.Start(); $available=$true } catch { $available=$false } finally { $listener.Stop() }
    if ($available) { return }
    Say "Port $Number is not yet bindable (no listener); waiting for Windows TCP release"
    Start-Sleep -Seconds 5
  } while ((Get-Date) -lt $deadline)
  throw "Port $Number is not bindable after 300 seconds. Active receipt is preserved; retry Start later."
}
function Stop-Managed {
  if (!(Test-Path -LiteralPath $running)) { return }
  $r=Read-Json $running
  $p=Get-Process -Id $r.pid -ErrorAction SilentlyContinue
  if ($null -ne $p) {
    if ($p.StartTime.ToUniversalTime().Ticks.ToString() -ne [string]$r.started -or $p.Path -ne $r.exe) { throw 'PID reused or process identity unknown; refusing to stop it.' }
    & taskkill.exe /PID $p.Id /T /F | Out-Host
    if ($LASTEXITCODE -ne 0) { throw 'Managed stop failed' }
    if (!$p.WaitForExit(30000)) { throw 'Managed process did not exit; running receipt retained.' }
  }
  $deadline=(Get-Date).AddSeconds(30)
  do {
    $listeners=@(Get-NetTCPConnection -State Listen -LocalPort $r.port -ErrorAction SilentlyContinue)
    if (!$listeners.Count) { Remove-Item -LiteralPath $running; return }
    Start-Sleep -Seconds 1
  } while ((Get-Date) -lt $deadline)
  throw "Listener still present on port $($r.port); running receipt retained for inspection. No unrelated PID terminated."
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
function Optional-Field($Object,[string]$Name) {
  if ($null -ne $Object -and $Object.PSObject.Properties[$Name]) { return $Object.PSObject.Properties[$Name].Value }
}
function Measure-Profile($Config) {
  $id=Probe $Config
  $rows=@()
  $prefill=('A synthetic blue notebook contains a numbered line. '*200)
  $expected=(1..64) -join ' '
  $workloads=@(
    @{name='decode';prompt='Write the integers 1 through 64 separated by single spaces. No other text.';expected=$expected;max=512},
    @{name='prefill';prompt=("Remember the code ALPHA731. "+$prefill+" Return exactly the remembered code.");expected='ALPHA731';max=128}
  )
  foreach ($work in $workloads) {
    foreach ($i in 0..3) {
      Assert-ManagedListener $Config
      # A different leading nonce prevents reuse of the long shared prompt prefix.
      $prompt=$work.prompt; $expectedAnswer=$work.expected
      if ($work.name -eq 'prefill') {
        $expectedAnswer='ALPHA'+[guid]::NewGuid().ToString('N').Substring(0,8).ToUpperInvariant()
        $prompt="Remember the code $expectedAnswer. $prefill Return exactly the remembered code."
      }
      $body=@{model=$id;messages=@(@{role='user';content=$prompt});temperature=0;max_tokens=$work.max;stream=$false}
      if ($Config.backend -eq 'Vulkan') { $body.cache_prompt=$false; $body.timings_per_token=$true; $body.chat_template_kwargs=@{enable_thinking=$false} }
      $timer=[Diagnostics.Stopwatch]::StartNew()
      $reply=Invoke-RestMethod -Uri "http://127.0.0.1:$($Config.port)/v1/chat/completions" -Method Post -ContentType 'application/json' -Body ($body | ConvertTo-Json -Depth 10) -TimeoutSec 600
      $timer.Stop()
      $usage=Optional-Field $reply 'usage'; $timings=Optional-Field $reply 'timings'
      $completion=Optional-Field $usage 'completion_tokens'
      $endToEnd=if ($null -ne $completion -and $timer.Elapsed.TotalSeconds -gt 0) { [math]::Round(([double]$completion/$timer.Elapsed.TotalSeconds),2) } else { $null }
      $content=[string]$reply.choices[0].message.content
      $correct=(($content.Trim() -replace '\s+',' ') -eq $expectedAnswer)
      $os=Get-CimInstance Win32_OperatingSystem
      $row=[pscustomobject]@{workload=$work.name;run=$i;warmup=($i -eq 0);seconds=[math]::Round($timer.Elapsed.TotalSeconds,3);correct=$correct;prompt_tokens=(Optional-Field $usage 'prompt_tokens');completion_tokens=$completion;completion_tokens_per_wall_second=$endToEnd;prefill_tps=(Optional-Field $timings 'prompt_per_second');decode_tps=(Optional-Field $timings 'predicted_per_second');free_ram_gib=[math]::Round(([double]$os.FreePhysicalMemory/1MB),2);cache_disabled=($Config.backend -eq 'Vulkan');unique_prefill=($work.name -eq 'prefill')}
      $rows+= $row
      Say ("{0} {1}/3 | {2}s | correct={3} | prefill={4} t/s | decode={5} t/s | free RAM={6} GiB" -f $work.name,$i,$row.seconds,$correct,$row.prefill_tps,$row.decode_tps,$row.free_ram_gib)
    }
  }
  $file=Join-Path $Root "logs\qualification-$(Get-Date -Format yyyyMMddHHmmssfff).json"
  Write-Json $file @{release=$Config.release;backend=$Config.backend;model=$Config.model;revision=$Config.revision;args=$Config.args;rows=$rows;note='Warmup excluded from comparison. Missing server timings are null; free RAM is sampled after request, not peak. Cache control set on Vulkan only. Long prefill uses a unique leading code on each request; server cache internals are not asserted.'}
  $rows | Format-Table -AutoSize | Out-Host
  Say "Evidence: $file"
  if (@($rows | Where-Object { !$_.warmup -and !$_.correct }).Count) { throw 'Qualification failed correctness; preserve baseline.' }
}
function Test-AgentRead($Config) {
  if (!$Config.omp) { throw 'No OMP installed' }
  $id=Probe $Config
  $agentDir=if ($env:PI_CODING_AGENT_DIR) { $env:PI_CODING_AGENT_DIR } else { Join-Path $HOME '.omp\agent' }
  $providerFile=Join-Path $agentDir 'models.yml'
  if ((Test-Path -LiteralPath $providerFile) -and (Get-Content -LiteralPath $providerFile -Raw) -match '(?i)lm-studio') { throw 'Existing lm-studio provider override: review before using OMP.' }
  $help=(& $Config.omp launch --help | Out-String)
  if ($LASTEXITCODE -ne 0 -or $help -notmatch '--no-tools' -or $help -notmatch '--tools' -or $help -notmatch '--max-time') { throw 'Installed OMP does not advertise required restricted tool flags' }
  $scratch=Join-Path $Root ('omp-read-test-'+[guid]::NewGuid().ToString('N'))
  New-Item -ItemType Directory -Path $scratch | Out-Null
  $nonce='PSW_'+[guid]::NewGuid().ToString('N')
  [IO.File]::WriteAllText((Join-Path $scratch 'fixture.txt'),$nonce,[Text.UTF8Encoding]::new($false))
  $old=$env:LM_STUDIO_BASE_URL
  try {
    $env:LM_STUDIO_BASE_URL="http://127.0.0.1:$($Config.port)/v1"
    $run=Read-Json $running
    $offsets=@{}
    foreach ($logPath in @($run.stdout,$run.stderr)) { if (Test-Path -LiteralPath $logPath) { $offsets[$logPath]=(Get-Item -LiteralPath $logPath).Length } }
    Say 'OMP read-only qualification: one synthetic file; max five minutes'
    if ($id -notmatch '^[A-Za-z0-9_./:-]+$') { throw 'Unexpected model ID for restricted tool test' }
    $ompOut=Join-Path $scratch 'omp.out.jsonl'; $ompErr=Join-Path $scratch 'omp.err.log'
    $ompArgs=@('--model',"lm-studio/$id",'--no-session','--no-tools','--tools','read','--max-time','5m','--mode','json','-p','"Use the read tool on fixture.txt. Return exactly the contents of that file, no other text."')
    $op=Start-Process -FilePath $Config.omp -ArgumentList $ompArgs -WorkingDirectory $scratch -RedirectStandardOutput $ompOut -RedirectStandardError $ompErr -PassThru
    # Retain the native process handle so ExitCode remains available after exit.
    $null=$op.Handle
    $socketRoute=$false
    $deadline=(Get-Date).AddMinutes(6)
    try {
      while (!$op.HasExited -and (Get-Date) -lt $deadline) {
        if (!$socketRoute) {
          $peers=@(Get-NetTCPConnection -RemotePort $Config.port -State Established -ErrorAction SilentlyContinue | Where-Object { $_.RemoteAddress -in @('127.0.0.1','::ffff:127.0.0.1') })
          if ($peers.Count) {
            $allowed=@([int]$op.Id)
            $procs=@(Get-CimInstance Win32_Process)
            for ($depth=0;$depth -lt 5;$depth++) {
              $allowed+=@($procs | Where-Object { $allowed -contains [int]$_.ParentProcessId } | ForEach-Object { [int]$_.ProcessId })
              $allowed=@($allowed | Select-Object -Unique)
            }
            if (@($peers | Where-Object { $allowed -contains [int]$_.OwningProcess }).Count) {
              Assert-ManagedListener $Config
              $socketRoute=$true
              Say 'Observed restricted OMP process connected to the managed loopback server'
            }
          }
        }
        Start-Sleep -Milliseconds 250
        $op.Refresh()
      }
      if (!$op.HasExited) { throw 'OMP tool test exceeded six-minute process deadline' }
      $op.WaitForExit()
      $code=$op.ExitCode
    } finally {
      if (!$op.HasExited) { & taskkill.exe /PID $op.Id /T /F | Out-Host }
    }
    $lines=@(Get-Content -LiteralPath $ompOut)
    $events=@(foreach ($line in $lines) { try { $line | ConvertFrom-Json -ErrorAction Stop } catch {} })
    $ends=@($events | Where-Object { (Optional-Field $_ 'type') -eq 'tool_execution_end' })
    $readOk=@($ends | Where-Object { (Optional-Field $_ 'toolName') -eq 'read' -and (Optional-Field $_ 'isError') -eq $false }).Count -gt 0
    $otherEvents=@($ends | Where-Object { (Optional-Field $_ 'toolName') -ne 'read' })
    $other=$otherEvents.Count
    $otherNames=@($otherEvents | ForEach-Object { Optional-Field $_ 'toolName' } | Sort-Object -Unique)
    $answers=@(foreach ($ev in $events) {
      if ((Optional-Field $ev 'type') -eq 'message_end') {
        $msg=Optional-Field $ev 'message'
        if ((Optional-Field $msg 'role') -eq 'assistant') {
          foreach ($part in @(Optional-Field $msg 'content')) { if ((Optional-Field $part 'type') -eq 'text') { Optional-Field $part 'text' } }
        }
      }
    })
    $answerOk=($answers.Count -gt 0 -and ([string]$answers[-1]).Trim() -eq $nonce)
    Start-Sleep -Seconds 2
    Assert-ManagedListener $Config
    $route=$false
    foreach ($logPath in $offsets.Keys) {
      $stream=[IO.File]::Open($logPath,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::ReadWrite)
      try {
        $null=$stream.Seek([long]$offsets[$logPath],[IO.SeekOrigin]::Begin)
        $reader=[IO.StreamReader]::new($stream)
        try { if ($reader.ReadToEnd() -match '(?i)POST[^\r\n]*/(?:v1/)?chat/completions') { $route=$true } } finally { $reader.Dispose() }
      } finally { $stream.Dispose() }
    }
    $ok=($null -ne $code -and $code -eq 0 -and $readOk -and !$other -and $answerOk -and ($socketRoute -or $route))
    $report=Join-Path $Root "logs\omp-read-$(Get-Date -Format yyyyMMddHHmmssfff).json"
    Write-Json $report @{release=$Config.release;exit_code=$code;read_success=$readOk;unexpected_tools=$other;unexpected_tool_names=$otherNames;answer_correct=$answerOk;local_request_log_observed=$route;local_omp_socket_observed=$socketRoute;passed=$ok}
    Say "OMP read test: passed=$ok; exit=$code; unexpected tools=$other; read=$readOk; answer=$answerOk; local socket=$socketRoute; local POST log=$route; evidence=$report"
    if (!$ok) { throw "OMP read qualification failed (exit=$code; unexpected tools=$other; read=$readOk; answer=$answerOk; route=$($socketRoute -or $route)); do not enable unrestricted tools. Inspect $report." }
  } finally { $env:LM_STUDIO_BASE_URL=$old }
}
function Replace-Option($Config,[string]$Flag,[string]$Value) {
  $a=@($Config.args); $index=-1
  for ($j=0;$j -lt $a.Count;$j++) { if ($a[$j] -eq $Flag) { $index=$j; break } }
  if ($index -lt 0 -or $index+1 -ge $a.Count) { throw "Missing runtime option $Flag" }
  $a[$index+1]=$Value; $Config.args=$a
}

function Get-PreparedHipTrial($Baseline,$Lock,[int]$TrialPort) {
  if (!$Baseline.omp -or !(Test-Path -LiteralPath $Baseline.omp -PathType Leaf)) { throw 'Existing OMP executable required for prepared HIP retest.' }
  $release="HIP-$Model-$Context-$Threads-auto-$TrialPort-$($Lock.revision.Substring(0,12))-$($StrataRev.Substring(0,12))-$($OmpRev.Substring(0,8))"
  $stage=Join-Path $Root "releases\$release"
  $cwd=Join-Path $stage 'terminal'
  $exe=Join-Path $cwd '.venv\Scripts\python.exe'
  $engine=Join-Path $cwd 'engine-poly\strata-poly.exe'
  $server=Join-Path $cwd 'serve\server.py'
  foreach ($path in @($exe,$engine,$server)) { if (!(Test-Path -LiteralPath $path -PathType Leaf)) { throw "Prepared artifact missing: $path. Baseline not stopped." } }
  if (!(Test-Path -LiteralPath (Join-Path $stage '.git') -PathType Container)) { throw 'Prepared source checkout missing.' }
  $head=& git.exe -C $stage rev-parse HEAD
  if ($LASTEXITCODE -ne 0 -or $head -ne $StrataRev) { throw 'Prepared source revision mismatch.' }
  & git.exe -C $stage diff --quiet HEAD --
  if ($LASTEXITCODE -ne 0) { throw 'Prepared tracked source differs from pin; refusing reuse.' }
  $models=Join-Path $Root ("models\"+$Lock.revision)
  $first=Join-Path $models ([IO.Path]::GetFileName($Lock.files[0].path))
  $configs=@(Get-ChildItem -LiteralPath $stage -Filter 'strata-*.json' -File -Recurse | Where-Object { $_.DirectoryName -eq $stage -or $_.DirectoryName -eq $cwd })
  if ($configs.Count -ne 1) { throw 'Expected exactly one prepared Strata run config.' }
  $cfgText=Get-Content -LiteralPath $configs[0].FullName -Raw
  if ($cfgText -notmatch [regex]::Escape([IO.Path]::GetFileName($first))) { throw 'Prepared config does not reference the selected GGUF.' }
  $args=@($server,'--config',$configs[0].FullName,'--engine','strata','--host','127.0.0.1','--port',"$TrialPort",'--offline','--strict-model')
  # Require an existing successful inference receipt for these exact launch arguments.
  $evidence=$null
  foreach ($file in @(Get-ChildItem -LiteralPath (Join-Path $Root 'logs') -Filter 'qualification-*.json' -File | Sort-Object LastWriteTime -Descending)) {
    try { $e=Read-Json $file.FullName } catch { continue }
    if ($e.release -ne $release -or $e.backend -ne 'HIP' -or $e.revision -ne $Lock.revision -or $e.model -ne $Model) { continue }
    if (($e.args -join [char]31) -cne ($args -join [char]31)) { continue }
    $measured=@($e.rows | Where-Object { !$_.warmup })
    if ($measured.Count -ne 6 -or @($measured | Where-Object { $_.correct -ne $true }).Count) { continue }
    if (@($measured | Where-Object { $_.workload -eq 'decode' }).Count -ne 3 -or @($measured | Where-Object { $_.workload -eq 'prefill' }).Count -ne 3) { continue }
    $evidence=$file.FullName; break
  }
  if (!$evidence) { throw 'No matching successful prepared HIP inference receipt; refusing reuse.' }
  Need-Space $Root 0 10GB
  foreach ($file in $Lock.files) {
    $path=Join-Path $models ([IO.Path]::GetFileName($file.path))
    if (!(Test-Path -LiteralPath $path -PathType Leaf) -or (Get-Item -LiteralPath $path).Length -ne [long]$file.size) { throw "Prepared GGUF missing or wrong size: $path" }
    Check-Hash $path $file.sha256
  }
  Say "Prepared HIP reuse verified against $evidence; no setup, compile or model download"
  return [ordered]@{release=$release;backend='HIP';model=$Model;revision=$Lock.revision;first=$first;context=$Context;threads=$Threads;cpuMoe=$CpuMoe;port=$TrialPort;alias="psw-$($Model.ToLower())";exe=$exe;cwd=$cwd;args=$args;omp=$Baseline.omp}
}
function Self-Test {
  if ((Select-TrialPort 8095 8095 $false) -ne 8096 -or (Select-TrialPort 8095 8095 $true) -ne 8096 -or (Select-TrialPort 65535 65535 $true) -ne 65534 -or (Select-TrialPort 8095 8100 $true) -ne 8100) { throw 'Trial port selection regression' }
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
  $fixture=[pscustomobject]@{args=@('-m','file.gguf','-t','8','-c','8192')}
  Replace-Option $fixture '-t' '6'
  if (($fixture.args -join ' ') -ne '-m file.gguf -t 6 -c 8192') { throw 'Trial option replacement regression' }
  $rejected=$false
  try { Replace-Option $fixture '--missing' '1' } catch { $rejected=$true }
  if (!$rejected) { throw 'Missing runtime option accepted' }
  if ($null -ne (Optional-Field ([pscustomobject]@{actual=1}) 'missing')) { throw 'Optional timing field regression' }
  Say 'SelfTest passed (model lock, Int64 capacity arithmetic, trial option handling)'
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
$restore=$null
$prepared=$null
try {
  if ($ReusePrepared -and (!$Trial -or $Action -ne 'Install' -or $Backend -ne 'HIP' -or $SkipOmp -or $PSBoundParameters.ContainsKey('CpuMoe'))) { throw '-ReusePrepared requires Install -Trial -Backend HIP with OMP and automatic placement.' }
  if ($Trial -and $Action -ne 'Install') { throw '-Trial is only for Install' }
  if ($Action -eq 'Tune' -or $Trial) {
    $baseline=(Read-Json $active).current
    Assert-ManagedListener $baseline
    if ($Trial -and $Model -ne 'Baseline' -and !$ConfirmThirdParty) { throw 'Trial requires third-party model confirmation before stopping baseline' }
    if ($Trial -and $Model -ne $baseline.model) { throw 'Trial must use the active model' }
    if ($Trial -and $Backend -eq 'HIP' -and !$ReusePrepared) {
      if (!(Get-Command git.exe -ErrorAction SilentlyContinue) -or !(Get-Command python.exe -ErrorAction SilentlyContinue)) { throw 'HIP requires existing Git and 64-bit Python 3.10+. Baseline was not stopped.' }
      Native 'python.exe' @('-c','import sys; assert sys.version_info >= (3,10) and sys.maxsize > 2**32')
      Need-Space $Root 12GB 10GB
    }
    if ($Trial) { $trialLock=Read-Json (Join-Path $Vault "$Model.lock.json"); Validate-ModelLock $trialLock (Profile $Model); if ($trialLock.revision -ne $baseline.revision) { throw 'Trial model revision differs from active model' } }
    if ($Action -eq 'Tune' -and $baseline.backend -ne 'Vulkan') { throw 'Tune currently supports the Vulkan baseline' }
    if ($Action -eq 'Tune' -and ($PSBoundParameters.ContainsKey('Threads') -eq $PSBoundParameters.ContainsKey('Context'))) { throw 'Specify exactly one of -Threads or -Context for a controlled trial' }
    if ($Action -eq 'Tune' -and $PSBoundParameters.ContainsKey('CpuMoe')) { throw 'Explicit MoE placement trials are deferred until baseline metrics are recorded' }
    # Use a distinct trial port to avoid baseline TCP teardown blocking the candidate.
    $Port=Select-TrialPort ([int]$baseline.port) $Port ($PSBoundParameters.ContainsKey('Port'))
    Assert-PortFree $Port
    if ($ReusePrepared) { $prepared=Get-PreparedHipTrial $baseline $trialLock $Port }
    Say "Trial listener port $Port; baseline port $($baseline.port) is reserved for recovery"
    Stop-Managed
    $restore=$baseline
  }
  switch ($Action) {
    Install {
      if ($ReusePrepared) {
        $id=Launch $prepared
        $prepared['id']=$id
        Measure-Profile $prepared
        Test-AgentRead $prepared
        Write-Json (Join-Path (Split-Path -Parent $prepared.cwd) 'trial.json') $prepared
        Say 'Prepared HIP qualification passed; preserving active baseline.'
        break
      }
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
        if ($Trial) { Measure-Profile $config; if ($config.omp) { Test-AgentRead $config }; break }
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
        if ($Trial) { Measure-Profile $config; if (!$SkipOmp) { Test-AgentRead $config }; Write-Json (Join-Path $stage 'trial.json') $config; break }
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
    Qualify { Measure-Profile (Read-Json $active).current }
    Tools { Test-AgentRead (Read-Json $active).current }
    Tune {
      $candidate=$restore | ConvertTo-Json -Depth 15 | ConvertFrom-Json
      $candidate.release=$restore.release+'-trial-'+(Get-Date -Format yyyyMMddHHmmssfff)
      Replace-Option $candidate '--port' "$Port"; $candidate.port=$Port
      if ($PSBoundParameters.ContainsKey('Threads')) { Replace-Option $candidate '-t' "$Threads"; $candidate.threads=$Threads }
      if ($PSBoundParameters.ContainsKey('Context')) { Replace-Option $candidate '-c' "$Context"; $candidate.context=$Context }
      $null=Launch $candidate
      Measure-Profile $candidate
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
} finally {
  try { if ($null -ne $restore) {
    Say 'Restoring the unchanged active baseline'
    if (Test-Path -LiteralPath $running) { Stop-Managed }
    $null=Launch $restore
    Say 'Baseline restored'
  } } finally { foreach ($name in $savedEnv.Keys) { [Environment]::SetEnvironmentVariable($name,$savedEnv[$name],'Process') }; $mutex.Dispose() }
}

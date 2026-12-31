# Qualification

Run Windows PowerShell parser and network-free lock checks from windows folder:

```powershell
$errors = $null; $tokens = $null
[System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path .\polystrata.ps1),[ref]$tokens,[ref]$errors) | Out-Null
if ($errors.Count) { throw ($errors | Out-String) }
.\polystrata.ps1 -Action SelfTest
```

Hardware acceptance: confirm H/X space, install, verify actual GPU backend and
model path in process logs, inspect allocation and token context. Confirm OMP
request appears in the local backend logs (synthetic phrase alone insufficient).
Record RAM/VRAM peak, temperature, latency, tool call fixture and long-context
retrieval. Run Stop/Start and confirm no download or archive rehash. Interrupt
a disposable download then rerun and inspect same lock/partial. Stage a
different profile only if space permits; verify failed activation leaves
prior pointer, then Stop and Rollback after successful stage.
Do not failure-inject on production models.

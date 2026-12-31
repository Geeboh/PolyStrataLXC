# Windows qualification and reversible trials

Operator-reported evidence: the Vulkan Aggressive IQ3_XS pilot successfully downloaded, verified, staged, started a loopback model and passed the OMP no-tools completion smoke. Three measured short-answer benchmark runs returned correct results (0.7182589, 0.7421304, 0.7307395 s; median 0.7307395 s). This is not decode throughput.

Operator-reported hardware qualification: six measured workload runs correct; median reported decode 37.79 tokens/s, median long-prompt prefill 306.52 tokens/s (1838 prompt tokens); minimum sampled free RAM 0.73 GiB. Do not increase context before establishing a safe memory margin. Restricted OMP read and nonce answer succeeded but local POST evidence was absent; tool qualification remains incomplete. First thread trial exposed a port teardown race, and the active receipt remains the recovery source.

## Recover a stopped baseline

From the windows directory:

```powershell
git pull --ff-only
.\polystrata.ps1 -Action SelfTest
if ($?) { .\polystrata.ps1 -Action Start }
```

Use Start only if no managed run exists; inspect Status first if uncertain. No model download or activation change is required. If a listener remains on the baseline port, inspect its owner using `Get-NetTCPConnection -LocalPort 8095 -State Listen -ErrorAction SilentlyContinue`; never terminate unrelated processes. The new bind check waits up to five minutes for release when there is no listener.

## Qualification

With the active model running:

```powershell
git pull --ff-only
.\polystrata.ps1 -Action SelfTest
.\polystrata.ps1 -Action Qualify
.\polystrata.ps1 -Action Tools
```

Qualify measures a repeatable decode and synthetic prefill task, one warm-up plus three runs each, wall time, reported token counts, optional backend timing fields, free RAM samples and exact correctness. Missing timing counters remain null. Vulkan requests disable prompt caching and request non-thinking output; HIP cache and thinking controls are not asserted equivalent. This is not a peak VRAM or full-context test.

Tools uses a unique disposable fixture and OMP's documented `--no-tools --tools read` restricted mode, five-minute maximum, no saved session. Pass requires a successful read event, exact undisclosed nonce in the answer, no unexpected tool events, and either an observed established loopback socket owned by the OMP process tree to the verified managed listener, or a new local POST log entry. If neither is observed, the test is inconclusive, not a pass. No write, shell or unrestricted tool access is granted. Do not infer general coding competence from this test.

Trial a single Vulkan setting at a time, waiting for explicit baseline restoration before issuing another command. Candidates use a distinct port (default 8096 when baseline is 8095). The installed executable and model are reused; the current active receipt is not changed.

```powershell
.\polystrata.ps1 -Action Tune -Threads 6
.\polystrata.ps1 -Action Tune -Threads 12
```

A context trial (e.g. -Context 16384) changes the runtime context but does not prove full-window retrieval. Test that separately. Pick a candidate only after comparing the same correct workload. Do not run simultaneous models.

Native HIP trial, same active model revision:

```powershell
.\polystrata.ps1 -Action Install -Backend HIP -Model Aggressive -ConfirmThirdParty -Trial
```

Requires existing native 64-bit Python >=3.10 and Git; upstream may need existing Visual Studio C++ build tools. The pinned Strata setup recognizes Qwen4 architecture and supports custom quant sizes by inspecting actual GGUF headers. Actual Aggressive layout/physical AMD kernel compatibility remains unverified. Trial reuses the local SSD model and verifies that copy without rehashing an existing archive. No alternative model is intentionally downloaded; upstream dependency downloads are possible. Do not change drivers, pagefile or security settings as a workaround. Run with active baseline and keep sufficient H: space.

On successful or failed trials, the script stops the candidate and attempts to relaunch the unchanged active baseline from the original receipt. If the terminal is killed, power fails or restoration fails, use Status; if a managed candidate is still running use Stop before Start. No automatic promotion or deletion. Reports reside in the managed logs folder.

Hosted checks: source inspection and exact published-file verification; actual PowerShell execution of this recovery revision, trial restoration, OMP local-route qualification and HIP execution still need operator evidence before merge. The pilot PR remains draft.

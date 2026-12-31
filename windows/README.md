# PolyStrataWindows • pilot candidate 0.1

Native Windows companion for PolyStrataLXC, initially targeting AMD RDNA2
with 16 GiB VRAM and approximately 32 GiB system RAM. Configurable SSD and
archive paths default to H: and X:. The Linux project is unchanged. **Not Windows or hardware-qualified.**

## First run
Clone the pilot branch into H:\PolyStrataWindows-source, then review and run
`windows\polystrata.ps1`. For a standalone package, the script may be at the
package root.
Windows 10/11 x64, current AMD driver, curl.exe, PowerShell 5.1+; no elevation.

```powershell
& H:\PolyStrataWindows-source\windows\polystrata.ps1 -Action Install
```

Auto selects native strata-poly HIP for the baseline only if existing Git and
64-bit Python >=3.10 are present; otherwise distinctly labeled llama.cpp Vulkan.
HIP may also require existing Visual Studio C++ tools and upstream ROCm
components; decline any toolchain installation prompt unless explicitly
approved. Vulkan does not require Python or Git. HIP failure does not silently
switch engines: rerun explicitly with -Backend Vulkan. Same verified GGUF
archive is reused.

For the requested Aggressive model, first review its model card, license and
template provenance. Run this instead of the baseline if you want it first:

```powershell
& H:\PolyStrataWindows-source\windows\polystrata.ps1 -Action Install -Backend Vulkan -Model Aggressive -ConfirmThirdParty
```

For experimental native HIP compatibility with this model use -Backend HIP.
Upstream may reject its custom GGUF. The Obliterated profile uses dmognie's
Q4_K_M conversion: -Model Obliterated -ConfirmThirdParty. REA and Anything
are unresolved exact names; provide model-card URLs before adding profiles.

## Controls
Use the same script with -Action Status, Start, Stop, Benchmark, Verify,
Rollback, Agent or SelfTest. Install starts and validates a single loopback
service, then activates its receipt. Stop before changing profiles. Failed
staging does not replace the active pointer. Rollback smoke-tests the previous
candidate before activating it. Verified downloads and old releases are retained;
no automatic pruning. Failed installations retain staging and logs. Stale or
mismatched PID receipts require manual inspection, not indiscriminate process
termination. Supplying changed script/runtime pins or profile settings stages a
new release. No automatic upgrade.

OMP uses an existing executable, or pinned upstream installer into
H:\PolyStrataWindows\omp. The upstream installer may add its directory to the
user PATH, and OMP can still write normal small per-user state to C:.
Existing OMP rules, GitGuard and model defaults are not changed. The wrapper
sets a process-local LM_STUDIO_BASE_URL. Existing detected LM Studio provider
overrides fail closed. OMP smoke is no-tools/no-session; Agent defaults to
no-tools. Only after reviewing the model and testing actual tool calls in a
disposable repository, add -EnableTools. Never grant unrestricted unattended
tools to an untrusted model. Use -SkipOmp to qualify inference first.

## Storage and integrity
H:\PolyStrataWindows: models, staged runtime releases, logs, caches.
X:\PolyStrataVault: immutable model lock, verified original downloads and
Vulkan archive. Range downloads resume in .partial files; SHA-256 comes
from pinned Hugging Face LFS metadata. A separate SSD copy is verified.
Explicit Verify hashes current active GGUFs; normal Start does not rehash
archive files. Interrupted SSD copy restarts locally, not over the network.
A corrupt partial fails closed; manually quarantine only the partial before
retrying. Git declares the exact upstream source commit. The HIP installer
owns dependency and engine integrity checks. Vulkan binary uses a pinned
digest from Scoop. The OMP installer is pinned and verifies its binary against
a signed manifest; first installation takes the then-current stable binary.
Hashes prove bytes, not model quality or safety.

Space reserve: 10 GiB SSD, 5 GiB vault, plus 12 GiB HIP tooling allowance.
Do not install every model. No model/cache downloads to C: by design, but
Windows and OMP can use normal per-user/system state. No changes to drivers,
pagefile, firewall, global execution policy, or services.

## Tuning and measurement
Start at 8192 context, single sequence, eight threads, no Strata drafting,
Q8 cache where supported. HIP retains upstream adaptive expert placement
and WDDM guards with 2 GiB VRAM reserve. Vulkan uses upstream automatic fit
and 2 GiB margin, host-side PLE; explicit -CpuMoe 24/28/32 can be tested
separately. This is not Strata's adaptive cache. No measured speedup claimed.

Benchmark records one warmup and three latency/correctness runs, not TPS,
GPU/RAM peak or actual context utilization. Advance to 16K then 32K only
after real retrieval tests, then 64K/128K if stable. Use matched synthetic
prompts, one warmup and three repetitions; measure prefill/decode counters,
cold/warm latency, memory pressure, GPU temperature, structured output,
tool-call correctness, isolation and accepted tasks/min. Stop on GPU reset,
paging, invalid output or thermal throttling. A short answer at high configured
context does not demonstrate long-context capability. See RESEARCH.md.

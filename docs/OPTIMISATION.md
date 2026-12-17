# Post-M5 optimisation for the RX 5700 XT

Which settings let OMP finish more correct coding tasks per minute on the existing EPYC 7302 and 8 GiB Radeon? The guest has 16 logical CPUs, a 96 GiB RAM limit, no swap and 320 GiB of NVMe-backed storage. Attention history and routed experts compete for VRAM. Moving history into RAM may free space for experts, but PCIe transfers can erase the gain.

Start with [the OMP runbook](../prompts/04-OPTIMISE.md) after M5. Keep the deployed profile as the recovery target. Use a temporary loopback endpoint and [restore the service](OPERATIONS.md#post-m5-experiments) after testing. Keep a single sequence and one loaded model. Leave OMP defaults, the LAN proxy and host settings unchanged.

## 1. Establish the controls

Record the M5 result first. Use the original Qwen4-35B-A3B UD-IQ4_XS for a controlled series if available. If M5 uses a different model, label it separately and repeat the winning comparison on the deployed model where supported. Fix the model digest, template, threads, prompt, seed where available, output budget and sampling. Disable drafting for cache comparisons.

Inspect the installed revision's help, [Qwen4 notes](https://github.com/simplexai-labs/PolyStrata/blob/main/docs/models/qwen4.md) and [BasinKV guide](https://github.com/simplexai-labs/PolyStrata/blob/main/docs/BASINKV.md). Confirm Linux HIP on gfx1010 and check startup logs for ignored options. Record Vulkan separately. Use native strata-poly support. No external engine patch is needed for these trials.

| Profile | Candidate arguments | What to compare |
|---|---|---|
| A | No KV overrides | Record effective engine defaults at 8K then 32K. |
| B | `--kv q8_0` | Measure quantisation cost against A. Skip duplicates. |
| C | `--kv q8_0 --kv-block-cache --kv-block-stage-above 0` | Compare RAM block caching with B at the same precision. |
| D | `--kv q4_0 --kv-block-cache --kv-block-stage-above 0` | Compare pinned RAM, transfer cost and recall with C. |
| E | `--basinkv` | Compare sparse prefetch against B and C in pass 2. |

C is the first candidate for coding. It preserves Qwen4's normal attention selection at Q8 precision. Check actual answers because kernel rounding can differ. D may reduce host memory without shrinking the GPU ring. Verify the installed meaning of threshold zero before use. If unsupported, label any default staging run separately.

Check whether gfx1010 community tuning and integer prefill are already active. Where documented, compare the default with `STRATA_PF_I8MMA=0` and separately with `STRATA_AMD_COMMUNITY_TUNING=0` for the test process only. Restore defaults between trials. Inspect GPU and host expert counts, swaps and PCIe traffic if available. Compare automatic dynamic expert placement with a supported alternative, varying only one pool, reserve or swap setting at a time. Keep memory headroom.

## 2. Measure repeated agent turns

Run E with its own defaults. Remove `--kv`, `--kv-resident` and block-cache options first. [BasinKV](https://github.com/zellige-ai/basinkv) predicts which older blocks will matter. Check facts and instructions from early, middle and recent turns, including details needed for tool arguments.

Replay a fresh conversation, an identical prefix with a new follow-up, then two sessions alternating sequentially. Compare conversation caching on and off where supported. Check reused tokens, time to first token and isolation with different synthetic facts. Keep the prompt prefix byte-identical for reuse tests.

On the best compatible cache profile, compare drafting off with embedded MTP, then separately with DFlash2 if a matching local draft model exists. Confirm actual draft acceptance and memory use. Skip unsupported combinations or missing assets.

## 3. Find the usable context

Advance from 32K to 64K, 128K and 256K only within verified model and runtime limits. Fill each budget with deterministic synthetic input, reserving room for the answer and template. Verify token counts and reject silent truncation. A short prompt with a high configured limit proves little about long-context retrieval.

Monitor guest memory events, pinned RAM, VRAM, disk reads and GPU health. Stop increasing context at the first unstable or unreliable tier. Prefer RAM for active history. Only investigate native NVMe offload or persistent cache snapshots if measured RAM pressure justifies it and the installed build supports it. Measure reload time, I/O and disk headroom with disposable synthetic data. Keep ZFS, swap and guest limits unchanged.

## 4. Select and restore

Use the [model probes](MODELS.md) with one warm-up and three measured repetitions per case. Keep cold and warm samples separate. Use streaming timings for first token and engine counters for prefill and decode. The short psx benchmark alone cannot measure these differences.

Record [matched results](EVIDENCE.md#post-m5-optimisation). Calculate tasks/min as 60 times successful tasks divided by total elapsed seconds including failures and retries. Count each completed task once. Compare like workloads and report medians and variation. Reject gains that break tool selection, tests, retention or session isolation. If results are inconclusive, keep the M5 profile. Report the largest reliable tested context separately from the preferred everyday setting.
